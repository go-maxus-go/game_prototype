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

/// Handles 8-directional walking, double-tap dashing (with diagonal chord
/// tolerance such as `WD + WD` even with a short delay between `W` and `D`),
/// and transitioning into running when the dashed direction stays held.
class HeroMovementController {
  HeroMovementController({required this._config});

  static const double _maxTapHoldSeconds = 0.35;
  static const double _earlyDashSteerSeconds = 0.06;
  static const double _maxChordReleaseSkewSeconds = 0.18;

  GameConfig _config;
  GameConfig get config => _config;

  MovementState state = MovementState.idle;
  Direction8 facing = Direction8.east;

  int _heldMask = 0;
  int get heldMask => _heldMask;

  Direction8? get heldDirection => WasdBits.toDirection8(_heldMask);

  double _now = 0.0;

  // Per-key tap tracking (indexed 0..3 for W, A, S, D)
  final List<double> _keyDownTime = List<double>.filled(4, -100.0);
  final List<double> _keyLastTapEndTime = List<double>.filled(4, -100.0);

  // Pending diagonal grace window when one key of a recent 2-key chord is double-tapped
  int _pendingDashBit = 0;
  double _pendingDashDeadline = -100.0;

  // Active movement dash state
  Direction8 _dashDirection = Direction8.east;
  Direction8 get dashDirection => _dashDirection;
  double _dashElapsed = 0.0;
  double _dashDuration = 0.20;
  double _dashDistance = 165.0;
  bool _dashCanUpgradeDiagonal = false;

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

  /// Current movement velocity vector (px/s) for non-attack locomotion.
  Vector2 get currentVelocity {
    switch (state) {
      case MovementState.idle:
        return Vector2.zero();
      case MovementState.walking:
        final dir = heldDirection;
        if (dir == null) return Vector2.zero();
        return dir.unitVector * _config.hero.walkSpeed;
      case MovementState.running:
        final dir = heldDirection;
        if (dir == null) return Vector2.zero();
        return dir.unitVector * _config.hero.runSpeed;
      case MovementState.dashing:
        if (_dashDuration <= 0.0001 || _dashDistance <= 0.0) {
          return Vector2.zero();
        }
        return _dashDirection.unitVector * (_dashDistance / _dashDuration);
    }
  }

  void updateConfig(GameConfig newConfig) {
    _config = newConfig;
  }

  /// Resets all movement, dash, run, and held-key state (e.g., on room switch).
  void reset() {
    state = MovementState.idle;
    _heldMask = 0;
    _pendingDashBit = 0;
    _pendingDashDeadline = -100.0;
    _dashElapsed = 0.0;
    _dashCanUpgradeDiagonal = false;
    _clearTapHistory();
  }

  /// Cancels any active movement dash or run (e.g., when an attack starts),
  /// while preserving `_heldMask` so held keys remain accurate after combat.
  void cancelDashAndRun() {
    if (state == MovementState.dashing || state == MovementState.running) {
      state = MovementState.idle;
    }
    _pendingDashBit = 0;
    _pendingDashDeadline = -100.0;
    _dashElapsed = 0.0;
    _dashCanUpgradeDiagonal = false;
    _clearTapHistory();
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

    // If we just started a cardinal dash moments ago and an orthogonal key lands
    // immediately (e.g. slight delay between W and D on tap 2), upgrade to diagonal!
    if (state == MovementState.dashing) {
      if (_dashCanUpgradeDiagonal && _dashElapsed <= _earlyDashSteerSeconds) {
        final combined = WasdBits.toDirection8(_heldMask);
        if (combined != null && combined != _dashDirection) {
          _dashDirection = combined;
          facing = combined;
          _dashCanUpgradeDiagonal = false;
        }
      }
      return;
    }

    final tapWindow = _config.hero.doubleTapWindowSeconds;
    final chordGrace = _config.hero.chordGraceSeconds;

    // Case 1: We already opened a diagonal chord grace window after double-tapping
    // one key (e.g. W), and now an orthogonal key (e.g. D) arrived within grace!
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

    // Double-tap detected on `bit`! Consume its tap-end timestamp.
    _keyLastTapEndTime[idx] = -100.0;

    // If an orthogonal key is ALREADY held right now (e.g., overlapping WD+WD
    // or holding D while double-tapping W), immediately dash in the combined 8-way direction!
    final currentDir = WasdBits.toDirection8(_heldMask);
    for (final ortho in WasdBits.orthogonalBits(bit)) {
      if ((_heldMask & ortho) != 0 && currentDir != null) {
        _startDash(currentDir, canUpgradeDiagonal: false);
        return;
      }
    }

    // Check if an orthogonal key was part of the same Tap-1 chord (e.g., player
    // tapped WD together on Tap 1 and just pressed W first on Tap 2 — D will arrive in ~30-90ms!).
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

    // Pure cardinal double-tap! Dash immediately, with tiny early-steer window
    // in case an orthogonal key lands within 60ms.
    final dashDir = WasdBits.toDirection8(bit);
    if (dashDir != null) {
      _startDash(dashDir, canUpgradeDiagonal: true);
    }
  }

  void _startDash(Direction8 dir, {required bool canUpgradeDiagonal}) {
    _pendingDashBit = 0;
    _pendingDashDeadline = -100.0;
    _clearTapHistory();

    facing = dir;
    _dashDirection = dir;
    _dashDistance = _config.hero.dashDistance;
    _dashDuration = _config.hero.dashDuration;
    _dashElapsed = 0.0;
    _dashCanUpgradeDiagonal = canUpgradeDiagonal;

    if (_dashDistance <= 0.1 || _dashDuration <= 0.001) {
      state = heldDirection != null
          ? MovementState.running
          : MovementState.idle;
      return;
    }

    state = MovementState.dashing;
  }

  void _reconcileNonDashState() {
    if (state == MovementState.dashing) return;
    final dir = heldDirection;
    if (dir == null) {
      state = MovementState.idle;
      return;
    }
    facing = dir;
    if (state == MovementState.idle) {
      state = MovementState.walking;
    }
  }

  /// Advances internal timers, pending chord grace windows, and active dash state.
  /// Returns the displacement vector (`velocity * dt`) to apply to the hero this frame.
  Vector2 update(double dt, {required bool movementLocked}) {
    _now += dt;

    if (movementLocked) {
      if (state != MovementState.idle) {
        cancelDashAndRun();
      }
      return Vector2.zero();
    }

    // Expire pending diagonal chord window -> fall back to dashing in the first key's cardinal direction
    if (_pendingDashBit != 0 && _now + 1e-9 >= _pendingDashDeadline) {
      final fallbackDir = WasdBits.toDirection8(_pendingDashBit);
      _pendingDashBit = 0;
      _pendingDashDeadline = -100.0;
      if (fallbackDir != null && state != MovementState.dashing) {
        _startDash(fallbackDir, canUpgradeDiagonal: false);
      }
    }

    if (state == MovementState.dashing) {
      final remainingDash = math.max(0.0, _dashDuration - _dashElapsed);
      if (dt + 1e-9 < remainingDash) {
        _dashElapsed += dt;
        final speed = _dashDistance / _dashDuration;
        return _dashDirection.unitVector * (speed * dt);
      } else {
        // Complete the exact remaining dash distance, then immediately transition to
        // running (if direction is still pressed) or idle (if released).
        final dashDisplacement = remainingDash > 0
            ? _dashDirection.unitVector *
                  ((_dashDistance / _dashDuration) * remainingDash)
            : Vector2.zero();
        final leftoverDt = math.max(0.0, dt - remainingDash);
        _dashElapsed = _dashDuration;
        _dashCanUpgradeDiagonal = false;

        final dir = heldDirection;
        if (dir != null) {
          state = MovementState.running;
          facing = dir;
          if (leftoverDt > 0) {
            return dashDisplacement +
                dir.unitVector * (_config.hero.runSpeed * leftoverDt);
          }
        } else {
          state = MovementState.idle;
        }
        return dashDisplacement;
      }
    }

    _reconcileNonDashState();
    return currentVelocity * dt;
  }
}
