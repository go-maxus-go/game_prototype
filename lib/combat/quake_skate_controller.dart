import 'dart:math' as math;

import 'package:flame/components.dart';

import '../config/game_config.dart';
import 'combat_controller.dart';
import 'movement_controller.dart';

/// Current Virtual Camera acceleration zone during Roller-Blade skating.
enum SkateZone {
  idle('GLIDE'),
  deadZone('CRUISE'),
  sweetSpot('SWEET SPOT!'),
  overTurn('OVERSHOT'),
  braking('BRAKE');

  const SkateZone(this.label);
  final String label;
}

/// World-space WASD Shrinking Sweet-Spot Roller-Blade movement controller.
///
/// Separates two independent directions:
/// 1. [headingAngleRadians] — actual velocity vector direction.
/// 2. [virtualCameraAngleRadians] — independent Virtual Camera / push needle.
///
/// World-space WASD controls (`W` = North, `S` = South, `A` = West, `D` = East):
/// - Works identically across all 8 directions, including diagonals!
///   - Example East (`D`): alternate `W+D` and `S+D` to weave across the sweet spot.
///   - Example North (`W`): alternate `W+A` and `W+D`.
///   - Example North-East (`W+D`): alternate `W`, `W+D`, and `D` so net travel stays NE!
/// - Shrinking Sweet Spot (`0° .. outerEdge`, always `< 45°`):
///   - Starts at `maxSweetSpotDegrees` (`40°`) at base speed (`1.5x` run = `495 px/s`).
///   - Shrinks smoothly toward `0°` as speed increases (`~10°` at `1000 px/s`).
///   - Acceleration ramps steeply toward the outer edge: rapid shallow spamming
///     near `0°` gives tiny speed gain; riding right near the outer edge gives peak boost!
///   - Passing past the outer edge (`OVERSHOT`) gives `0` extra acceleration and
///     `0` slowdown — speed stays constant while curving smoothly!
/// - Pressing opposite to velocity (`> 135°`) performs a roller-blade brake.
class QuakeSkateController {
  QuakeSkateController({required this._config});

  GameConfig _config;
  GameConfig get config => _config;

  final Vector2 velocity = Vector2.zero();
  double _headingAngleRadians = Direction8.east.angleRadians;
  double _virtualCameraAngleRadians = Direction8.east.angleRadians;

  double get headingAngleRadians => _headingAngleRadians;
  double get virtualCameraAngleRadians => _virtualCameraAngleRadians;

  /// Signed offset from actual velocity heading to the Virtual Camera needle
  /// in `(-pi, pi]` (negative = CCW, positive = CW).
  double get cameraOffsetRadians =>
      normalizeAngleRadians(_virtualCameraAngleRadians - _headingAngleRadians);

  Direction8 get facing => Direction8.fromAngle(_headingAngleRadians);

  double get currentSpeed => velocity.length;
  double peakSpeed = 0.0;

  SkateZone currentZone = SkateZone.idle;
  double currentAccelEfficiency = 0.0;
  bool isOnOffTrackRough = false;

  bool get isActivelyPumping => currentZone == SkateZone.sweetSpot;
  bool get isBraking => currentZone == SkateZone.braking;

  /// Inner start of the sweet spot (`0°` in the shrinking-wedge model).
  double currentMinAngleRadians = 0.0;

  /// Outer edge of the green Sweet Spot wedge in radians (`40°` at base speed,
  /// shrinking smoothly toward `0°` as speed increases).
  double currentSweetSpotOuterRadians = 40.0 * (math.pi / 180.0);

  double get currentMinAngleDegrees =>
      currentMinAngleRadians * (180.0 / math.pi);
  double get currentSweetSpotOuterDegrees =>
      currentSweetSpotOuterRadians * (180.0 / math.pi);

  /// Normalized `[0..1]` position of the needle inside the current sweet spot
  /// (`0` = straight ahead, `1` = razor outer peak edge).
  double get currentSweetSpotProgress {
    if (currentZone != SkateZone.sweetSpot ||
        currentSweetSpotOuterRadians <= 1e-6) {
      return 0.0;
    }
    return (cameraOffsetRadians.abs() / currentSweetSpotOuterRadians)
        .clamp(0.0, 1.0);
  }

  /// Relative turn capability at current speed (1.0 at base speed, shrinks as speed grows).
  double get currentTurnScale {
    final baseSpeed = _baseSpeed(1.0);
    if (baseSpeed <= 0.0) return 1.0;
    final ratio = baseSpeed / math.max(currentSpeed, baseSpeed);
    return math.pow(ratio, 1.15).toDouble();
  }

  void updateConfig(GameConfig updated) {
    _config = updated;
    _refreshCgazAngles(1.0);
  }

  void reset({double? facingAngleRadians}) {
    velocity.setZero();
    if (facingAngleRadians != null) {
      final norm = normalizeAngleRadians(facingAngleRadians);
      _headingAngleRadians = norm;
      _virtualCameraAngleRadians = norm;
    } else {
      _virtualCameraAngleRadians = _headingAngleRadians;
    }
    currentZone = SkateZone.idle;
    currentAccelEfficiency = 0.0;
    isOnOffTrackRough = false;
    _refreshCgazAngles(1.0);
  }

  void resetPeakSpeed() {
    peakSpeed = currentSpeed;
  }

  /// Hands off existing momentum smoothly when toggling Space into Roller-Blade mode.
  void seedFromVelocity(Vector2 initialVel, {required double fallbackHeading}) {
    velocity.setFrom(initialVel);
    if (velocity.length2 > 1.0) {
      _headingAngleRadians = math.atan2(velocity.y, velocity.x);
    } else {
      _headingAngleRadians = normalizeAngleRadians(fallbackHeading);
    }
    _virtualCameraAngleRadians = _headingAngleRadians;
    currentZone = SkateZone.idle;
    currentAccelEfficiency = 0.0;
    _refreshCgazAngles(1.0);
  }

  /// Projects velocity cleanly onto the actual post-collision displacement so
  /// grazing arena walls slides instead of sticking or preserving inward speed.
  void syncAfterCollision({
    required Vector2 desiredDelta,
    required Vector2 actualDelta,
    required double dt,
  }) {
    if (dt <= 1e-6) return;
    final diffSq = (desiredDelta - actualDelta).length2;
    if (diffSq > 0.25) {
      velocity.setFrom(actualDelta / dt);
      if (velocity.length2 > 1.0) {
        final prevOffset = cameraOffsetRadians;
        _headingAngleRadians = math.atan2(velocity.y, velocity.x);
        final maxOff =
            _config.quakeSkate.maxCameraOffsetDegrees * (math.pi / 180.0);
        _virtualCameraAngleRadians = normalizeAngleRadians(
          _headingAngleRadians + prevOffset.clamp(-maxOff, maxOff),
        );
      }
    }
  }

  double _baseSpeed(double externalMoveSpeedMultiplier) {
    return _config.hero.runSpeed *
        _config.quakeSkate.baseSpeedRunMultiplier *
        externalMoveSpeedMultiplier;
  }

  void _refreshCgazAngles(double externalMoveSpeedMultiplier) {
    final skate = _config.quakeSkate;
    final baseSpeed = _baseSpeed(externalMoveSpeedMultiplier);
    final speed = velocity.length;
    final maxSweetRad = skate.maxSweetSpotDegrees * (math.pi / 180.0);
    const double minOuterFloorRad = 0.5 * (math.pi / 180.0);

    final shrinkRatio = speed > baseSpeed
        ? math
              .pow(
                (baseSpeed / speed).clamp(0.0, 1.0),
                skate.sweetSpotShrinkPower,
              )
              .toDouble()
        : 1.0;

    currentMinAngleRadians = 0.0;
    currentSweetSpotOuterRadians = math.max(
      minOuterFloorRad,
      maxSweetRad * shrinkRatio,
    );
  }

  /// Advances world-space Virtual Camera + CGaz roller-blade physics by [dt].
  Vector2 update(
    double dt, {
    required int heldMask,
    double externalMoveSpeedMultiplier = 1.0,
    bool isOffTrack = false,
  }) {
    if (dt <= 0.0) return Vector2.zero();

    final skate = _config.quakeSkate;
    final baseSpeed = _baseSpeed(externalMoveSpeedMultiplier);
    final applyOffTrackFriction = isOffTrack && skate.offTrackFrictionEnabled;
    isOnOffTrackRough = applyOffTrackFriction;

    final wishDir = WasdBits.toDirection8(heldMask);
    var speed = velocity.length;

    // Off-track green grass friction in Race Track room (when enabled)
    final offTrackCap =
        _config.hero.runSpeed *
        skate.offTrackMaxSpeedRunMultiplier *
        externalMoveSpeedMultiplier;
    if (applyOffTrackFriction && speed > offTrackCap) {
      final excess = speed - offTrackCap;
      final bleed = excess * (1.0 - math.exp(-skate.offTrackDragPerSecond * dt));
      speed = math.max(offTrackCap, speed - bleed);
      if (velocity.length2 > 1e-6) {
        velocity
          ..normalize()
          ..scale(speed);
      }
    }

    final effectiveBaseTarget = applyOffTrackFriction
        ? math.min(baseSpeed, offTrackCap)
        : baseSpeed;

    // 1. Launch from standstill in any world-space WASD direction
    if (speed < 12.0) {
      if (wishDir == null) {
        velocity.setZero();
        currentZone = SkateZone.idle;
        currentAccelEfficiency = 0.0;
        _refreshCgazAngles(externalMoveSpeedMultiplier);
        return Vector2.zero();
      }
      final launchAngle = wishDir.angleRadians;
      _headingAngleRadians = launchAngle;
      _virtualCameraAngleRadians = launchAngle;
      final newSpeed = math.min(
        effectiveBaseTarget,
        speed + skate.baseAcceleration * effectiveBaseTarget * dt,
      );
      velocity.setValues(
        math.cos(launchAngle) * newSpeed,
        math.sin(launchAngle) * newSpeed,
      );
      currentZone = SkateZone.deadZone;
      currentAccelEfficiency = 0.0;
      if (newSpeed > peakSpeed) peakSpeed = newSpeed;
      _refreshCgazAngles(externalMoveSpeedMultiplier);
      return velocity * dt;
    }

    final velAngle = math.atan2(velocity.y, velocity.x);
    final maxOffsetRad = skate.maxCameraOffsetDegrees * (math.pi / 180.0);
    var camOffset = normalizeAngleRadians(_virtualCameraAngleRadians - velAngle);

    // 2. No WASD key held -> smooth roller-blade coast
    if (wishDir == null) {
      currentZone = SkateZone.idle;
      currentAccelEfficiency = 0.0;
      final decay = math.exp(-skate.coastFrictionPerSecond * dt);
      velocity.scale(decay);
      if (velocity.length < 6.0) {
        velocity.setZero();
      }
      _headingAngleRadians = velAngle;
      _virtualCameraAngleRadians = normalizeAngleRadians(velAngle + camOffset);
      _refreshCgazAngles(externalMoveSpeedMultiplier);
      return velocity * dt;
    }

    final wishAngle = wishDir.angleRadians;
    final wishOffset = normalizeAngleRadians(wishAngle - velAngle);
    final absWishOffset = wishOffset.abs();

    const double forwardThresholdRad = 20.0 * (math.pi / 180.0);
    const double adjacentThresholdRad = 55.0 * (math.pi / 180.0);
    const double brakeThresholdRad = 135.0 * (math.pi / 180.0);

    // 3. Opposite direction (> 135° behind velocity) -> intentional brake!
    if (absWishOffset > brakeThresholdRad) {
      currentZone = SkateZone.braking;
      currentAccelEfficiency = 0.0;
      final nextSpeed = math.max(0.0, speed - skate.brakeDeceleration * dt);
      final relax =
          skate.wCameraRecenterRateDegreesPerSecond * (math.pi / 180.0) * dt;
      if (camOffset.abs() <= relax) {
        camOffset = 0.0;
      } else {
        camOffset -= camOffset.sign * relax;
      }
      _headingAngleRadians = velAngle;
      _virtualCameraAngleRadians = normalizeAngleRadians(velAngle + camOffset);
      velocity.setValues(
        math.cos(velAngle) * nextSpeed,
        math.sin(velAngle) * nextSpeed,
      );
      _refreshCgazAngles(externalMoveSpeedMultiplier);
      return velocity * dt;
    }

    // 4. World-space Virtual Camera steering (works symmetrically across all 8 directions,
    //    including diagonals such as W+D with adjacent W / D!):
    // - Forward key (< 20° off vel): recenters needle smoothly toward 0° & ramps up to baseSpeed
    // - Adjacent ±45° key (20°..55°): sweeps needle across the < 45° shrinking sweet spot!
    // - Wide cornering key (55°..135°): turns needle faster for sharp corners with zero slowdown!
    final double targetCamOffset;
    final double camRateDeg;
    final bool canRampBaseSpeed;

    if (absWishOffset < forwardThresholdRad) {
      targetCamOffset = wishOffset;
      camRateDeg = skate.wCameraRecenterRateDegreesPerSecond;
      canRampBaseSpeed = true;
    } else if (absWishOffset <= adjacentThresholdRad) {
      targetCamOffset = wishOffset.clamp(-maxOffsetRad, maxOffsetRad);
      camRateDeg = skate.waCameraTurnRateDegreesPerSecond;
      canRampBaseSpeed = true;
    } else {
      targetCamOffset = wishOffset.clamp(-maxOffsetRad, maxOffsetRad);
      camRateDeg = skate.adCameraTurnRateDegreesPerSecond;
      canRampBaseSpeed = false;
    }

    final camDiff = targetCamOffset - camOffset;
    final maxCamStep = (camRateDeg * math.pi / 180.0) * dt;
    if (camDiff.abs() <= maxCamStep) {
      camOffset = targetCamOffset;
    } else {
      camOffset += camDiff.sign * maxCamStep;
    }
    camOffset = camOffset.clamp(-maxOffsetRad, maxOffsetRad);

    final nextCamAngle = normalizeAngleRadians(velAngle + camOffset);

    // Step B: Curve actual velocity slowly toward Virtual Camera needle
    // (harder to turn as speed climbs!)
    final speedRatio = baseSpeed / math.max(speed, baseSpeed);
    final turnScale = math.pow(speedRatio, 1.15).toDouble();
    final absCamOffset = camOffset.abs();
    final velTurnRateRad =
        (skate.baseTurnRateDegreesPerSecond * math.pi / 180.0) *
        turnScale *
        math.sin(absCamOffset.clamp(0.0, math.pi * 0.5));
    final velTurnStep =
        camOffset.sign * math.min(absCamOffset, velTurnRateRad * dt);
    final nextVelAngle = normalizeAngleRadians(velAngle + velTurnStep);

    // Evaluate live shrinking sweet-spot angle relative to the updated velocity!
    _refreshCgazAngles(externalMoveSpeedMultiplier);
    final effectiveOffset = normalizeAngleRadians(nextCamAngle - nextVelAngle);
    final absEffectiveOffset = effectiveOffset.abs();

    // Step C: Uncapped Shrinking Sweet-Spot Acceleration!
    var nextSpeed = speed;
    if (canRampBaseSpeed && nextSpeed < effectiveBaseTarget) {
      nextSpeed = math.min(
        effectiveBaseTarget,
        nextSpeed + skate.baseAcceleration * effectiveBaseTarget * dt,
      );
    }

    const double straightEpsilonRad = 0.25 * (math.pi / 180.0);
    if (absEffectiveOffset <= straightEpsilonRad) {
      currentZone = SkateZone.deadZone;
      currentAccelEfficiency = 0.0;
    } else if (absEffectiveOffset <= currentSweetSpotOuterRadians) {
      currentZone = SkateZone.sweetSpot;
      final progress = (absEffectiveOffset / currentSweetSpotOuterRadians)
          .clamp(0.0, 1.0);
      // Edge-weighted skill ramp: shallow spamming near 0° gives tiny gain;
      // riding right near the shrinking outer edge gives 100% peak power!
      currentAccelEfficiency = math
          .pow(progress, skate.sweetSpotRampExponent)
          .toDouble();
    } else {
      // Past the sweet spot: 0 acceleration and 0 slowdown (speed stays unchanged)!
      currentZone = SkateZone.overTurn;
      currentAccelEfficiency = 0.0;
    }

    if (!applyOffTrackFriction && currentAccelEfficiency > 0.0) {
      final quakeGain =
          skate.strafeAcceleration *
          baseSpeed *
          (baseSpeed / math.max(nextSpeed, baseSpeed)) *
          currentAccelEfficiency *
          dt;
      nextSpeed += quakeGain;
    }

    _headingAngleRadians = nextVelAngle;
    _virtualCameraAngleRadians = nextCamAngle;
    velocity.setValues(
      math.cos(nextVelAngle) * nextSpeed,
      math.sin(nextVelAngle) * nextSpeed,
    );

    if (nextSpeed > peakSpeed) {
      peakSpeed = nextSpeed;
    }
    _refreshCgazAngles(externalMoveSpeedMultiplier);

    return velocity * dt;
  }
}
