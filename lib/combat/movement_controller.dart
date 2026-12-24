import 'dart:math' as math;

import 'package:flame/components.dart';

import '../config/game_config.dart';
import 'combat_controller.dart';

enum MovementState {
  idle('IDLE'),
  moving('RUN'),
  boosting('BOOST'),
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

/// Unified combat + traversal movement controller.
///
/// Rules:
/// 1. Base speed is regular `hero.runSpeed` (no walk/run split, no double-tap dashes).
/// 2. Changing direction rotates the velocity vector smoothly toward WASD; while
///    actively turning, the hero accelerates continuously by `X%` per 45 degrees
///    turned, where `X` diminishes as speed grows.
/// 3. Holding one straight direction above `runSpeed` (no rotation) decays excess
///    speed smoothly back toward `runSpeed`.
/// 4. Pressing an opposite direction (rear cone 135°..180°) rapidly brakes to a
///    near-stop and immediately launches in the new direction.
/// 5. Rotation rate is fast at regular speed (nimble in close fights) and slows
///    down at higher speeds (wider sinusoidal arcs during fast travel).
/// 6. Releasing all direction keys stops the hero quickly.
class HeroMovementController {
  HeroMovementController({required this._config});

  /// Threshold for the opposite-direction rear braking cone (135°..180°).
  /// Slightly below 135° so exact 135° diagonals (e.g. S+A / S+D while going North)
  /// reliably enter rapid brake regardless of float rounding.
  static const double _rearBrakeThresholdRad = 134.0 * (math.pi / 180.0);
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

  // Anti-spam continuous turn-arc commitment tracking:
  // Counts degrees rotated continuously in the same direction (+1 CW, -1 CCW).
  // Reversing turn direction or straightening out resets it to 0, so rapid A/D
  // jittering yields minimal boost compared to committed W+A <-> W+D carves.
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

  /// Live effective rotation speed (deg/s) at the hero's current speed.
  double get currentTurnRateDegreesPerSecond => _turnRateDegForSpeed(
    currentSpeed,
    baseRunSpeed: _baseRunSpeed,
  );

  /// Live effective turn-boost percentage per 45° turned at current speed.
  double get currentTurnBoostPercentPer45Deg => _turnBoostPercentForSpeed(
    currentSpeed,
    baseRunSpeed: _baseRunSpeed,
  );

  double get _baseRunSpeed =>
      _config.hero.runSpeed * _externalMoveSpeedMultiplier;

  double _turnRateDegForSpeed(double speed, {required double baseRunSpeed}) {
    final mv = _config.movement;
    final baseTurn = mv.baseTurnRateDegreesPerSecond;
    if (baseTurn <= 0.0) return 0.0;
    if (speed <= baseRunSpeed ||
        mv.highSpeedTurnPenaltyPower <= 0.0 ||
        mv.highSpeedTurnPenaltyScale <= 0.0) {
      return baseTurn;
    }
    final excessSpeed = math.max(0.0, speed - baseRunSpeed);
    final effectiveDenom =
        baseRunSpeed + mv.highSpeedTurnPenaltyScale * excessSpeed;
    final ratio = (baseRunSpeed / math.max(effectiveDenom, 1.0)).clamp(0.0, 1.0);
    final scaled =
        baseTurn * math.pow(ratio, mv.highSpeedTurnPenaltyPower).toDouble();
    final floor = math.min(baseTurn, mv.minTurnRateDegreesPerSecond);
    return math.max(floor, scaled);
  }

  double _turnBoostPercentForSpeed(
    double speed, {
    required double baseRunSpeed,
  }) {
    final mv = _config.movement;
    final baseBoost = mv.turnBoostPercentPer45Deg;
    if (baseBoost <= 0.0) return 0.0;
    if (speed <= baseRunSpeed || mv.turnBoostDiminishPower <= 0.0) {
      return baseBoost;
    }
    final ratio = (baseRunSpeed / math.max(speed, 1.0)).clamp(0.0, 1.0);
    return baseBoost * math.pow(ratio, mv.turnBoostDiminishPower).toDouble();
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
      _velocity.setZero();
      state = MovementState.idle;
      return;
    }
    if (clampToRunSpeed) {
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
      if (_velocity.length2 > 1.0) {
        _facingAngleRadians = math.atan2(_velocity.y, _velocity.x);
      } else {
        _velocity.setZero();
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

  /// Advances unified turn-boost locomotion by [dt].
  /// Returns the displacement vector (`velocity * dt`) to apply.
  Vector2 update(
    double dt, {
    required bool movementLocked,
    bool isOffTrack = false,
    bool capToRunSpeed = false,
  }) {
    if (dt <= 0.0) return Vector2.zero();

    if (movementLocked) {
      if (_velocity.length2 > 0.0 || state != MovementState.idle) {
        _velocity.setZero();
        state = MovementState.idle;
      }
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      isOnOffTrackRough = false;
      return Vector2.zero();
    }

    final mv = _config.movement;
    final baseRun = _baseRunSpeed;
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
    final maxAllowedSpeed = capToRunSpeed
        ? effectiveBaseRun
        : (applyOffTrackFriction
              ? effectiveBaseRun
              : baseRun * mv.maxSpeedRunMultiplier);

    final wishDir = heldDirection;

    // 1. No direction held -> stop quickly!
    if (wishDir == null) {
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      if (speed <= _standstillSpeedEpsilon) {
        _velocity.setZero();
        state = MovementState.idle;
        return Vector2.zero();
      }
      final nextSpeed = math.max(0.0, speed - mv.noInputStopDeceleration * dt);
      if (nextSpeed <= 1.0) {
        _velocity.setZero();
        state = MovementState.idle;
        return Vector2.zero();
      }
      final angle = math.atan2(_velocity.y, _velocity.x);
      _facingAngleRadians = angle;
      _velocity.setValues(
        math.cos(angle) * nextSpeed,
        math.sin(angle) * nextSpeed,
      );
      state = MovementState.braking;
      return _velocity * dt;
    }

    final wishAngle = wishDir.angleRadians;

    // 2. Starting from standstill -> launch cleanly in the held WASD direction
    if (speed < _standstillSpeedEpsilon) {
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      _facingAngleRadians = wishAngle;
      final nextSpeed = math.min(
        effectiveBaseRun,
        speed + mv.baseAcceleration * dt,
      );
      _velocity.setValues(
        math.cos(wishAngle) * nextSpeed,
        math.sin(wishAngle) * nextSpeed,
      );
      state = MovementState.moving;
      if (nextSpeed > peakSpeed) peakSpeed = nextSpeed;
      return _velocity * dt;
    }

    final velAngle = math.atan2(_velocity.y, _velocity.x);
    final diff = normalizeAngleRadians(wishAngle - velAngle);
    final absDiff = diff.abs();

    // 3. Opposite direction rear cone (135°..180°) -> rapid brake, then launch in new direction!
    if (absDiff >= _rearBrakeThresholdRad) {
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      final brakeDecel = mv.oppositeBrakeDeceleration;
      final brakeDrop = brakeDecel * dt;
      if (brakeDecel > 0.0 && speed <= brakeDrop + _standstillSpeedEpsilon) {
        // Finished braking within this step -> immediately flip to the new direction!
        final timeToStop = brakeDecel > 1e-6 ? (speed / brakeDecel) : 0.0;
        final leftoverDt = math.max(0.0, dt - timeToStop);
        _facingAngleRadians = wishAngle;
        final launchSpeed = math.min(
          effectiveBaseRun,
          mv.baseAcceleration * leftoverDt,
        );
        _velocity.setValues(
          math.cos(wishAngle) * launchSpeed,
          math.sin(wishAngle) * launchSpeed,
        );
        state = launchSpeed > 1.0 ? MovementState.moving : MovementState.braking;
        return _velocity * leftoverDt;
      }

      final nextSpeed = math.max(0.0, speed - brakeDrop);
      _facingAngleRadians = velAngle;
      _velocity.setValues(
        math.cos(velAngle) * nextSpeed,
        math.sin(velAngle) * nextSpeed,
      );
      state = MovementState.braking;
      return _velocity * dt;
    }

    // 4. Forward or carving turn (< 135°):
    //    Rotate smoothly toward wishAngle at a speed-dependent turn rate.
    final turnRateDeg = _turnRateDegForSpeed(speed, baseRunSpeed: baseRun);
    final maxTurnRad = (turnRateDeg * math.pi / 180.0) * dt;

    final double appliedTurnRad;
    final double nextAngle;
    if (absDiff <= _alignedAngleEpsilonRad) {
      appliedTurnRad = 0.0;
      nextAngle = wishAngle;
    } else if (absDiff <= maxTurnRad) {
      appliedTurnRad = diff;
      nextAngle = wishAngle;
    } else {
      appliedTurnRad = (diff >= 0.0 ? 1.0 : -1.0) * maxTurnRad;
      nextAngle = normalizeAngleRadians(velAngle + appliedTurnRad);
    }

    final turnedDeg = appliedTurnRad.abs() * (180.0 / math.pi);
    final isActivelyTurning = turnedDeg > 1e-4;

    var nextSpeed = speed;

    // Ramp up to regular run speed if currently below it
    if (nextSpeed < effectiveBaseRun) {
      nextSpeed = math.min(
        effectiveBaseRun,
        nextSpeed + mv.baseAcceleration * dt,
      );
    }

    if (isActivelyTurning && !capToRunSpeed && !applyOffTrackFriction) {
      // Track continuous same-direction turn arc to reward committed carves
      // (W+A <-> W+D) and suppress rapid A/D jitter spamming!
      final turnSign = appliedTurnRad >= 0.0 ? 1 : -1;
      if (turnSign != _lastTurnSign) {
        _continuousTurnDegrees = 0.0;
        _lastTurnSign = turnSign;
      }
      final prevArcDeg = _continuousTurnDegrees;
      _continuousTurnDegrees += turnedDeg;

      // Evaluate midpoint of this frame's turn slice on the commitment ramp [0..1]
      final double commitFactor;
      if (mv.turnCommitFullDegrees <= 1e-4 ||
          mv.turnCommitRampExponent <= 1e-4) {
        commitFactor = 1.0;
      } else {
        final midArcDeg = prevArcDeg + turnedDeg * 0.5;
        final progress =
            (midArcDeg / mv.turnCommitFullDegrees).clamp(0.0, 1.0);
        commitFactor =
            math.pow(progress, mv.turnCommitRampExponent).toDouble();
      }

      // Direction vector is actively rotating -> accelerate continuously by X%!
      // Higher speed => lower X% (diminishing returns).
      final effectiveBoostPct = _turnBoostPercentForSpeed(
        nextSpeed,
        baseRunSpeed: baseRun,
      );
      if (effectiveBoostPct > 0.0 && commitFactor > 0.0) {
        final boostFrac =
            (effectiveBoostPct / 100.0) * (turnedDeg / 45.0) * commitFactor;
        final boostReference = mv.boostFromBaseSpeed ? baseRun : nextSpeed;
        nextSpeed = math.min(
          maxAllowedSpeed,
          nextSpeed + boostReference * boostFrac,
        );
      }
      state = effectiveBoostPct > 0.0
          ? MovementState.boosting
          : MovementState.moving;
    } else {
      // Moving straight without rotation (or capped): reset committed turn arc
      // and decay excess speed above runSpeed over time!
      _continuousTurnDegrees = 0.0;
      _lastTurnSign = 0;
      if (nextSpeed > effectiveBaseRun) {
        nextSpeed = math.max(
          effectiveBaseRun,
          nextSpeed - mv.straightExcessDecayPerSecond * dt,
        );
      }
      state = MovementState.moving;
    }

    if (nextSpeed > maxAllowedSpeed) {
      nextSpeed = maxAllowedSpeed;
    }

    _facingAngleRadians = nextAngle;
    _velocity.setValues(
      math.cos(nextAngle) * nextSpeed,
      math.sin(nextAngle) * nextSpeed,
    );

    if (nextSpeed > peakSpeed) {
      peakSpeed = nextSpeed;
    }

    return _velocity * dt;
  }
}
