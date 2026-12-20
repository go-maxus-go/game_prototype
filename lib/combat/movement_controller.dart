import 'dart:math' as math;

import 'package:flame/components.dart';

import '../config/game_config.dart';
import 'combat_controller.dart';

enum MovementState {
  idle('Idle'),
  walking('Walk'),
  dashing('Dash'),
  running('Run');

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

  static bool areOrthogonal(int bit1, int bit2) {
    final v1 = (bit1 == w || bit1 == s);
    final v2 = (bit2 == w || bit2 == s);
    return v1 != v2;
  }

  static List<int> orthogonalBits(int bit) {
    if (bit == w || bit == s) return const [a, d];
    return const [w, s];
  }
}

/// Handles keyboard-only hero locomotion across 4 selectable control schemes:
/// 1. [HeroMovementMode.instant8Way]: classic instant 8-directional WASD + 2x dash/run.
/// 2. [HeroMovementMode.smoothTurn]: continuous 360° directional arrow that rotates
///    smoothly toward the held WASD direction over `turnTimePer45Seconds` while moving.
/// 3. [HeroMovementMode.tankSteer]: W forward, S backpedal (facing forward), A/D rotate 360°.
/// 4. [HeroMovementMode.momentumDrift]: physics acceleration & traction drift arcs.
class HeroMovementController {
  HeroMovementController({required this._config});

  static const double _maxTapHoldSeconds = 0.35;
  static const double _earlyDashSteerSeconds = 0.06;
  static const double _maxChordReleaseSkewSeconds = 0.18;
  static const double _tankBackpedalFactor = 0.65;

  GameConfig _config;
  GameConfig get config => _config;
  HeroMovementMode get mode => _config.hero.movementMode;
  bool get alwaysRun => _config.hero.alwaysRun;

  double _externalMoveSpeedMultiplier = 1.0;
  double get externalMoveSpeedMultiplier => _externalMoveSpeedMultiplier;
  void setExternalMoveSpeedMultiplier(double mult) {
    _externalMoveSpeedMultiplier = mult.clamp(0.2, 10.0);
  }

  double get _walkSpeed => _config.hero.walkSpeed * _externalMoveSpeedMultiplier;
  double get _runSpeed => _config.hero.runSpeed * _externalMoveSpeedMultiplier;
  /// Ensures active forward movement is in `running` whenever Always Run is enabled,
  /// even if transitioning directly from coasting/braking (`momentumDrift`) or backpedaling (`tankSteer`).
  void _ensureActiveMoveState() {
    if (_config.hero.alwaysRun) {
      state = MovementState.running;
    } else if (state == MovementState.idle) {
      state = MovementState.walking;
    }
  }

  MovementState state = MovementState.idle;

  // Continuous 360° facing/movement arrow angle in radians (0 = East, -pi/2 = North)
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

  /// Desired target angle from WASD in steering/drift modes (for ground arrow telemetry).
  double? get targetAngleRadians {
    if (mode == HeroMovementMode.smoothTurn ||
        mode == HeroMovementMode.momentumDrift) {
      return heldDirection?.angleRadians;
    }
    return null;
  }

  /// True when backpedaling in Tank mode (moving backward while facing forward).
  bool get isBackpedaling {
    if (mode != HeroMovementMode.tankSteer) return false;
    if (state == MovementState.dashing) return _dashIsBackstep;
    return (_heldMask & WasdBits.s) != 0 && (_heldMask & WasdBits.w) == 0;
  }

  /// True when actively rotating left/right via A/D in Tank mode.
  bool get isTankTurning {
    if (mode != HeroMovementMode.tankSteer) return false;
    final a = (_heldMask & WasdBits.a) != 0;
    final d = (_heldMask & WasdBits.d) != 0;
    return a != d;
  }

  double _now = 0.0;

  // Per-key tap tracking (indexed 0..3 for W, A, S, D)
  final List<double> _keyDownTime = List<double>.filled(4, -100.0);
  final List<double> _keyLastTapEndTime = List<double>.filled(4, -100.0);

  // Pending diagonal grace window when one key of a recent 2-key chord is double-tapped
  int _pendingDashBit = 0;
  double _pendingDashDeadline = -100.0;

  // Active movement dash state
  double _dashAngleRadians = Direction8.east.angleRadians;
  Direction8 get dashDirection => Direction8.fromAngle(_dashAngleRadians);
  double get dashAngleRadians => _dashAngleRadians;
  double _dashElapsed = 0.0;
  double _dashDuration = 0.20;
  double _dashDistance = 165.0;
  bool _dashCanUpgradeDiagonal = false;
  bool _dashIsBackstep = false;

  // Physics momentum state (used in HeroMovementMode.momentumDrift)
  final Vector2 _momentumVelocity = Vector2.zero();
  Vector2 get momentumVelocity => _momentumVelocity.clone();

  /// Progress [0..1] across the current movement dash.
  double get dashProgress => state == MovementState.dashing && _dashDuration > 0
      ? (_dashElapsed / _dashDuration).clamp(0.0, 1.0)
      : 0.0;

  /// True when the hero is performing a movement dash (double-tap WASD).
  bool get isMovementDashing => state == MovementState.dashing;

  /// True when the hero is running (after holding direction past a dash).
  bool get isRunning => state == MovementState.running;

  /// True when the hero is walking at base walk speed.
  bool get isWalking => state == MovementState.walking;

  Vector2 get _facingUnitVector =>
      Vector2(math.cos(_facingAngleRadians), math.sin(_facingAngleRadians));

  Vector2 get _dashUnitVector =>
      Vector2(math.cos(_dashAngleRadians), math.sin(_dashAngleRadians));

  double get _turnAngularSpeed =>
      (math.pi / 4.0) / _config.hero.turnTimePer45Seconds;

  /// Resolves the attack aim angle and dash flag appropriate for the current control mode.
  ({bool isDashing, double aimAngleRadians, Direction8 direction})
  resolveAttackHeading() {
    final allowDash = _config.hero.allowDashAttacks;
    switch (mode) {
      case HeroMovementMode.instant8Way:
        final dir = heldDirection;
        if (dir != null) {
          return (
            isDashing: allowDash,
            aimAngleRadians: dir.angleRadians,
            direction: dir,
          );
        }
        return (
          isDashing: false,
          aimAngleRadians: _facingAngleRadians,
          direction: facing,
        );
      case HeroMovementMode.smoothTurn:
        return (
          isDashing: allowDash && heldDirection != null,
          aimAngleRadians: _facingAngleRadians,
          direction: facing,
        );
      case HeroMovementMode.tankSteer:
        final forwardHeld =
            (_heldMask & WasdBits.w) != 0 && (_heldMask & WasdBits.s) == 0;
        return (
          isDashing: allowDash && forwardHeld,
          aimAngleRadians: _facingAngleRadians,
          direction: facing,
        );
      case HeroMovementMode.momentumDrift:
        final dir = heldDirection;
        if (dir != null) {
          final angle = _momentumVelocity.length > 25.0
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
  }

  /// Current movement velocity vector (px/s) for non-attack locomotion.
  Vector2 get currentVelocity {
    if (state == MovementState.dashing) {
      if (_dashDuration <= 0.0001 || _dashDistance <= 0.0) {
        return Vector2.zero();
      }
      return _dashUnitVector * (_dashDistance / _dashDuration);
    }

    switch (mode) {
      case HeroMovementMode.instant8Way:
        switch (state) {
          case MovementState.idle:
            return Vector2.zero();
          case MovementState.walking:
            final dir = heldDirection;
            if (dir == null) return Vector2.zero();
            return dir.unitVector * _walkSpeed;
          case MovementState.running:
            final dir = heldDirection;
            if (dir == null) return Vector2.zero();
            return dir.unitVector * _runSpeed;
          case MovementState.dashing:
            return Vector2.zero();
        }
      case HeroMovementMode.smoothTurn:
        switch (state) {
          case MovementState.idle:
            return Vector2.zero();
          case MovementState.walking:
            return _facingUnitVector * _walkSpeed;
          case MovementState.running:
            return _facingUnitVector * _runSpeed;
          case MovementState.dashing:
            return Vector2.zero();
        }
      case HeroMovementMode.tankSteer:
        final wHeld = (_heldMask & WasdBits.w) != 0;
        final sHeld = (_heldMask & WasdBits.s) != 0;
        if (wHeld && !sHeld) {
          final spd = state == MovementState.running ? _runSpeed : _walkSpeed;
          return _facingUnitVector * spd;
        }
        if (sHeld && !wHeld) {
          return -_facingUnitVector * (_walkSpeed * _tankBackpedalFactor);
        }
        return Vector2.zero();
      case HeroMovementMode.momentumDrift:
        return _momentumVelocity.clone();
    }
  }

  void updateConfig(GameConfig newConfig) {
    final prevMode = _config.hero.movementMode;
    final prevAlwaysRun = _config.hero.alwaysRun;
    _config = newConfig;
    if (prevMode != newConfig.hero.movementMode) {
      _momentumVelocity.setZero();
      _pendingDashBit = 0;
      _pendingDashDeadline = -100.0;
      _dashIsBackstep = false;
      _clearTapHistory();
      if (state == MovementState.dashing) {
        state = MovementState.idle;
      }
      _reconcileNonDashState();
    } else if (prevAlwaysRun != newConfig.hero.alwaysRun &&
        state != MovementState.dashing) {
      if (newConfig.hero.alwaysRun) {
        if (state == MovementState.walking) {
          final canUpgrade = switch (mode) {
            HeroMovementMode.tankSteer =>
              (_heldMask & WasdBits.w) != 0 && (_heldMask & WasdBits.s) == 0,
            HeroMovementMode.momentumDrift =>
              heldDirection != null || _momentumVelocity.length >= 4.0,
            HeroMovementMode.instant8Way ||
            HeroMovementMode.smoothTurn => heldDirection != null,
          };
          if (canUpgrade) {
            state = MovementState.running;
          }
        }
      } else if (state == MovementState.running) {
        state = MovementState.walking;
      }
    }
  }

  /// Resets all movement, dash, run, momentum, and held-key state (e.g., on room switch).
  void reset() {
    state = MovementState.idle;
    _heldMask = 0;
    _pendingDashBit = 0;
    _pendingDashDeadline = -100.0;
    _dashElapsed = 0.0;
    _dashCanUpgradeDiagonal = false;
    _dashIsBackstep = false;
    _momentumVelocity.setZero();
    _clearTapHistory();
  }

  /// Cancels any active movement dash, run, or drift momentum (e.g., when an attack starts),
  /// while preserving `_heldMask` so held keys remain accurate after combat.
  void cancelDashAndRun({bool preserveDriftWalkMomentum = false}) {
    if (state == MovementState.dashing || state == MovementState.running) {
      state = MovementState.idle;
    }
    _pendingDashBit = 0;
    _pendingDashDeadline = -100.0;
    _dashElapsed = 0.0;
    _dashCanUpgradeDiagonal = false;
    _dashIsBackstep = false;
    if (preserveDriftWalkMomentum && mode == HeroMovementMode.momentumDrift) {
      final maxWalk = _walkSpeed;
      if (_momentumVelocity.length > maxWalk) {
        _momentumVelocity.normalize();
        _momentumVelocity.scale(maxWalk);
      }
    } else {
      _momentumVelocity.setZero();
    }
    _clearTapHistory();
  }

  /// Advances movement at `walkSpeed` while the hero is performing an attack or combo
  /// (when `hero.walkDuringAttacks` is enabled). Never triggers dashes or sprint speed.
  Vector2 updateWalkDuringAttack(double dt) {
    _now += dt;
    _pendingDashBit = 0;
    _pendingDashDeadline = -100.0;
    _dashElapsed = 0.0;
    _dashCanUpgradeDiagonal = false;
    _dashIsBackstep = false;

    final walkSpd = _walkSpeed;
    switch (mode) {
      case HeroMovementMode.instant8Way:
        final dir = heldDirection;
        if (dir == null) {
          state = MovementState.idle;
          return Vector2.zero();
        }
        state = MovementState.walking;
        _facingAngleRadians = dir.angleRadians;
        return dir.unitVector * (walkSpd * dt);

      case HeroMovementMode.smoothTurn:
        final target = heldDirection;
        if (target == null) {
          state = MovementState.idle;
          return Vector2.zero();
        }
        state = MovementState.walking;
        final startAngle = _facingAngleRadians;
        final diff = normalizeAngleRadians(target.angleRadians - startAngle);
        final maxStep = _turnAngularSpeed * dt;
        final double appliedStep;
        if (diff.abs() <= maxStep) {
          appliedStep = diff;
          _facingAngleRadians = target.angleRadians;
        } else {
          appliedStep = (diff >= 0 ? 1.0 : -1.0) * maxStep;
          _facingAngleRadians = normalizeAngleRadians(startAngle + appliedStep);
        }
        final moveAngle = normalizeAngleRadians(startAngle + appliedStep * 0.5);
        return Vector2(math.cos(moveAngle), math.sin(moveAngle)) * (walkSpd * dt);

      case HeroMovementMode.tankSteer:
        final aHeld = (_heldMask & WasdBits.a) != 0;
        final dHeld = (_heldMask & WasdBits.d) != 0;
        final wHeld = (_heldMask & WasdBits.w) != 0;
        final sHeld = (_heldMask & WasdBits.s) != 0;

        final startAngle = _facingAngleRadians;
        final turnSign = (dHeld ? 1 : 0) - (aHeld ? 1 : 0);
        final appliedStep = turnSign * _turnAngularSpeed * dt;
        if (turnSign != 0) {
          _facingAngleRadians = normalizeAngleRadians(startAngle + appliedStep);
        }
        final moveAngle = normalizeAngleRadians(startAngle + appliedStep * 0.5);
        final fwd = Vector2(math.cos(moveAngle), math.sin(moveAngle));
        if (wHeld && !sHeld) {
          state = MovementState.walking;
          return fwd * (walkSpd * dt);
        }
        if (sHeld && !wHeld) {
          state = MovementState.walking;
          return -fwd * (walkSpd * _tankBackpedalFactor * dt);
        }
        state = MovementState.idle;
        return Vector2.zero();

      case HeroMovementMode.momentumDrift:
        final dir = heldDirection;
        final targetVel = dir != null ? dir.unitVector * walkSpd : Vector2.zero();
        final responsiveness = dir != null
            ? _config.hero.driftResponsiveness
            : _config.hero.driftResponsiveness * 1.35;
        final alpha = 1.0 - math.exp(-responsiveness * dt);
        _momentumVelocity.add((targetVel - _momentumVelocity) * alpha);

        final speedMag = _momentumVelocity.length;
        if (dir == null && speedMag < 4.0) {
          _momentumVelocity.setZero();
          state = MovementState.idle;
          return Vector2.zero();
        }
        state = MovementState.walking;
        if (speedMag > 8.0) {
          _facingAngleRadians = math.atan2(
            _momentumVelocity.y,
            _momentumVelocity.x,
          );
        }
        return _momentumVelocity * dt;
    }
  }

  void _clearTapHistory() {
    for (var i = 0; i < 4; i++) {
      _keyDownTime[i] = -100.0;
      _keyLastTapEndTime[i] = -100.0;
    }
  }

  static int _bitIndex(int bit) {
    switch (bit) {
      case WasdBits.w:
        return 0;
      case WasdBits.a:
        return 1;
      case WasdBits.s:
        return 2;
      case WasdBits.d:
      default:
        return 3;
    }
  }

  /// Synchronizes the exact currently held WASD bitmask.
  /// Call on key-down and key-up events (key repeats keep the mask identical,
  /// so they produce zero edge transitions and never cause false double-taps).
  void syncHeldMask(int newMask, {required bool movementLocked}) {
    final prevMask = _heldMask;
    if (newMask == prevMask) return;

    final pressed = newMask & ~prevMask;
    final released = prevMask & ~newMask;
    _heldMask = newMask;

    // Handle releases first so opposing key swaps stay clean
    if (released != 0) {
      for (final bit in WasdBits.all) {
        if ((released & bit) != 0) {
          _onBitReleased(bit, movementLocked: movementLocked);
        }
      }
    }

    if (pressed != 0) {
      for (final bit in WasdBits.all) {
        if ((pressed & bit) != 0) {
          _onBitPressed(bit, movementLocked: movementLocked);
        }
      }
    }

    if (!movementLocked) {
      _reconcileNonDashState();
    }
  }

  void _onBitReleased(int bit, {required bool movementLocked}) {
    final idx = _bitIndex(bit);
    final downAt = _keyDownTime[idx];
    _keyDownTime[idx] = -100.0;

    if (!movementLocked &&
        state != MovementState.dashing &&
        downAt >= 0.0 &&
        (_now - downAt) <= _maxTapHoldSeconds) {
      _keyLastTapEndTime[idx] = _now;
    }
  }

  void _onBitPressed(int bit, {required bool movementLocked}) {
    final idx = _bitIndex(bit);
    if (movementLocked) {
      _keyDownTime[idx] = -100.0;
      _keyLastTapEndTime[idx] = -100.0;
      return;
    }

    // Tank mode: only W (forward dash) and S (backstep dash) use double-tap dash;
    // A and D strictly rotate the hero's aim arrow.
    if (mode == HeroMovementMode.tankSteer) {
      if (state == MovementState.dashing) return;
      if (bit != WasdBits.w && bit != WasdBits.s) return;

      final tapWindow = _config.hero.doubleTapWindowSeconds;
      final lastEnd = _keyLastTapEndTime[idx];
      final isDoubleTap = lastEnd >= 0.0 && (_now - lastEnd) <= tapWindow;
      _keyDownTime[idx] = _now;

      if (!isDoubleTap) return;
      _keyLastTapEndTime[idx] = -100.0;

      if (bit == WasdBits.w) {
        _startAngleDash(
          angleRadians: _facingAngleRadians,
          canUpgradeDiagonal: false,
          isBackstep: false,
        );
      } else {
        _startAngleDash(
          angleRadians: normalizeAngleRadians(_facingAngleRadians + math.pi),
          canUpgradeDiagonal: false,
          isBackstep: true,
        );
      }
      return;
    }

    // Standard 8-way double-tap + diagonal chord logic (Instant8Way, SmoothTurn, MomentumDrift)
    if (state == MovementState.dashing) {
      if (_dashCanUpgradeDiagonal && _dashElapsed <= _earlyDashSteerSeconds) {
        final combined = WasdBits.toDirection8(_heldMask);
        if (combined != null && combined != dashDirection) {
          _dashAngleRadians = combined.angleRadians;
          _facingAngleRadians = combined.angleRadians;
          _dashCanUpgradeDiagonal = false;
        }
      }
      return;
    }

    final tapWindow = _config.hero.doubleTapWindowSeconds;
    final chordGrace = _config.hero.chordGraceSeconds;

    // Case 1: Already opened a diagonal chord grace window after double-tapping one key
    if (_pendingDashBit != 0 &&
        _now <= _pendingDashDeadline &&
        WasdBits.areOrthogonal(_pendingDashBit, bit)) {
      final combinedDir = WasdBits.toDirection8(_pendingDashBit | bit);
      if (combinedDir != null) {
        _startDash(combinedDir, canUpgradeDiagonal: false);
        return;
      }
    }

    final lastEnd = _keyLastTapEndTime[idx];
    final isDoubleTap = lastEnd >= 0.0 && (_now - lastEnd) <= tapWindow;
    _keyDownTime[idx] = _now;

    if (!isDoubleTap) {
      return;
    }

    _keyLastTapEndTime[idx] = -100.0;

    final currentDir = WasdBits.toDirection8(_heldMask);
    for (final ortho in WasdBits.orthogonalBits(bit)) {
      if ((_heldMask & ortho) != 0 && currentDir != null) {
        _startDash(currentDir, canUpgradeDiagonal: false);
        return;
      }
    }

    var expectDiagonalPartner = false;
    for (final ortho in WasdBits.orthogonalBits(bit)) {
      final orthoEnd = _keyLastTapEndTime[_bitIndex(ortho)];
      if (orthoEnd >= 0.0 &&
          (_now - orthoEnd) <= tapWindow &&
          (orthoEnd - lastEnd).abs() <= _maxChordReleaseSkewSeconds) {
        expectDiagonalPartner = true;
        break;
      }
    }

    if (expectDiagonalPartner) {
      _pendingDashBit = bit;
      _pendingDashDeadline = _now + chordGrace;
      return;
    }

    final dashDir = WasdBits.toDirection8(bit);
    if (dashDir != null) {
      _startDash(dashDir, canUpgradeDiagonal: true);
    }
  }

  void _startDash(Direction8 dir, {required bool canUpgradeDiagonal}) {
    _startAngleDash(
      angleRadians: dir.angleRadians,
      canUpgradeDiagonal: canUpgradeDiagonal,
      isBackstep: false,
    );
  }

  void _startAngleDash({
    required double angleRadians,
    required bool canUpgradeDiagonal,
    required bool isBackstep,
  }) {
    _pendingDashBit = 0;
    _pendingDashDeadline = -100.0;
    _clearTapHistory();

    final normAngle = normalizeAngleRadians(angleRadians);
    if (!isBackstep) {
      _facingAngleRadians = normAngle;
    }
    _dashAngleRadians = normAngle;
    _dashDistance = _config.hero.dashDistance;
    _dashDuration = _config.hero.dashDuration;
    _dashElapsed = 0.0;
    _dashCanUpgradeDiagonal = canUpgradeDiagonal;
    _dashIsBackstep = isBackstep;

    if (_dashDistance <= 0.1 || _dashDuration <= 0.001) {
      if (mode == HeroMovementMode.tankSteer) {
        final wHeld = (_heldMask & WasdBits.w) != 0;
        final sHeld = (_heldMask & WasdBits.s) != 0;
        state = (!isBackstep && wHeld && !sHeld)
            ? MovementState.running
            : ((wHeld != sHeld) ? MovementState.walking : MovementState.idle);
      } else {
        state = heldDirection != null
            ? MovementState.running
            : MovementState.idle;
      }
      return;
    }

    state = MovementState.dashing;
  }

  void _reconcileNonDashState() {
    if (state == MovementState.dashing) return;

    switch (mode) {
      case HeroMovementMode.instant8Way:
        final dir = heldDirection;
        if (dir == null) {
          state = MovementState.idle;
          return;
        }
        _facingAngleRadians = dir.angleRadians;
        _ensureActiveMoveState();
      case HeroMovementMode.smoothTurn:
        final dir = heldDirection;
        if (dir == null) {
          state = MovementState.idle;
          return;
        }
        // Notice: do NOT snap _facingAngleRadians here — let update() smoothly
        // rotate the movement arrow toward dir.angleRadians over turnTimePer45Seconds!
        _ensureActiveMoveState();
      case HeroMovementMode.tankSteer:
        final wHeld = (_heldMask & WasdBits.w) != 0;
        final sHeld = (_heldMask & WasdBits.s) != 0;
        if (wHeld && !sHeld) {
          _ensureActiveMoveState();
        } else if (sHeld && !wHeld) {
          state = MovementState.walking;
        } else {
          state = MovementState.idle;
        }
      case HeroMovementMode.momentumDrift:
        final dir = heldDirection;
        if (dir != null) {
          _ensureActiveMoveState();
        } else if (_momentumVelocity.length < 4.0) {
          state = MovementState.idle;
        } else if (state == MovementState.running && !_config.hero.alwaysRun) {
          // Released keys while sprinting (Always Run OFF) -> drop to walking/braking state
          state = MovementState.walking;
        } else if (state == MovementState.walking && _config.hero.alwaysRun) {
          state = MovementState.running;
        }
    }
  }

  /// Advances internal timers, pending chord grace windows, steering/momentum physics,
  /// and active dash state. Returns the displacement vector (`velocity * dt`) to apply.
  Vector2 update(double dt, {required bool movementLocked}) {
    _now += dt;

    if (movementLocked) {
      if (state != MovementState.idle || _momentumVelocity.length2 > 0) {
        cancelDashAndRun();
      }
      return Vector2.zero();
    }

    // Expire pending diagonal chord window -> fall back to dashing in the first key's direction
    if (_pendingDashBit != 0 && _now + 1e-9 >= _pendingDashDeadline) {
      final fallbackDir = WasdBits.toDirection8(_pendingDashBit);
      _pendingDashBit = 0;
      _pendingDashDeadline = -100.0;
      if (fallbackDir != null && state != MovementState.dashing) {
        _startDash(fallbackDir, canUpgradeDiagonal: false);
      }
    }

    if (state == MovementState.dashing) {
      return _updateDash(dt);
    }

    switch (mode) {
      case HeroMovementMode.instant8Way:
        return _updateInstant8Way(dt);
      case HeroMovementMode.smoothTurn:
        return _updateSmoothTurn(dt);
      case HeroMovementMode.tankSteer:
        return _updateTankSteer(dt);
      case HeroMovementMode.momentumDrift:
        return _updateMomentumDrift(dt);
    }
  }

  Vector2 _updateDash(double dt) {
    final remainingDash = math.max(0.0, _dashDuration - _dashElapsed);
    final dashUnit = _dashUnitVector;
    if (dt + 1e-9 < remainingDash) {
      _dashElapsed += dt;
      final speed = _dashDistance / _dashDuration;
      return dashUnit * (speed * dt);
    }

    // Complete exact remaining dash distance, then transition into running/walking/idle.
    final dashDisplacement = remainingDash > 0
        ? dashUnit * ((_dashDistance / _dashDuration) * remainingDash)
        : Vector2.zero();
    final leftoverDt = math.max(0.0, dt - remainingDash);
    _dashElapsed = _dashDuration;
    _dashCanUpgradeDiagonal = false;
    final wasBackstep = _dashIsBackstep;
    _dashIsBackstep = false;

    switch (mode) {
      case HeroMovementMode.instant8Way:
        final dir = heldDirection;
        if (dir != null) {
          state = MovementState.running;
          _facingAngleRadians = dir.angleRadians;
          if (leftoverDt > 0) {
            return dashDisplacement +
                dir.unitVector * (_runSpeed * leftoverDt);
          }
        } else {
          state = MovementState.idle;
        }
        return dashDisplacement;

      case HeroMovementMode.smoothTurn:
        final dir = heldDirection;
        if (dir != null) {
          state = MovementState.running;
          if (leftoverDt > 0) {
            return dashDisplacement + _updateSmoothTurn(leftoverDt);
          }
        } else {
          state = MovementState.idle;
        }
        return dashDisplacement;

      case HeroMovementMode.tankSteer:
        final wHeld = (_heldMask & WasdBits.w) != 0;
        final sHeld = (_heldMask & WasdBits.s) != 0;
        if (!wasBackstep && wHeld && !sHeld) {
          state = MovementState.running;
          if (leftoverDt > 0) {
            return dashDisplacement + _updateTankSteer(leftoverDt);
          }
        } else if (sHeld && !wHeld) {
          state = MovementState.walking;
          if (leftoverDt > 0) {
            return dashDisplacement + _updateTankSteer(leftoverDt);
          }
        } else {
          state = MovementState.idle;
        }
        return dashDisplacement;

      case HeroMovementMode.momentumDrift:
        final dir = heldDirection;
        if (dir != null) {
          state = MovementState.running;
          _momentumVelocity.setFrom(dashUnit * _runSpeed);
          if (leftoverDt > 0) {
            return dashDisplacement + _updateMomentumDrift(leftoverDt);
          }
        } else {
          _momentumVelocity.setFrom(dashUnit * (_walkSpeed * 0.45));
          state = _config.hero.alwaysRun
              ? MovementState.running
              : MovementState.walking;
          if (leftoverDt > 0) {
            return dashDisplacement + _updateMomentumDrift(leftoverDt);
          }
        }
        return dashDisplacement;
    }
  }

  Vector2 _updateInstant8Way(double dt) {
    final dir = heldDirection;
    if (dir == null) {
      state = MovementState.idle;
      return Vector2.zero();
    }
    _facingAngleRadians = dir.angleRadians;
    _ensureActiveMoveState();
    final speed = state == MovementState.running ? _runSpeed : _walkSpeed;
    return dir.unitVector * (speed * dt);
  }

  /// Mode 1: Smooth Turn Arrow — hero continues moving in the current arrow direction
  /// while the arrow rotates smoothly toward the pressed WASD direction over
  /// `turnTimePer45Seconds` per 45° step.
  Vector2 _updateSmoothTurn(double dt) {
    final target = heldDirection;
    if (target == null) {
      state = MovementState.idle;
      return Vector2.zero();
    }

    _ensureActiveMoveState();

    final startAngle = _facingAngleRadians;
    final diff = normalizeAngleRadians(target.angleRadians - startAngle);
    final maxStep = _turnAngularSpeed * dt;
    final double appliedStep;
    if (diff.abs() <= maxStep) {
      appliedStep = diff;
      _facingAngleRadians = target.angleRadians;
    } else {
      appliedStep = (diff >= 0 ? 1.0 : -1.0) * maxStep;
      _facingAngleRadians = normalizeAngleRadians(startAngle + appliedStep);
    }

    // Use midpoint angle during this frame for smooth, frame-rate-independent curved arcs
    final moveAngle = normalizeAngleRadians(startAngle + appliedStep * 0.5);
    final speed = state == MovementState.running ? _runSpeed : _walkSpeed;
    return Vector2(math.cos(moveAngle), math.sin(moveAngle)) * (speed * dt);
  }

  /// Mode 2: Tank / Forward + Rotate — A/D rotates 360° arrow left/right,
  /// W moves forward along the arrow, S backpedals while keeping aim forward.
  Vector2 _updateTankSteer(double dt) {
    final aHeld = (_heldMask & WasdBits.a) != 0;
    final dHeld = (_heldMask & WasdBits.d) != 0;
    final wHeld = (_heldMask & WasdBits.w) != 0;
    final sHeld = (_heldMask & WasdBits.s) != 0;

    final startAngle = _facingAngleRadians;
    final turnSign = (dHeld ? 1 : 0) - (aHeld ? 1 : 0);
    final appliedStep = turnSign * _turnAngularSpeed * dt;
    if (turnSign != 0) {
      _facingAngleRadians = normalizeAngleRadians(startAngle + appliedStep);
    }
    final moveAngle = normalizeAngleRadians(startAngle + appliedStep * 0.5);
    final fwd = Vector2(math.cos(moveAngle), math.sin(moveAngle));

    if (wHeld && !sHeld) {
      _ensureActiveMoveState();
      final speed = state == MovementState.running ? _runSpeed : _walkSpeed;
      return fwd * (speed * dt);
    }
    if (sHeld && !wHeld) {
      state = MovementState.walking;
      return -fwd * (_walkSpeed * _tankBackpedalFactor * dt);
    }

    state = MovementState.idle;
    return Vector2.zero();
  }

  /// Mode 3: Momentum / Drift — physics velocity smoothly accelerates/drifts toward
  /// WASD thrust direction and glides to a crisp stop when keys are released.
  Vector2 _updateMomentumDrift(double dt) {
    final dir = heldDirection;
    final Vector2 targetVel;
    if (dir != null) {
      _ensureActiveMoveState();
      final speed = state == MovementState.running ? _runSpeed : _walkSpeed;
      targetVel = dir.unitVector * speed;
    } else {
      targetVel = Vector2.zero();
      if (state == MovementState.running && !_config.hero.alwaysRun) {
        state = MovementState.walking;
      } else if (state == MovementState.walking && _config.hero.alwaysRun) {
        state = MovementState.running;
      }
    }

    final responsiveness = dir != null
        ? _config.hero.driftResponsiveness
        : _config.hero.driftResponsiveness * 1.35;
    final alpha = 1.0 - math.exp(-responsiveness * dt);
    _momentumVelocity.add((targetVel - _momentumVelocity) * alpha);

    final speedMag = _momentumVelocity.length;
    if (dir == null && speedMag < 4.0) {
      _momentumVelocity.setZero();
      state = MovementState.idle;
      return Vector2.zero();
    }

    if (speedMag > 8.0) {
      _facingAngleRadians = math.atan2(
        _momentumVelocity.y,
        _momentumVelocity.x,
      );
      if (state == MovementState.idle) {
        state = _config.hero.alwaysRun
            ? MovementState.running
            : MovementState.walking;
      }
    }

    return _momentumVelocity * dt;
  }
}
