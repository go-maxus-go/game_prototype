import 'dart:math' as math;

import 'package:flame/components.dart';

import '../config/game_config.dart';
import 'combat_controller.dart';

enum MovementState {
  idle('IDLE'),
  moving('RUN'),
  ramping('RAMP'),
  cruising('CRUISE'),
  boosting('CIRCLE+'),
  braking('BRAKE');

  const MovementState(this.label);
  final String label;
}

/// Bitmask constants for the 4 directional movement keys.
abstract final class WasdBits {
  static const int w = 1 << 0;
  static const int a = 1 << 1;
  static const int s = 1 << 2;
  static const int d = 1 << 3;

  static const List<int> all = [w, a, s, d];

  static int fromBools({
    required bool w,
    required bool a,
    required bool s,
    required bool d,
  }) {
    var m = 0;
    if (w) m |= WasdBits.w;
    if (a) m |= WasdBits.a;
    if (s) m |= WasdBits.s;
    if (d) m |= WasdBits.d;
    return m;
  }

  static Direction8? toDirection8(int mask) {
    return Direction8.fromWasd(
      w: (mask & w) != 0,
      a: (mask & a) != 0,
      s: (mask & s) != 0,
      d: (mask & d) != 0,
    );
  }
}

/// Real-world Newtonian + Circular Grip physics movement controller with
/// tangential "cheating" acceleration on curved/circular paths.
///
/// Physics rules (100 px = 1 meter, g = 981 px/s²):
/// 1. **Newton's 2nd Law**: Linear propulsion acceleration is `a = (F / m) * 100`
///    up to regular `hero.runSpeed`.
/// 2. **No-Slip Circular Grip**: Max centripetal acceleration without losing
///    ground contact is `a_grip = mu * g`. The minimum turn radius at speed `v` is:
///    `R_min(v) = max(heroRadius, v^2 / (mu * g))`, giving angular turn rate
///    `omega(v) = v / R_min(v)`. Recalculated dynamically every frame!
/// 3. **Circular "Cheating" Acceleration**: While actively turning on a circle,
///    tangential acceleration `mu * cheatCoeff * g` is added, scaled by the
///    45° committed-turn anti-spam ramp (`0° -> 45°` ramps from 0 to max;
///    `>= 45°` and full circles stay at maximum acceleration!).
/// 4. **Linear Excess Drag**: When speed exceeds regular `runSpeed`, a gentle
///    linear drag (`linearExcessDragPerSecond * (v - runSpeed)`) slows the hero
///    smoothly back down toward `runSpeed` when running straight.
/// 5. **Opposite-Direction Friction Brake (135°..180°)**: Rapidly brakes using
///    ground friction (`mu * g * oppositeBrakeMultiplier`) then launches in the
///    new direction.
/// 6. **Quick Friction Stop**: Releasing all keys stops cleanly using ground
///    friction (`mu * g * noInputBrakeMultiplier`).
class HeroMovementController {
  HeroMovementController({required this._config});

  /// Physical scale: 100 pixels = 1 meter -> g = 9.81 m/s² = 981 px/s².
  static const double pixelsPerMeter = 100.0;
  static const double gravityPxPerSec2 = 981.0;

  /// Rear braking cone threshold (135°..180°; 134° guards float rounding on exact 135°).
  static const double _rearBrakeThresholdRad = 134.0 * (math.pi / 180.0);

  /// Max direction adjustment during sprint ramp that keeps ramp progress (45° turns).
  static const double _rampKeepTurnMaxRad = 55.0 * (math.pi / 180.0);
  static const double _standstillSpeedEpsilon = 12.0;
  static const double _alignedAngleEpsilonRad = 0.25 * (math.pi / 180.0);

  GameConfig _config;
  GameConfig get config => _config;

  double _externalMoveSpeedMultiplier = 1.0;
  double get externalMoveSpeedMultiplier => _externalMoveSpeedMultiplier;
  void setExternalMoveSpeedMultiplier(double mult) {
    _externalMoveSpeedMultiplier = mult.clamp(0.2, 10.0);
  }

  final Vector2 _velocity = Vector2.zero();
  Vector2 get currentVelocity => _velocity.clone();
  double get currentSpeed => _velocity.length;

  double peakSpeed = 0.0;
  bool isOnOffTrackRough = false;

  // Combat / Ramp -> Momentum Physics mode tracking:
  // - Below momentumThresholdSpeed: instant start, instant stop, instant 8-way direction snap.
  //   Holding a forward direction (including forgiving 45° adjustments) ramps 1.0x -> threshold
  //   over sprintRampSeconds.
  // - At/above momentumThresholdSpeed: full Newtonian circular-grip + carving physics!
  bool _inMomentumMode = false;
  double _sprintRampProgress = 0.0;

  bool get isInMomentumMode => _inMomentumMode;
  double get sprintRampProgress => _sprintRampProgress;
  double get momentumThresholdSpeed =>
      _baseRunSpeed * _config.movement.sprintThresholdMultiplier;

  // Anti-spam continuous same-direction turn arc tracker (+1 CW, -1 CCW).
  // Resets on reversing turn direction or straightening out:
  // - Rapid W + A/D spam stays near 0° -> low acceleration.
  // - Committed 45° turn or continuous circle reaches >= 45° -> 100% max acceleration!
  double _continuousTurnDegrees = 0.0;
  int _lastTurnSign = 0;

  double get continuousTurnDegrees => _continuousTurnDegrees;

  MovementState state = MovementState.idle;

  // Continuous 360° movement/heading angle in radians (0 = East, -pi/2 = North)
  double _facingAngleRadians = Direction8.east.angleRadians;
  double get facingAngleRadians => _facingAngleRadians;

  Direction8 get facing => Direction8.fromAngle(_facingAngleRadians);
  set facing(Direction8 dir) {
    _facingAngleRadians = dir.angleRadians;
  }

  void setFacingAngle(double radians) {
    _facingAngleRadians = normalizeAngleRadians(radians);
  }

  int _heldMask = 0;
  int get heldMask => _heldMask;

  Direction8? get heldDirection => WasdBits.toDirection8(_heldMask);

  double get _baseRunSpeed =>
      _config.hero.runSpeed * _externalMoveSpeedMultiplier;

  /// Linear propulsion acceleration `a = (F / m) * 100` in px/s².
  double get linearAccelerationPxPerSec2 =>
      _config.movement.linearAccelerationPxPerSec2;

  /// Max lateral ground-grip acceleration `mu * g` in px/s².
  double get gripAccelerationPxPerSec2 =>
      _config.movement.frictionCoefficient * gravityPxPerSec2;

  /// Max circular "cheating" tangential acceleration `mu * cheatCoeff * g` in px/s².
  double get maxCircleCheatAccelerationPxPerSec2 =>
      _config.movement.frictionCoefficient *
      _config.movement.cheatAccelerationCoefficient *
      gravityPxPerSec2;

  /// Minimum no-slip turn radius `R_min(v) = max(heroRadius, v^2 / (mu * g))` at [speed].
  double minTurnRadiusPxForSpeed(double speed) {
    final heroRadius = _config.hero.hitboxRadius;
    final grip = gripAccelerationPxPerSec2;
    if (grip <= 1e-4) return double.infinity;
    final physicsRadius = (speed * speed) / grip;
    return math.max(heroRadius, physicsRadius);
  }

  /// Live minimum no-slip turn radius at the hero's current speed (px).
  double get currentMinTurnRadiusPx => minTurnRadiusPxForSpeed(currentSpeed);

  /// Maximum angular turn rate `omega = v / R_min(v)` in rad/s at [speed].
  double turnRateRadPerSecForSpeed(double speed) {
    final grip = gripAccelerationPxPerSec2;
    if (grip <= 1e-4 || speed <= 1e-4) return 0.0;
    final rMin = minTurnRadiusPxForSpeed(speed);
    if (!rMin.isFinite || rMin <= 1e-4) return 0.0;
    return speed / rMin;
  }

  /// Live effective rotation speed (deg/s) at the hero's current speed.
  double get currentTurnRateDegreesPerSecond {
    final refSpeed = currentSpeed > _standstillSpeedEpsilon
        ? currentSpeed
        : _baseRunSpeed;
    return turnRateRadPerSecForSpeed(refSpeed) * (180.0 / math.pi);
  }

  void updateConfig(GameConfig newConfig) {
    _config = newConfig;
  }

  void resetPeakSpeed() {
    peakSpeed = currentSpeed;
  }

  /// Resets all movement, velocity, and held-key state (e.g., on room switch).
  void reset({double? facingAngleRadians}) {
    state = MovementState.idle;
    _heldMask = 0;
    _velocity.setZero();
    isOnOffTrackRough = false;
    _inMomentumMode = false;
    _sprintRampProgress = 0.0;
    _continuousTurnDegrees = 0.0;
    _lastTurnSign = 0;
    if (facingAngleRadians != null) {
      _facingAngleRadians = normalizeAngleRadians(facingAngleRadians);
    }
  }

  /// Drops excess speed or stops movement when an attack or special dash starts.
  /// Preserves `_heldMask` so held keys remain accurate after the action.
  void onActionStarted({
    bool stopCompletely = true,
    bool clampToRunSpeed = false,
  }) {
    _continuousTurnDegrees = 0.0;
    _lastTurnSign = 0;
    if (stopCompletely) {
      _inMomentumMode = false;
      _sprintRampProgress = 0.0;
      _velocity.setZero();
      state = MovementState.idle;
      return;
    }
    if (clampToRunSpeed) {
      _inMomentumMode = false;
      _sprintRampProgress = 0.0;
      final base = _baseRunSpeed;
      final spd = _velocity.length;
      if (spd > base && spd > 1e-6) {
        _velocity
          ..normalize()
          ..scale(base);
      }
      if (_velocity.length2 <= 1.0) {
        state = MovementState.idle;
      } else {
        state = MovementState.moving;
      }
    }
  }

  /// Projects velocity cleanly onto the actual post-collision displacement so
  /// sliding along arena walls or pillars doesn't retain blocked inward speed.
  void syncAfterCollision({
    required Vector2 desiredDelta,
    required Vector2 actualDelta,
    required double dt,
  }) {
    if (dt <= 1e-6) return;
    final diffSq = (desiredDelta - actualDelta).length2;
    if (diffSq > 0.25) {
      _velocity.setFrom(actualDelta / dt);
      final postSpeed = _velocity.length;
      if (postSpeed > 1.0) {
        _facingAngleRadians = math.atan2(_velocity.y, _velocity.x);
        if (_inMomentumMode && postSpeed < momentumThresholdSpeed * 0.9) {
          _inMomentumMode = false;
          _sprintRampProgress = 0.0;
        }
      } else {
        _velocity.setZero();
        _inMomentumMode = false;
        _sprintRampProgress = 0.0;
        if (heldDirection == null) {
          state = MovementState.idle;
        }
      }
    }
  }

  /// Synchronizes the exact currently held WASD bitmask.
  void syncHeldMask(int newMask, {required bool movementLocked}) {
    _heldMask = newMask;
  }

  /// Resolves the attack aim angle and attack-dash flag from current input/heading.
  ({bool isDashing, double aimAngleRadians, Direction8 direction})
  resolveAttackHeading() {
    final allowDash = _config.hero.allowDashAttacks;
    final dir = heldDirection;
    if (dir != null) {
      final angle = _velocity.length > 25.0
          ? _facingAngleRadians
          : dir.angleRadians;
      return (
        isDashing: allowDash,
        aimAngleRadians: angle,
        direction: Direction8.fromAngle(angle),
      );
    }
    return (
      isDashing: false,
      aimAngleRadians: _facingAngleRadians,
      direction: facing,
    );
  }

  /// Advances hybrid Combat Footwork (instant 1.0x + forgiving 45° ramp) and
  /// Newtonian Circular-Grip Momentum Physics (above sprintThresholdMultiplier).
  /// Returns the displacement vector (`velocity * dt`) to apply.
  Vector2 update(
    double dt, {
    required bool movementLocked,
    bool isOffTrack = false,
    bool capToRunSpeed = false,
  }) {
    if (dt <= 0.0) return Vector2.zero();

    if (movementLocked) {
      if (_velocity.length2 > 0.0 ||
          state != MovementState.idle ||
          _inMomentumMode ||
          _sprintRampProgress > 0.0) {
        _velocity.setZero();
        _inMomentumMode = false;
        _sprintRampProgress = 0.0;
        state = MovementState.idle;
      }
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      isOnOffTrackRough = false;
      return Vector2.zero();
    }

    final mv = _config.movement;
    final baseRun = _baseRunSpeed;
    final gripAccel = gripAccelerationPxPerSec2;
    final applyOffTrackFriction = isOffTrack && mv.offTrackFrictionEnabled;
    isOnOffTrackRough = applyOffTrackFriction;

    var speed = _velocity.length;

    // Off-track green grass drag in Race Track room (when enabled)
    final offTrackCap = baseRun * mv.offTrackMaxSpeedRunMultiplier;
    if (applyOffTrackFriction && speed > offTrackCap) {
      final excess = speed - offTrackCap;
      final bleed = excess * (1.0 - math.exp(-mv.offTrackDragPerSecond * dt));
      speed = math.max(offTrackCap, speed - bleed);
      if (_velocity.length2 > 1e-6) {
        _velocity
          ..normalize()
          ..scale(speed);
      }
    }

    final effectiveBaseRun = applyOffTrackFriction
        ? math.min(baseRun, offTrackCap)
        : baseRun;
    final thresholdSpeed = math.max(
      effectiveBaseRun,
      baseRun * mv.sprintThresholdMultiplier,
    );
    final maxAllowedSpeed = capToRunSpeed
        ? effectiveBaseRun
        : (applyOffTrackFriction
              ? effectiveBaseRun
              : baseRun * mv.maxSpeedRunMultiplier);

    if (capToRunSpeed || (applyOffTrackFriction && offTrackCap < thresholdSpeed)) {
      _inMomentumMode = false;
      _sprintRampProgress = 0.0;
    }

    final wishDir = heldDirection;

    // =========================================================================
    // MODE A: COMBAT FOOTWORK & SPRINT RAMP (below momentum threshold)
    // - Instant start at 1.0x runSpeed, instant stop on release (zero slide!),
    //   and instant 8-way direction changes for crisp close-combat navigation.
    // - Holding a forward direction (allowing forgiving 45° adjustments) ramps
    //   smoothly from 1.0x -> sprintThresholdMultiplier over sprintRampSeconds,
    //   then engages full Newtonian circular-grip Momentum Physics!
    // =========================================================================
    if (!_inMomentumMode) {
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;

      if (wishDir == null) {
        _velocity.setZero();
        _sprintRampProgress = 0.0;
        state = MovementState.idle;
        return Vector2.zero();
      }

      final wishAngle = wishDir.angleRadians;

      // Keep sprint ramp on straight (0°) or gentle 45° adjustments;
      // sharp turns (>= 90°) reset ramp back to 1.0x combat speed.
      if (speed >= _standstillSpeedEpsilon) {
        final prevAngle = math.atan2(_velocity.y, _velocity.x);
        final absDiff = normalizeAngleRadians(wishAngle - prevAngle).abs();
        if (absDiff > _rampKeepTurnMaxRad) {
          _sprintRampProgress = 0.0;
        }
      } else {
        _sprintRampProgress = 0.0;
      }

      _facingAngleRadians = wishAngle;

      if (capToRunSpeed || applyOffTrackFriction) {
        _sprintRampProgress = 0.0;
        final clampedSpeed = math.min(effectiveBaseRun, maxAllowedSpeed);
        _velocity.setValues(
          math.cos(wishAngle) * clampedSpeed,
          math.sin(wishAngle) * clampedSpeed,
        );
        state = clampedSpeed > 0.0 ? MovementState.moving : MovementState.idle;
        if (clampedSpeed > peakSpeed) peakSpeed = clampedSpeed;
        return _velocity * dt;
      }

      final instantMomentum =
          mv.sprintRampSeconds <= 1e-4 ||
          mv.sprintThresholdMultiplier <= 1.0 + 1e-4;
      double nextSpeed;
      if (instantMomentum) {
        _sprintRampProgress = 1.0;
        _inMomentumMode = true;
        nextSpeed = math.min(maxAllowedSpeed, thresholdSpeed);
        state = MovementState.cruising;
      } else {
        _sprintRampProgress = (_sprintRampProgress + dt / mv.sprintRampSeconds)
            .clamp(0.0, 1.0);
        nextSpeed =
            effectiveBaseRun +
            (thresholdSpeed - effectiveBaseRun) * _sprintRampProgress;
        if (_sprintRampProgress >= 1.0 - 1e-6) {
          _inMomentumMode = true;
          nextSpeed = math.min(maxAllowedSpeed, thresholdSpeed);
          state = MovementState.cruising;
        } else {
          state = MovementState.ramping;
        }
      }

      _velocity.setValues(
        math.cos(wishAngle) * nextSpeed,
        math.sin(wishAngle) * nextSpeed,
      );
      if (nextSpeed > peakSpeed) peakSpeed = nextSpeed;
      return _velocity * dt;
    }

    // =========================================================================
    // MODE B: MOMENTUM PHYSICS MODE (at/above sprintThresholdMultiplier)
    // - Full Newtonian circular-grip turning (R_min = max(heroRadius, v^2/(mu*g)))
    //   and 45° anti-spam circular cheating acceleration.
    // - Straight excess drag slows back down to thresholdSpeed (staying in
    //   Momentum mode while you keep running).
    // - Releasing keys or pressing opposite direction friction-brakes down to
    //   thresholdSpeed, then snaps cleanly back into instant Combat mode!
    // =========================================================================

    // 1. No direction held -> friction brake down to threshold, then instant stop!
    if (wishDir == null) {
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      if (speed <= thresholdSpeed + 1.0) {
        _inMomentumMode = false;
        _sprintRampProgress = 0.0;
        _velocity.setZero();
        state = MovementState.idle;
        return Vector2.zero();
      }
      final stopDecel = gripAccel * mv.noInputBrakeMultiplier;
      final nextSpeed = speed - stopDecel * dt;
      if (stopDecel > 0.0 && nextSpeed <= thresholdSpeed) {
        _inMomentumMode = false;
        _sprintRampProgress = 0.0;
        _velocity.setZero();
        state = MovementState.idle;
        return Vector2.zero();
      }
      final clampedNext = math.max(0.0, nextSpeed);
      final angle = math.atan2(_velocity.y, _velocity.x);
      _facingAngleRadians = angle;
      _velocity.setValues(
        math.cos(angle) * clampedNext,
        math.sin(angle) * clampedNext,
      );
      state = MovementState.braking;
      return _velocity * dt;
    }

    final wishAngle = wishDir.angleRadians;
    final velAngle = speed > 1e-4
        ? math.atan2(_velocity.y, _velocity.x)
        : _facingAngleRadians;
    final diff = normalizeAngleRadians(wishAngle - velAngle);
    final absDiff = diff.abs();

    // 2. Opposite direction rear cone (135°..180°) -> friction brake down to
    //    threshold, then snap cleanly into instant Combat footwork in wishAngle!
    if (absDiff >= _rearBrakeThresholdRad) {
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      final brakeDecel = gripAccel * mv.oppositeBrakeMultiplier;
      final nextSpeed = speed - brakeDecel * dt;
      if (speed <= thresholdSpeed + 1.0 ||
          (brakeDecel > 0.0 && nextSpeed <= thresholdSpeed)) {
        _inMomentumMode = false;
        _sprintRampProgress = 0.0;
        _facingAngleRadians = wishAngle;
        _velocity.setValues(
          math.cos(wishAngle) * effectiveBaseRun,
          math.sin(wishAngle) * effectiveBaseRun,
        );
        state = MovementState.moving;
        return _velocity * dt;
      }

      final clampedNext = math.max(0.0, nextSpeed);
      _facingAngleRadians = velAngle;
      _velocity.setValues(
        math.cos(velAngle) * clampedNext,
        math.sin(velAngle) * clampedNext,
      );
      state = MovementState.braking;
      return _velocity * dt;
    }

    // 3. Forward or circular carve (< 135°):
    //    Recalculate minimum no-slip turn radius R_min(v) = max(heroRadius, v^2 / (mu * g))
    //    and rotate along that circle at omega = v / R_min(v)!
    final omegaRadPerSec = turnRateRadPerSecForSpeed(speed);
    final maxTurnRad = omegaRadPerSec * dt;

    final double appliedTurnRad;
    final double nextAngle;
    if (absDiff <= _alignedAngleEpsilonRad) {
      appliedTurnRad = 0.0;
      nextAngle = wishAngle;
    } else if (maxTurnRad <= 1e-9) {
      appliedTurnRad = 0.0;
      nextAngle = velAngle;
    } else if (absDiff <= maxTurnRad) {
      appliedTurnRad = diff;
      nextAngle = wishAngle;
    } else {
      appliedTurnRad = (diff >= 0.0 ? 1.0 : -1.0) * maxTurnRad;
      nextAngle = normalizeAngleRadians(velAngle + appliedTurnRad);
    }

    final turnedDeg = appliedTurnRad.abs() * (180.0 / math.pi);
    final isActivelyTurning = turnedDeg > 1e-4;

    var nextSpeed = math.max(speed, thresholdSpeed);

    // Gentle linear drag above thresholdSpeed: slows excess speed smoothly back
    // down to thresholdSpeed (keeping the hero in Momentum mode while running!)
    if (nextSpeed > thresholdSpeed && mv.linearExcessDragPerSecond > 0.0) {
      final excess = nextSpeed - thresholdSpeed;
      final dragLoss =
          excess * (1.0 - math.exp(-mv.linearExcessDragPerSecond * dt));
      nextSpeed = math.max(thresholdSpeed, nextSpeed - dragLoss);
    }

    if (isActivelyTurning && !applyOffTrackFriction) {
      // Track continuous same-direction turn arc:
      // - Rapid W + A/D spam reverses turnSign every few degrees -> tiny commitFactor
      // - Committed 45° turn or continuous circle hits >= 45° -> 1.0 (100% MAX acceleration!)
      final turnSign = appliedTurnRad >= 0.0 ? 1 : -1;
      if (turnSign != _lastTurnSign) {
        _continuousTurnDegrees = 0.0;
        _lastTurnSign = turnSign;
      }
      final prevArcDeg = _continuousTurnDegrees;
      _continuousTurnDegrees += turnedDeg;

      final double commitFactor;
      if (mv.turnCommitFullDegrees <= 1e-4 ||
          mv.turnCommitRampExponent <= 1e-4) {
        commitFactor = 1.0;
      } else {
        final midArcDeg = prevArcDeg + turnedDeg * 0.5;
        final progress = (midArcDeg / mv.turnCommitFullDegrees).clamp(0.0, 1.0);
        commitFactor = math.pow(progress, mv.turnCommitRampExponent).toDouble();
      }

      // Fraction of this frame actively spent curving on the R_min circle
      final turnFraction = maxTurnRad > 1e-9
          ? (appliedTurnRad.abs() / maxTurnRad).clamp(0.0, 1.0)
          : 0.0;
      final cheatAccel = maxCircleCheatAccelerationPxPerSec2 * commitFactor;
      if (cheatAccel > 0.0 && turnFraction > 0.0) {
        nextSpeed = math.min(
          maxAllowedSpeed,
          nextSpeed + cheatAccel * (dt * turnFraction),
        );
      }
      state = cheatAccel > 0.0
          ? MovementState.boosting
          : MovementState.cruising;
    } else {
      // Moving straight in Momentum mode (no rotation): reset continuous turn arc!
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      state = MovementState.cruising;
    }

    if (nextSpeed > maxAllowedSpeed) {
      nextSpeed = maxAllowedSpeed;
    }

    _facingAngleRadians = nextAngle;
    _velocity.setValues(
      math.cos(nextAngle) * nextSpeed,
      math.sin(nextAngle) * nextSpeed,
    );

    if (nextSpeed > peakSpeed) peakSpeed = nextSpeed;
    return _velocity * dt;
  }
}
