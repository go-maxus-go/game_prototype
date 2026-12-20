import 'dart:math' as math;

import 'package:flame/components.dart';

import '../config/game_config.dart';

/// Clockwise 8-way directions matching the 8 rows (0..7) of the
/// 2D HD Character Knight spritesheets.
enum Direction8 {
  east(0, 1.0, 0.0, 0.0, 'E'),
  southEast(1, 0.70710678, 0.70710678, math.pi * 0.25, 'SE'),
  south(2, 0.0, 1.0, math.pi * 0.5, 'S'),
  southWest(3, -0.70710678, 0.70710678, math.pi * 0.75, 'SW'),
  west(4, -1.0, 0.0, math.pi, 'W'),
  northWest(5, -0.70710678, -0.70710678, -math.pi * 0.75, 'NW'),
  north(6, 0.0, -1.0, -math.pi * 0.5, 'N'),
  northEast(7, 0.70710678, -0.70710678, -math.pi * 0.25, 'NE');

  const Direction8(
    this.spriteRow,
    this.dx,
    this.dy,
    this.angleRadians,
    this.shortLabel,
  );

  final int spriteRow;
  final double dx;
  final double dy;
  final double angleRadians;
  final String shortLabel;

  Vector2 get unitVector => Vector2(dx, dy);

  static Direction8? fromWasd({
    required bool w,
    required bool a,
    required bool s,
    required bool d,
  }) {
    final ix = (d ? 1 : 0) - (a ? 1 : 0);
    final iy = (s ? 1 : 0) - (w ? 1 : 0);
    if (ix == 0 && iy == 0) return null;
    if (ix == 1 && iy == 0) return Direction8.east;
    if (ix == 1 && iy == 1) return Direction8.southEast;
    if (ix == 0 && iy == 1) return Direction8.south;
    if (ix == -1 && iy == 1) return Direction8.southWest;
    if (ix == -1 && iy == 0) return Direction8.west;
    if (ix == -1 && iy == -1) return Direction8.northWest;
    if (ix == 0 && iy == -1) return Direction8.north;
    return Direction8.northEast;
  }

  /// Maps any continuous radian angle (0 = East, +pi/2 = South, -pi/2 = North)
  /// onto the nearest of the 8 discrete directions.
  static Direction8 fromAngle(double radians) {
    final norm = ((radians % (2 * math.pi)) + (2 * math.pi)) % (2 * math.pi);
    final octant = ((norm + math.pi / 8) / (math.pi / 4)).floor() % 8;
    return Direction8.values[octant];
  }
}

/// Normalizes an angle in radians into `(-pi, pi]`.
double normalizeAngleRadians(double radians) {
  var a = radians % (2 * math.pi);
  if (a > math.pi) a -= 2 * math.pi;
  if (a <= -math.pi) a += 2 * math.pi;
  return a;
}

enum AttackPhase {
  idle('Idle'),
  backSwing('Back Swing'),
  forwardSwing('Forward Swing'),
  hit('HIT!'),
  returnPhase('Return');

  const AttackPhase(this.label);
  final String label;
}

enum CombatFeedback {
  none(''),
  comboTriggered('COMBO!'),
  comboMoveTriggered('COMBO FINISHER!'),
  specialTriggered('3RD COMBO SPECIAL!'),
  tooEarlyComboDropped('TOO EARLY — CANCELLED'),
  windowMissed('TOO LATE'),
  missedTargetReset('MISS — NO TARGET'),
  weaponSwitched('WEAPON SWITCHED');

  const CombatFeedback(this.label);
  final String label;
}

/// Category of timing / outcome for hit log entries in the practice room.
enum HitLogCategory {
  tooEarly('TOO EARLY'),
  tooLate('TOO LATE'),
  combo('COMBO'),
  miss('MISS');

  const HitLogCategory(this.label);
  final String label;
}

/// A structured record of an attack timing / outcome event for the practice room log.
class HitLogEntry {
  const HitLogEntry({
    required this.id,
    required this.category,
    required this.message,
    required this.weapon,
    required this.kind,
    required this.comboCount,
    required this.timestampSeconds,
  });

  final int id;
  final HitLogCategory category;
  final String message;
  final WeaponType weapon;
  final AttackKind kind;
  final int comboCount;
  final double timestampSeconds;
}

class QueuedAttack {
  const QueuedAttack({
    required this.kind,
    required this.dashDirection,
    required this.isCombo,
    this.aimAngleRadians,
    this.dashAttack,
    this.fromEarlyBuffer = false,
  });

  final AttackKind kind;
  final Direction8? dashDirection;
  final bool isCombo;
  final double? aimAngleRadians;
  final bool? dashAttack;
  final bool fromEarlyBuffer;
}

/// Active swing geometry & parameters exposed for hit detection and VFX.
class ActiveSwingSpec {
  ActiveSwingSpec({
    required this.swingId,
    required this.weapon,
    required this.kind,
    required this.direction,
    double? facingAngleRadians,
    required this.attackNumberInCombo,
    required this.isSpecialThirdHit,
    this.comboMove,
    this.repeatIndex = 1,
    this.repeatTotal = 1,
    required this.damage,
    required this.range,
    required this.angleDegrees,
    required this.is360Spin,
    required this.stunDurationSeconds,
    required this.knockbackDistance,
    required this.isDashing,
    required this.dashDistance,
  }) : facingAngleRadians = facingAngleRadians ?? direction.angleRadians;

  final int swingId;
  final WeaponType weapon;
  final AttackKind kind;
  final Direction8 direction;
  final double facingAngleRadians;
  final int attackNumberInCombo;
  final bool isSpecialThirdHit;
  final WeaponComboMove? comboMove;
  final int repeatIndex;
  final int repeatTotal;
  final double damage;
  final double range;
  final double angleDegrees;
  final bool is360Spin;
  final double stunDurationSeconds;
  final double knockbackDistance;
  final bool isDashing;
  final double dashDistance;

  bool get isEnhancedAttack => isSpecialThirdHit || comboMove != null;
}

/// Deterministic, frame-rate-independent combat & combo state machine.
class HeroCombatController {
  HeroCombatController({
    required this._config,
    this.onEnterHitPhase,
    this.onUpdateHitPhase,
    this.onEnterForwardSwing,
    this.onSwingStarted,
    this.onFeedback,
    this.onHitLog,
  });

  GameConfig _config;
  void Function(ActiveSwingSpec swing, double forwardDuration)? onEnterForwardSwing;
  void Function(HitLogEntry entry)? onHitLog;
  int _hitLogCounter = 0;
  double _sessionTime = 0.0;
  GameConfig get config => _config;

  /// Called immediately upon entering the `hit` phase (and each update during `hit`)
  /// so damage registration is 100% up-to-date before combo input checks.
  /// Returns `true` if one or more targets took damage on this check.
  bool Function(ActiveSwingSpec swing)? onEnterHitPhase;
  bool Function(ActiveSwingSpec swing)? onUpdateHitPhase;
  void Function(ActiveSwingSpec swing)? onSwingStarted;
  void Function(CombatFeedback feedback, int comboCount)? onFeedback;

  /// Optional live heading resolver used when executing buffered early-combo inputs
  /// so multi-hit dialed combos track the player's current steering direction.
  ({bool isDashing, double aimAngleRadians, Direction8 direction}) Function()?
  resolveLiveHeading;

  Direction8 _facing = Direction8.southEast;
  double _facingAngleRadians = Direction8.southEast.angleRadians;

  Direction8 get facing => _facing;
  set facing(Direction8 dir) {
    _facing = dir;
    _facingAngleRadians = dir.angleRadians;
  }

  double get facingAngleRadians => _facingAngleRadians;
  void setFacingAngle(double radians) {
    _facingAngleRadians = normalizeAngleRadians(radians);
    _facing = Direction8.fromAngle(_facingAngleRadians);
  }

  WeaponType activeWeapon = WeaponType.sword;
  WeaponType? pendingWeapon;

  AttackPhase phase = AttackPhase.idle;
  AttackKind currentAttackKind = AttackKind.light;

  /// 0 = 1st attack (base speed), 1 = 2nd attack in combo, 2 = 3rd attack in combo, etc.
  int comboCount = 0;
  double _externalAttackSpeedMultiplier = 1.0;
  double get externalAttackSpeedMultiplier => _externalAttackSpeedMultiplier;
  double speedMultiplier = 1.0;

  void setExternalAttackSpeedMultiplier(double mult) {
    final clamped = mult.clamp(0.2, 10.0);
    if ((clamped - _externalAttackSpeedMultiplier).abs() < 1e-6) return;
    _externalAttackSpeedMultiplier = clamped;
    speedMultiplier = _computeSpeedMultiplier(comboCount);
  }

  double phaseElapsed = 0.0;
  double phaseDuration = 0.0;

  // Scaled durations for the currently executing swing (for HUD timeline display)
  double currentBackDuration = 0.12;
  double currentForwardDuration = 0.10;
  double currentHitDuration = 0.17;
  double currentReturnDuration = 0.14;

  bool currentAttackDealtDamage = false;

  /// True when the player pressed attack too early (before the Hit window) on the
  /// current swing, dropping the combo and preventing this swing from chaining.
  bool comboWindowLockedOut = false;

  static const int maxBufferedAttacks = 12;

  ActiveSwingSpec? activeSwing;
  QueuedAttack? _queuedNextAttack;
  final List<QueuedAttack> _bufferedAttacks = [];

  // Weapon-specific combo sequence buffer & multi-hit repeat burst state
  final List<AttackKind> _comboSequenceBuffer = [];
  bool _earlyComboUsedInChain = false;
  bool _dropComboAfterBuffer = false;
  WeaponComboMove? lastTriggeredComboMove;
  double lastTriggeredComboTimer = 0.0;

  int _remainingAutoRepeats = 0;
  WeaponComboMove? _activeAutoRepeatMove;
  AttackKind? _activeAutoRepeatKind;
  bool _activeAutoRepeatIsDashing = false;
  int _activeAutoRepeatTotal = 1;
  bool _autoRepeatChainDealtDamage = false;

  int _swingCounter = 0;

  CombatFeedback lastFeedback = CombatFeedback.none;
  double feedbackTimer = 0.0;

  bool get isAttacking => phase != AttackPhase.idle;
  bool get isInAutoRepeatBurst => _remainingAutoRepeats > 0;

  List<AttackKind> get comboSequenceBuffer =>
      List<AttackKind>.unmodifiable(_comboSequenceBuffer);

  List<AttackKind> get bufferedAttackKinds =>
      List<AttackKind>.unmodifiable(_bufferedAttacks.map((a) => a.kind));

  int get bufferedAttackCount => _bufferedAttacks.length;

  int get displayComboSequenceLength {
    final sameWeapon = pendingWeapon == null || pendingWeapon == activeWeapon;
    if (!sameWeapon) return _comboSequenceBuffer.length;
    return _comboSequenceBuffer.length +
        ((_queuedNextAttack != null && _queuedNextAttack!.isCombo) ? 1 : 0) +
        _bufferedAttacks.length;
  }

  /// Live combo sequence including any already-queued and early-buffered combo
  /// inputs for instant HUD feedback in the practice room.
  List<AttackKind> get displayComboSequence {
    final sameWeapon = pendingWeapon == null || pendingWeapon == activeWeapon;
    if (!sameWeapon) {
      return List<AttackKind>.unmodifiable(_comboSequenceBuffer);
    }
    final out = <AttackKind>[..._comboSequenceBuffer];
    if (_queuedNextAttack != null && _queuedNextAttack!.isCombo) {
      out.add(_queuedNextAttack!.kind);
    }
    if (_bufferedAttacks.isNotEmpty) {
      for (final b in _bufferedAttacks) {
        out.add(b.kind);
      }
    }
    return List<AttackKind>.unmodifiable(out);
  }

  /// Returns `buffer.length` if [buffer] is an exact prefix of [pattern], else 0.
  static int matchedPrefixLength(
    List<AttackKind> buffer,
    List<AttackKind> pattern,
  ) {
    if (buffer.isEmpty || pattern.isEmpty || buffer.length > pattern.length) {
      return 0;
    }
    for (var i = 0; i < buffer.length; i++) {
      if (buffer[i] != pattern[i]) return 0;
    }
    return buffer.length;
  }

  /// True only when the hero is in the Hit phase, has dealt damage, is not
  /// mid-way through an automatic multi-hit flurry, AND did not drop the combo
  /// by pressing attack early before the Hit window.
  bool get isComboEligibleInHitWindow =>
      phase == AttackPhase.hit &&
      currentAttackDealtDamage &&
      !comboWindowLockedOut &&
      _remainingAutoRepeats == 0;

  /// Normal WASD walking is locked while any attack animation phase is active.
  bool get canWalkNormally => phase == AttackPhase.idle;

  /// Progress [0..1] within the current phase.
  double get phaseProgress =>
      phaseDuration <= 0 ? 0.0 : (phaseElapsed / phaseDuration).clamp(0.0, 1.0);

  /// Overall progress [0..1] across all 4 phases of the current attack.
  double get totalSwingProgress {
    if (phase == AttackPhase.idle) return 0.0;
    final total =
        currentBackDuration +
        currentForwardDuration +
        currentHitDuration +
        currentReturnDuration;
    if (total <= 0) return 0.0;
    double elapsed = 0.0;
    switch (phase) {
      case AttackPhase.idle:
        return 0.0;
      case AttackPhase.backSwing:
        elapsed = phaseElapsed;
      case AttackPhase.forwardSwing:
        elapsed = currentBackDuration + phaseElapsed;
      case AttackPhase.hit:
        elapsed = currentBackDuration + currentForwardDuration + phaseElapsed;
      case AttackPhase.returnPhase:
        elapsed =
            currentBackDuration +
            currentForwardDuration +
            currentHitDuration +
            phaseElapsed;
    }
    return (elapsed / total).clamp(0.0, 1.0);
  }

  /// Current dash velocity vector (non-zero only during Back Swing + Forward Swing of a dash attack).
  Vector2 get currentDashVelocity {
    final swing = activeSwing;
    if (!_config.hero.allowDashAttacks ||
        swing == null ||
        !swing.isDashing ||
        swing.dashDistance <= 0) {
      return Vector2.zero();
    }
    if (phase != AttackPhase.backSwing && phase != AttackPhase.forwardSwing) {
      return Vector2.zero();
    }
    final dashTime = currentBackDuration + currentForwardDuration;
    if (dashTime <= 0.0001) return Vector2.zero();
    final speed = swing.dashDistance / dashTime;
    return Vector2(
          math.cos(swing.facingAngleRadians),
          math.sin(swing.facingAngleRadians),
        ) *
        speed;
  }

  void updateConfig(GameConfig newConfig) {
    _config = newConfig;
    if (!newConfig.combo.allowEarlyComboBuffer) {
      _bufferedAttacks.clear();
    }
    if (comboCount > 0) {
      speedMultiplier = _computeSpeedMultiplier(comboCount);
    } else {
      speedMultiplier = _computeSpeedMultiplier(0);
    }
  }

  void resetAll() {
    phase = AttackPhase.idle;
    pendingWeapon = null;
    _queuedNextAttack = null;
    _bufferedAttacks.clear();
    activeSwing = null;
    comboCount = 0;
    speedMultiplier = _computeSpeedMultiplier(0);
    phaseElapsed = 0.0;
    phaseDuration = 0.0;
    currentAttackDealtDamage = false;
    comboWindowLockedOut = false;
    _comboSequenceBuffer.clear();
    _earlyComboUsedInChain = false;
    _dropComboAfterBuffer = false;
    lastTriggeredComboMove = null;
    lastTriggeredComboTimer = 0.0;
    _clearAutoRepeat();
    lastFeedback = CombatFeedback.none;
    feedbackTimer = 0.0;
  }

  void _clearAutoRepeat() {
    _remainingAutoRepeats = 0;
    _activeAutoRepeatMove = null;
    _activeAutoRepeatKind = null;
    _activeAutoRepeatIsDashing = false;
    _activeAutoRepeatTotal = 1;
    _autoRepeatChainDealtDamage = false;
  }

  /// Registers external confirmation that the current swing dealt damage.
  void notifyDamageDealt() {
    currentAttackDealtDamage = true;
    if (_activeAutoRepeatMove != null) {
      _autoRepeatChainDealtDamage = true;
    }
  }

  /// Weapon switch key (1, 2, 3).
  /// Instant when idle; during an attack, completes current swing + return
  /// and switches instantly right after Return finishes.
  void requestWeaponSwitch(WeaponType targetWeapon) {
    if (phase == AttackPhase.idle) {
      if (activeWeapon != targetWeapon) {
        activeWeapon = targetWeapon;
        pendingWeapon = null;
        _comboSequenceBuffer.clear();
        lastTriggeredComboMove = null;
        lastTriggeredComboTimer = 0.0;
        _emitFeedback(CombatFeedback.weaponSwitched);
      }
      return;
    }
    if (targetWeapon == activeWeapon) {
      pendingWeapon = null;
    } else {
      pendingWeapon = targetWeapon;
    }
  }

  bool _isPrefixOfAnyWeaponCombo(WeaponType weapon, List<AttackKind> seq) {
    if (seq.isEmpty) return false;
    final combos = _config.weaponFor(weapon).combos;
    for (final move in combos) {
      final pat = move.sequence;
      if (pat.length < seq.length) continue;
      var matches = true;
      for (var i = 0; i < seq.length; i++) {
        if (pat[i] != seq[i]) {
          matches = false;
          break;
        }
      }
      if (matches) return true;
    }
    return false;
  }

  /// Collects the planned predefined combo sequence across the current swing plus
  /// any queued/buffered combo hits.
  List<AttackKind> _plannedPredefinedSequence() {
    final planned = <AttackKind>[..._comboSequenceBuffer];
    if (_queuedNextAttack != null && _queuedNextAttack!.isCombo) {
      planned.add(_queuedNextAttack!.kind);
    }
    for (final b in _bufferedAttacks) {
      planned.add(b.kind);
    }
    return planned;
  }

  /// Returns true ONLY when [kind] extends the FIRST in-progress predefined weapon
  /// combo in this chain. Once a predefined combo has been completed (either already
  /// buffered to completion or already triggered in this chain), further attacks can
  /// only continue by pressing inside the Hit animation window.
  bool _canBufferPredefinedKey(AttackKind kind) {
    if (!_config.combo.allowEarlyComboBuffer) return false;
    if (_earlyComboUsedInChain) return false;
    if (activeSwing?.comboMove != null) return false;
    if (pendingWeapon != null && pendingWeapon != activeWeapon) return false;
    if (comboWindowLockedOut) return false;

    final planned = _plannedPredefinedSequence();
    // If the currently dialed sequence already completes a predefined combo,
    // disallow early-buffering a second combo after it!
    if (_matchWeaponCombo(activeWeapon, planned) != null) {
      return false;
    }

    final candidate = <AttackKind>[...planned, kind];
    return _isPrefixOfAnyWeaponCombo(activeWeapon, candidate);
  }

  void _enqueueBufferedAttack(
    AttackKind kind, {
    required Direction8? heldWasd,
    required double? aimAngleRadians,
    required bool? dashAttack,
  }) {
    if (_bufferedAttacks.length >= maxBufferedAttacks) return;
    _bufferedAttacks.add(
      QueuedAttack(
        kind: kind,
        dashDirection: heldWasd,
        isCombo: true,
        aimAngleRadians: aimAngleRadians,
        dashAttack: dashAttack,
        fromEarlyBuffer: true,
      ),
    );
  }

  void _handleInvalidEarlyPress(
    AttackKind kind, {
    required Direction8? heldWasd,
    required double? aimAngleRadians,
    required bool? dashAttack,
    required bool hadComboSequence,
  }) {
    final planned = _plannedPredefinedSequence();
    final hasPredefinedComboInProgress =
        _config.combo.allowEarlyComboBuffer &&
        (_bufferedAttacks.isNotEmpty ||
            activeSwing?.comboMove != null ||
            (planned.length > 1 &&
                _isPrefixOfAnyWeaponCombo(activeWeapon, planned)));

    if (hasPredefinedComboInProgress) {
      // Execute the valid combo attacks already entered (e.g. JJK on JJL
      // executes JJ as a combo), ignore the invalid early key, and stop
      // once those valid combo hits finish.
      _earlyComboUsedInChain = true;
      if (_bufferedAttacks.isEmpty && !(_queuedNextAttack?.isCombo ?? false)) {
        if (_remainingAutoRepeats > 0) {
          _dropComboAfterBuffer = true;
        } else {
          comboWindowLockedOut = true;
          _dropComboAfterBuffer = false;
        }
      } else {
        _dropComboAfterBuffer = true;
      }
      _emitHitLog(
        category: HitLogCategory.tooEarly,
        message:
            'Combo dropped! Ignoring ${kind.keyChar} — finishing valid combo hits then stopping',
        overrideKind: kind,
      );
      _emitFeedback(CombatFeedback.tooEarlyComboDropped);
      return;
    }

    if (_config.combo.cancelHitOnEarlyPress) {
      // Drop the current/buffered combo and restart from scratch with `kind` at 1.0x speed.
      // If a predefined weapon combo starts with `kind`, `_comboSequenceBuffer` begins at `[kind]`;
      // otherwise `kind` simply lands as a normal attack and can only combo via the Hit window.
      comboCount = 0;
      speedMultiplier = _computeSpeedMultiplier(0);
      _queuedNextAttack = null;
      _bufferedAttacks.clear();
      _comboSequenceBuffer.clear();
      _clearAutoRepeat();
      _emitHitLog(
        category: HitLogCategory.tooEarly,
        message: hadComboSequence
            ? 'Not in combo! Combo dropped — restarting from ${kind.keyChar}'
            : 'Too early! Attack cancelled & restarted from frame 0',
        overrideKind: kind,
      );
      _emitFeedback(CombatFeedback.tooEarlyComboDropped);
      _startSwing(
        kind: kind,
        dashDir: heldWasd,
        aimAngleRadians: aimAngleRadians,
        dashAttack: dashAttack,
        isComboContinuation: false,
      );
    } else {
      // Ignore invalid/early input, proceed with current hit, but drop combo & buffer.
      _dropComboImmediately();
      _bufferedAttacks.clear();
      if (_queuedNextAttack != null) {
        _queuedNextAttack = QueuedAttack(
          kind: _queuedNextAttack!.kind,
          dashDirection: _queuedNextAttack!.dashDirection,
          isCombo: false,
          aimAngleRadians: _queuedNextAttack!.aimAngleRadians,
          dashAttack: _queuedNextAttack!.dashAttack,
        );
      }
      comboWindowLockedOut = true;
      _emitHitLog(
        category: HitLogCategory.tooEarly,
        message:
            'Too early! Input ignored — proceeding with hit, combo dropped',
        overrideKind: kind,
      );
      _emitFeedback(CombatFeedback.tooEarlyComboDropped);
    }
  }

  /// Launches `_queuedNextAttack`, applying any pending weapon switch and live
  /// steering direction for early-buffered inputs.
  void _launchQueuedAttack() {
    var weaponChanged = false;
    if (pendingWeapon != null) {
      weaponChanged = pendingWeapon != activeWeapon;
      activeWeapon = pendingWeapon!;
      pendingWeapon = null;
      if (weaponChanged) {
        _comboSequenceBuffer.clear();
        _bufferedAttacks.clear();
        _dropComboAfterBuffer = false;
      }
    }

    final queued = _queuedNextAttack;
    _queuedNextAttack = null;
    if (queued == null) {
      comboCount = 0;
      speedMultiplier = _computeSpeedMultiplier(0);
      _comboSequenceBuffer.clear();
      _earlyComboUsedInChain = false;
      _dropComboAfterBuffer = false;
      _bufferedAttacks.clear();
      _clearAutoRepeat();
      activeSwing = null;
      comboWindowLockedOut = false;
      phase = AttackPhase.idle;
      phaseElapsed = 0.0;
      phaseDuration = 0.0;
      return;
    }

    if (!queued.isCombo) {
      comboCount = 0;
      speedMultiplier = _computeSpeedMultiplier(0);
    }
    Direction8? startDashDir = queued.dashDirection;
    double? startAimAngle = queued.aimAngleRadians;
    bool? startDashAttack = queued.dashAttack;
    if (queued.fromEarlyBuffer && resolveLiveHeading != null) {
      final live = resolveLiveHeading!();
      startDashDir = live.isDashing ? live.direction : null;
      if (!queued.isCombo) {
        startAimAngle = live.aimAngleRadians;
      }
      startDashAttack = live.isDashing;
    }
    _startSwing(
      kind: queued.kind,
      dashDir: startDashDir,
      aimAngleRadians: queued.isCombo ? null : startAimAngle,
      dashAttack: startDashAttack,
      isComboContinuation: queued.isCombo && !weaponChanged,
    );
  }

  /// Commits [next] as a successful combo continuation from the active Hit phase,
  /// incrementing combo speed and either playing the Return phase (default) or
  /// skipping Return directly into the next swing when `skipReturnOnCombo` is enabled.
  void _commitComboNextAttack(QueuedAttack next) {
    comboCount += 1;
    speedMultiplier = _computeSpeedMultiplier(comboCount);
    _queuedNextAttack = QueuedAttack(
      kind: next.kind,
      dashDirection: next.dashDirection,
      isCombo: true,
      aimAngleRadians: next.aimAngleRadians,
      dashAttack: next.dashAttack,
      fromEarlyBuffer: next.fromEarlyBuffer,
    );

    final currentWeaponCfg = _config.weaponFor(activeWeapon);
    final currentAtkCfg = currentWeaponCfg.attackFor(currentAttackKind);
    currentReturnDuration = currentAtkCfg.returnPhase / speedMultiplier;

    // Preview whether the queued attack completes a named weapon combo!
    final nextWeapon = pendingWeapon ?? activeWeapon;
    final previewSeq =
        (pendingWeapon != null && pendingWeapon != activeWeapon)
        ? <AttackKind>[next.kind]
        : <AttackKind>[..._comboSequenceBuffer, next.kind];
    final upcomingCombo = _matchWeaponCombo(nextWeapon, previewSeq);

    final isSpecial =
        upcomingCombo == null &&
        comboCount > 0 &&
        ((comboCount + 1) % _config.combo.specialEveryNthHit == 0);

    final String logMsg;
    if (upcomingCombo != null) {
      logMsg =
          '${upcomingCombo.name} (${upcomingCombo.sequenceCode})! '
          '(${speedMultiplier.toStringAsFixed(2)}x) — ${upcomingCombo.description}';
    } else if (isSpecial) {
      logMsg =
          'Combo x${comboCount + 1}! (${speedMultiplier.toStringAsFixed(2)}x) SPECIAL 3RD HIT!';
    } else {
      logMsg =
          'Combo x${comboCount + 1}! (${speedMultiplier.toStringAsFixed(2)}x speed)';
    }

    _emitHitLog(
      category: HitLogCategory.combo,
      message: logMsg,
      overrideKind: next.kind,
    );
    _emitFeedback(
      upcomingCombo != null
          ? CombatFeedback.comboMoveTriggered
          : CombatFeedback.comboTriggered,
    );

    if (_config.combo.skipReturnOnCombo) {
      _launchQueuedAttack();
    } else {
      phase = AttackPhase.returnPhase;
      phaseElapsed = 0.0;
      phaseDuration = currentReturnDuration;
    }
  }

  /// Attack key press (`J` for light, `K` for medium, `L` for strong),
  /// with optional currently held WASD direction.
  void requestAttack(
    AttackKind kind, {
    Direction8? heldWasd,
    double? aimAngleRadians,
    bool? dashAttack,
  }) {
    // While executing rapid automatic flurry repeats (spins 1..N-1 of a multi-hit combo),
    // allow buffering valid chained predefined weapon combos (e.g. dialing next combo after LKJJJ).
    if (_remainingAutoRepeats > 0) {
      if (_canBufferPredefinedKey(kind)) {
        _enqueueBufferedAttack(
          kind,
          heldWasd: heldWasd,
          aimAngleRadians: aimAngleRadians,
          dashAttack: dashAttack,
        );
      }
      return;
    }

    if (phase == AttackPhase.idle) {
      comboCount = 0;
      speedMultiplier = _computeSpeedMultiplier(0);
      _bufferedAttacks.clear();
      _startSwing(
        kind: kind,
        dashDir: heldWasd,
        aimAngleRadians: aimAngleRadians,
        dashAttack: dashAttack,
        isComboContinuation: false,
      );
      return;
    }

    if (phase == AttackPhase.backSwing || phase == AttackPhase.forwardSwing) {
      if (_canBufferPredefinedKey(kind)) {
        _enqueueBufferedAttack(
          kind,
          heldWasd: heldWasd,
          aimAngleRadians: aimAngleRadians,
          dashAttack: dashAttack,
        );
        return;
      }

      _handleInvalidEarlyPress(
        kind,
        heldWasd: heldWasd,
        aimAngleRadians: aimAngleRadians,
        dashAttack: dashAttack,
        hadComboSequence:
            _bufferedAttacks.isNotEmpty || _comboSequenceBuffer.length > 1,
      );
      return;
    }

    if (phase == AttackPhase.hit) {
      // If an attack is already queued or buffered for this Hit window, only accept
      // additional keys if they continue a valid predefined weapon combo.
      if (_queuedNextAttack != null || _bufferedAttacks.isNotEmpty) {
        if (_canBufferPredefinedKey(kind)) {
          _enqueueBufferedAttack(
            kind,
            heldWasd: heldWasd,
            aimAngleRadians: aimAngleRadians,
            dashAttack: dashAttack,
          );
        } else if (_config.combo.allowEarlyComboBuffer &&
            _bufferedAttacks.isNotEmpty) {
          _handleInvalidEarlyPress(
            kind,
            heldWasd: heldWasd,
            aimAngleRadians: aimAngleRadians,
            dashAttack: dashAttack,
            hadComboSequence: true,
          );
        }
        return;
      }

      if (comboWindowLockedOut) {
        // Combo already dropped because the player pressed early before Hit.
        // Queue a fresh non-combo Attack #1 at normal speed after Return finishes.
        comboCount = 0;
        speedMultiplier = _computeSpeedMultiplier(0);
        _comboSequenceBuffer.clear();
        _bufferedAttacks.clear();
        _queuedNextAttack = QueuedAttack(
          kind: kind,
          dashDirection: heldWasd,
          isCombo: false,
          aimAngleRadians: aimAngleRadians,
          dashAttack: dashAttack,
        );
        _emitFeedback(CombatFeedback.tooEarlyComboDropped);
        return;
      }

      // Ensure up-to-the-instant hit detection ran before evaluating combo eligibility.
      if (!currentAttackDealtDamage && activeSwing != null) {
        final hitNow = onUpdateHitPhase?.call(activeSwing!) ?? false;
        if (hitNow) currentAttackDealtDamage = true;
      }

      if (currentAttackDealtDamage) {
        // Hit-window combo succeeds! Works for BOTH predefined weapon combos and
        // any timed series of attacks pressed during the Hit window.
        _commitComboNextAttack(
          QueuedAttack(
            kind: kind,
            dashDirection: heldWasd,
            isCombo: true,
            aimAngleRadians: aimAngleRadians,
            dashAttack: dashAttack,
          ),
        );
      } else {
        // Missed all enemies (no damage dealt): drop combo completely and reset speed to 1.0x.
        _dropComboImmediately();
        _bufferedAttacks.clear();
        _queuedNextAttack = QueuedAttack(
          kind: kind,
          dashDirection: heldWasd,
          isCombo: false,
          aimAngleRadians: aimAngleRadians,
          dashAttack: dashAttack,
        );
        _emitHitLog(
          category: HitLogCategory.miss,
          message: 'Miss! No enemy hit — combo reset to 1.0x',
          overrideKind: kind,
        );
        _emitFeedback(CombatFeedback.missedTargetReset);
      }
      return;
    }

    if (phase == AttackPhase.returnPhase) {
      if (_queuedNextAttack != null) {
        if (_canBufferPredefinedKey(kind)) {
          _enqueueBufferedAttack(
            kind,
            heldWasd: heldWasd,
            aimAngleRadians: aimAngleRadians,
            dashAttack: dashAttack,
          );
          return;
        }
        _handleInvalidEarlyPress(
          kind,
          heldWasd: heldWasd,
          aimAngleRadians: aimAngleRadians,
          dashAttack: dashAttack,
          hadComboSequence:
              _bufferedAttacks.isNotEmpty || _comboSequenceBuffer.length > 1,
        );
        return;
      }

      // Hit window was already missed (comboCount is already 0).
      _emitHitLog(
        category: HitLogCategory.tooLate,
        message: 'Too late! Hit window elapsed — starting fresh attack',
        overrideKind: kind,
      );
      comboCount = 0;
      speedMultiplier = _computeSpeedMultiplier(0);
      _bufferedAttacks.clear();
      _comboSequenceBuffer.clear();
      _startSwing(
        kind: kind,
        dashDir: heldWasd,
        aimAngleRadians: aimAngleRadians,
        dashAttack: dashAttack,
        isComboContinuation: false,
      );
    }
  }

  /// Resets comboCount to 0 and restores all active phase durations back to 1.0x speed,
  /// preserving proportional progress within the currently running phase.
  void _dropComboImmediately() {
    final progress = phaseProgress;
    comboCount = 0;
    speedMultiplier = _computeSpeedMultiplier(0);
    _comboSequenceBuffer.clear();
    _earlyComboUsedInChain = false;
    _dropComboAfterBuffer = false;
    _clearAutoRepeat();

    final currentAtkCfg = _config
        .weaponFor(activeWeapon)
        .attackFor(currentAttackKind);
    currentBackDuration = currentAtkCfg.backSwing / speedMultiplier;
    currentForwardDuration = currentAtkCfg.forwardSwing / speedMultiplier;
    currentHitDuration = currentAtkCfg.hit / speedMultiplier;
    currentReturnDuration = currentAtkCfg.returnPhase / speedMultiplier;

    switch (phase) {
      case AttackPhase.idle:
        break;
      case AttackPhase.backSwing:
        phaseDuration = currentBackDuration;
        phaseElapsed = progress * phaseDuration;
      case AttackPhase.forwardSwing:
        phaseDuration = currentForwardDuration;
        phaseElapsed = progress * phaseDuration;
      case AttackPhase.hit:
        phaseDuration = currentHitDuration;
        phaseElapsed = progress * phaseDuration;
      case AttackPhase.returnPhase:
        phaseDuration = currentReturnDuration;
        phaseElapsed = progress * phaseDuration;
    }
  }

  void update(double dt, {Direction8? heldWasd}) {
    _sessionTime += dt;
    if (feedbackTimer > 0) {
      feedbackTimer = math.max(0.0, feedbackTimer - dt);
      if (feedbackTimer == 0) {
        lastFeedback = CombatFeedback.none;
      }
    }
    if (lastTriggeredComboTimer > 0) {
      lastTriggeredComboTimer = math.max(0.0, lastTriggeredComboTimer - dt);
      if (lastTriggeredComboTimer == 0) {
        lastTriggeredComboMove = null;
      }
    }

    if (phase == AttackPhase.idle) {
      if (heldWasd != null) {
        facing = heldWasd;
      }
      return;
    }

    var remainingDt = dt;
    // Loop through phase transitions accurately even on large frame steps.
    var guard = 0;
    while (remainingDt > 0 && phase != AttackPhase.idle && guard < 16) {
      guard++;
      final needed = phaseDuration - phaseElapsed;
      if (remainingDt < needed) {
        phaseElapsed += remainingDt;
        remainingDt = 0;
        if (phase == AttackPhase.hit && activeSwing != null) {
          final hitNow = onUpdateHitPhase?.call(activeSwing!) ?? false;
          if (hitNow) {
            currentAttackDealtDamage = true;
            if (_activeAutoRepeatMove != null) {
              _autoRepeatChainDealtDamage = true;
            }
          }
        }
      } else {
        phaseElapsed = phaseDuration;
        remainingDt -= math.max(0.0, needed);
        if (phase == AttackPhase.hit && activeSwing != null) {
          final hitNow = onUpdateHitPhase?.call(activeSwing!) ?? false;
          if (hitNow) {
            currentAttackDealtDamage = true;
            if (_activeAutoRepeatMove != null) {
              _autoRepeatChainDealtDamage = true;
            }
          }
        }
        _advancePhaseAfterCompletion();
      }
    }
  }

  void _advancePhaseAfterCompletion() {
    switch (phase) {
      case AttackPhase.idle:
        break;
      case AttackPhase.backSwing:
        phase = AttackPhase.forwardSwing;
        phaseElapsed = 0.0;
        phaseDuration = currentForwardDuration;
        if (activeSwing != null) {
          onEnterForwardSwing?.call(activeSwing!, currentForwardDuration);
        }
      case AttackPhase.forwardSwing:
        phase = AttackPhase.hit;
        phaseElapsed = 0.0;
        phaseDuration = currentHitDuration;
        if (activeSwing != null) {
          final hitNow = onEnterHitPhase?.call(activeSwing!) ?? false;
          if (hitNow) {
            currentAttackDealtDamage = true;
            if (_activeAutoRepeatMove != null) {
              _autoRepeatChainDealtDamage = true;
            }
          }
          // On the final repeat of a multi-hit combo move, carry damage
          // confirmation from earlier strikes so the player can keep comboing!
          if (_remainingAutoRepeats == 0 && _autoRepeatChainDealtDamage) {
            currentAttackDealtDamage = true;
          }
          // If the player buffered follow-up combo hits earlier, consume the next
          // buffered hit right as this swing connects in its Hit window!
        }
      case AttackPhase.hit:
        // If we are inside an automatic multi-hit combo flurry (e.g. LKJJJ 3x spin),
        // skip Return and immediately unleash the next rapid strike!
        if (_remainingAutoRepeats > 0 && _activeAutoRepeatMove != null) {
          if (currentAttackDealtDamage) {
            _autoRepeatChainDealtDamage = true;
          }
          _remainingAutoRepeats -= 1;
          final nextRepeatIndex = _activeAutoRepeatTotal - _remainingAutoRepeats;
          _startAutoRepeatSwing(repeatIndex: nextRepeatIndex);
          return;
        }

        // If early-buffered predefined combo attacks are waiting at the end of Hit:
        if (_config.combo.allowEarlyComboBuffer &&
            _queuedNextAttack == null &&
            _bufferedAttacks.isNotEmpty) {
          if (currentAttackDealtDamage && !comboWindowLockedOut) {
            _clearAutoRepeat();
            final next = _bufferedAttacks.removeAt(0);
            _commitComboNextAttack(next);
            return;
          }
          // Current swing missed all enemies: drop the entire combo & clear remaining
          // buffered hits so the next attack starts fresh with no speed boost!
          _clearAutoRepeat();
          _bufferedAttacks.clear();
          _dropComboImmediately();
          _emitHitLog(
            category: HitLogCategory.miss,
            message: 'Miss! No enemy hit — combo dropped',
          );
          _emitFeedback(CombatFeedback.missedTargetReset);
          phase = AttackPhase.returnPhase;
          phaseElapsed = 0.0;
          phaseDuration = currentReturnDuration;
          return;
        }

        // Hit phase finished naturally without a combo trigger!
        _clearAutoRepeat();
        final hadComboOrHit = comboCount > 0 || currentAttackDealtDamage;
        if (_queuedNextAttack == null) {
          // Player missed the Hit window -> combo breaks and animation time resets.
          if (hadComboOrHit && comboCount > 0) {
            _emitHitLog(
              category: HitLogCategory.tooLate,
              message: 'Too late! Combo window missed — combo ended',
            );
            _emitFeedback(CombatFeedback.windowMissed);
          } else if (!currentAttackDealtDamage) {
            _emitHitLog(
              category: HitLogCategory.miss,
              message: 'Miss! No enemy was struck',
            );
          }
          comboCount = 0;
          speedMultiplier = _computeSpeedMultiplier(0);
          _comboSequenceBuffer.clear();
          final currentAtkCfg = _config
              .weaponFor(activeWeapon)
              .attackFor(currentAttackKind);
          currentReturnDuration = currentAtkCfg.returnPhase;
        }
        phase = AttackPhase.returnPhase;
        phaseElapsed = 0.0;
        phaseDuration = currentReturnDuration;
      case AttackPhase.returnPhase:
        // Swing + Return complete! Apply any queued weapon switch & launch next swing.
        _launchQueuedAttack();
    }
  }

  WeaponComboMove? _matchWeaponCombo(
    WeaponType weapon,
    List<AttackKind> buffer,
  ) {
    if (buffer.isEmpty) return null;
    final combos = _config.weaponFor(weapon).combos;
    WeaponComboMove? best;
    for (final move in combos) {
      final seq = move.sequence;
      if (seq.isEmpty || buffer.length < seq.length) continue;
      var matches = true;
      final offset = buffer.length - seq.length;
      for (var i = 0; i < seq.length; i++) {
        if (buffer[offset + i] != seq[i]) {
          matches = false;
          break;
        }
      }
      if (matches) {
        if (best == null || seq.length > best.sequence.length) {
          best = move;
        }
      }
    }
    return best;
  }

  void _startSwing({
    required AttackKind kind,
    required Direction8? dashDir,
    double? aimAngleRadians,
    bool? dashAttack,
    required bool isComboContinuation,
  }) {
    _clearAutoRepeat();
    _swingCounter += 1;
    currentAttackKind = kind;
    currentAttackDealtDamage = false;
    comboWindowLockedOut = false;

    if (!isComboContinuation) {
      _earlyComboUsedInChain = false;
      _dropComboAfterBuffer = false;
      _comboSequenceBuffer
        ..clear()
        ..add(kind);
    } else {
      final candidate = <AttackKind>[..._comboSequenceBuffer, kind];
      if (_isPrefixOfAnyWeaponCombo(activeWeapon, candidate)) {
        _comboSequenceBuffer.add(kind);
      } else {
        // Timed Hit-window combo diverged from predefined sequence: start tracking
        // predefined prefixes fresh from `kind` while keeping combo speed boost!
        _comboSequenceBuffer
          ..clear()
          ..add(kind);
      }
    }

    final isDashing =
        _config.hero.allowDashAttacks && (dashAttack ?? (dashDir != null));
    // Keep the initial attack direction locked throughout an entire combo:
    // moving during a combo never redirects subsequent hits.
    if (!isComboContinuation && comboCount == 0) {
      if (aimAngleRadians != null) {
        setFacingAngle(aimAngleRadians);
      } else if (dashDir != null) {
        facing = dashDir;
      }
    }

    final weaponCfg = _config.weaponFor(activeWeapon);
    final atkCfg = weaponCfg.attackFor(kind);

    speedMultiplier = _computeSpeedMultiplier(comboCount);

    currentBackDuration = atkCfg.backSwing / speedMultiplier;
    currentForwardDuration = atkCfg.forwardSwing / speedMultiplier;
    currentHitDuration = atkCfg.hit / speedMultiplier;
    currentReturnDuration = atkCfg.returnPhase / speedMultiplier;

    final attackNumInCombo = comboCount + 1;

    // Check weapon-specific named combo sequence match first!
    final matchedCombo = isComboContinuation
        ? _matchWeaponCombo(activeWeapon, _comboSequenceBuffer)
        : null;

    final nth = _config.combo.specialEveryNthHit;
    final isSpecial =
        matchedCombo == null &&
        comboCount > 0 &&
        (attackNumInCombo % nth == 0);

    var effectiveRange = weaponCfg.range;
    var effectiveAngle = weaponCfg.angleDegrees;
    var effectiveDamage = atkCfg.damage;
    var is360Spin = false;
    var stunSeconds = 0.0;
    var knockbackDist = 0.0;
    var effectiveDashDist = isDashing ? atkCfg.dashDistance : 0.0;
    var repeatTotal = 1;

    if (matchedCombo != null) {
      // Consume sequence so the player can chain into another combo via Hit-window
      // timing, and lock out early-buffering for the rest of this chain!
      _comboSequenceBuffer.clear();
      _earlyComboUsedInChain = true;
      lastTriggeredComboMove = matchedCombo;
      lastTriggeredComboTimer = 1.4;

      effectiveDamage *= matchedCombo.damageMultiplier;
      is360Spin = matchedCombo.is360Spin;
      if (is360Spin) {
        effectiveAngle = 360.0;
        effectiveRange = math.max(
          weaponCfg.specialSpinRange,
          weaponCfg.range * matchedCombo.rangeMultiplier,
        );
      } else {
        effectiveRange = weaponCfg.range * matchedCombo.rangeMultiplier;
        if (matchedCombo.angleDegreesOverride != null) {
          effectiveAngle = matchedCombo.angleDegreesOverride!;
        }
      }
      stunSeconds = matchedCombo.stunDurationSeconds;
      knockbackDist = matchedCombo.knockbackDistance;
      effectiveDashDist *= matchedCombo.dashDistanceMultiplier;

      if (matchedCombo.repeatCount > 1) {
        repeatTotal = matchedCombo.repeatCount;
        _remainingAutoRepeats = matchedCombo.repeatCount - 1;
        _activeAutoRepeatMove = matchedCombo;
        _activeAutoRepeatKind = kind;
        _activeAutoRepeatIsDashing = isDashing;
        _activeAutoRepeatTotal = matchedCombo.repeatCount;
        _autoRepeatChainDealtDamage = false;

        // First rapid burst hit uses accelerated repeat timing
        final burstMult = speedMultiplier * matchedCombo.repeatSpeedMultiplier;
        currentBackDuration = atkCfg.backSwing / burstMult;
        currentForwardDuration = atkCfg.forwardSwing / burstMult;
        currentHitDuration = (atkCfg.hit / burstMult).clamp(0.035, 0.25);
      }

      _emitFeedback(CombatFeedback.comboMoveTriggered);
    } else if (isSpecial) {
      effectiveDamage *= weaponCfg.specialDamageMultiplier;
      switch (activeWeapon) {
        case WeaponType.sword:
          is360Spin = true;
          effectiveAngle = 360.0;
          effectiveRange = weaponCfg.specialSpinRange;
        case WeaponType.hammer:
          effectiveRange =
              weaponCfg.range * weaponCfg.specialStunRangeMultiplier;
          stunSeconds = weaponCfg.specialStunDurationSeconds;
        case WeaponType.spear:
          effectiveRange = weaponCfg.range * weaponCfg.specialRangeMultiplier;
          knockbackDist = weaponCfg.specialKnockbackDistance;
      }
      _emitFeedback(CombatFeedback.specialTriggered);
    }

    final spec = ActiveSwingSpec(
      swingId: _swingCounter,
      weapon: activeWeapon,
      kind: kind,
      direction: facing,
      facingAngleRadians: _facingAngleRadians,
      attackNumberInCombo: attackNumInCombo,
      isSpecialThirdHit: isSpecial,
      comboMove: matchedCombo,
      repeatIndex: 1,
      repeatTotal: repeatTotal,
      damage: effectiveDamage,
      range: effectiveRange,
      angleDegrees: effectiveAngle,
      is360Spin: is360Spin,
      stunDurationSeconds: stunSeconds,
      knockbackDistance: knockbackDist,
      isDashing: isDashing,
      dashDistance: effectiveDashDist,
    );

    if (_dropComboAfterBuffer &&
        _bufferedAttacks.isEmpty &&
        _remainingAutoRepeats == 0) {
      comboWindowLockedOut = true;
      _dropComboAfterBuffer = false;
    }

    activeSwing = spec;
    phase = AttackPhase.backSwing;
    phaseElapsed = 0.0;
    phaseDuration = currentBackDuration;

    onSwingStarted?.call(spec);
  }

  /// Launches repeat strike #2..#N of a multi-hit combo move (e.g. LKJJJ 3x Spin).
  void _startAutoRepeatSwing({required int repeatIndex}) {
    final move = _activeAutoRepeatMove;
    final kind = _activeAutoRepeatKind ?? currentAttackKind;
    if (move == null) return;

    _swingCounter += 1;
    currentAttackKind = kind;
    currentAttackDealtDamage = false;
    comboWindowLockedOut = false;

    final weaponCfg = _config.weaponFor(activeWeapon);
    final atkCfg = weaponCfg.attackFor(kind);

    final burstMult = speedMultiplier * move.repeatSpeedMultiplier;
    final isFinalRepeat = _remainingAutoRepeats == 0;
    if (isFinalRepeat && _dropComboAfterBuffer && _bufferedAttacks.isEmpty) {
      comboWindowLockedOut = true;
      _dropComboAfterBuffer = false;
    }

    currentBackDuration = atkCfg.backSwing / burstMult;
    currentForwardDuration = atkCfg.forwardSwing / burstMult;
    // On the final repeat, restore standard combo Hit & Return durations so the player
    // has a clean, readable Hit window to chain right into the next combo!
    currentHitDuration = isFinalRepeat
        ? (atkCfg.hit / speedMultiplier)
        : (atkCfg.hit / burstMult).clamp(0.035, 0.25);
    currentReturnDuration = atkCfg.returnPhase / speedMultiplier;

    final is360Spin = move.is360Spin;
    final effectiveRange = is360Spin
        ? math.max(
            weaponCfg.specialSpinRange,
            weaponCfg.range * move.rangeMultiplier,
          )
        : weaponCfg.range * move.rangeMultiplier;
    final effectiveAngle = is360Spin
        ? 360.0
        : (move.angleDegreesOverride ?? weaponCfg.angleDegrees);

    final isDashing =
        _config.hero.allowDashAttacks && _activeAutoRepeatIsDashing;

    final spec = ActiveSwingSpec(
      swingId: _swingCounter,
      weapon: activeWeapon,
      kind: kind,
      direction: facing,
      facingAngleRadians: _facingAngleRadians,
      attackNumberInCombo: comboCount + 1,
      isSpecialThirdHit: false,
      comboMove: move,
      repeatIndex: repeatIndex,
      repeatTotal: _activeAutoRepeatTotal,
      damage: atkCfg.damage * move.damageMultiplier,
      range: effectiveRange,
      angleDegrees: effectiveAngle,
      is360Spin: is360Spin,
      stunDurationSeconds: move.stunDurationSeconds,
      knockbackDistance: move.knockbackDistance,
      isDashing: isDashing,
      dashDistance: isDashing ? (atkCfg.dashDistance * 0.35) : 0.0,
    );

    activeSwing = spec;
    phase = AttackPhase.backSwing;
    phaseElapsed = 0.0;
    phaseDuration = currentBackDuration;

    onSwingStarted?.call(spec);
  }

  double _computeSpeedMultiplier(int combo) {
    final comboMult = combo <= 0
        ? 1.0
        : math.min(
            12.0,
            math.pow(1.0 + _config.combo.speedRate, combo).toDouble(),
          );
    return math.min(24.0, comboMult * _externalAttackSpeedMultiplier);
  }

  /// Maps the current attack phase + progress onto the 15-frame (0..14) Knight spritesheet!
  /// - Back swing: frames 0..4
  /// - Forward swing: frames 5..7
  /// - Hit: frames 8..9
  /// - Return: frames 10..14
  int get currentKnightAttackFrame {
    final p = phaseProgress;
    switch (phase) {
      case AttackPhase.idle:
        return 0;
      case AttackPhase.backSwing:
        return (p * 4.99).floor().clamp(0, 4);
      case AttackPhase.forwardSwing:
        return (5 + p * 2.99).floor().clamp(5, 7);
      case AttackPhase.hit:
        return (8 + p * 1.99).floor().clamp(8, 9);
      case AttackPhase.returnPhase:
        return (10 + p * 4.99).floor().clamp(10, 14);
    }
  }

  void _emitHitLog({
    required HitLogCategory category,
    required String message,
    AttackKind? overrideKind,
  }) {
    _hitLogCounter += 1;
    final entry = HitLogEntry(
      id: _hitLogCounter,
      category: category,
      message: message,
      weapon: activeWeapon,
      kind: overrideKind ?? currentAttackKind,
      comboCount: comboCount,
      timestampSeconds: _sessionTime,
    );
    onHitLog?.call(entry);
  }

  void _emitFeedback(CombatFeedback fb) {
    lastFeedback = fb;
    feedbackTimer = 1.1;
    onFeedback?.call(fb, comboCount);
  }
}
