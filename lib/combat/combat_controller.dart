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
  });

  final AttackKind kind;
  final Direction8? dashDirection;
  final bool isCombo;
}

/// Active swing geometry & parameters exposed for hit detection and VFX.
class ActiveSwingSpec {
  const ActiveSwingSpec({
    required this.swingId,
    required this.weapon,
    required this.kind,
    required this.direction,
    required this.attackNumberInCombo,
    required this.isSpecialThirdHit,
    required this.damage,
    required this.range,
    required this.angleDegrees,
    required this.is360Spin,
    required this.stunDurationSeconds,
    required this.knockbackDistance,
    required this.isDashing,
    required this.dashDistance,
  });

  final int swingId;
  final WeaponType weapon;
  final AttackKind kind;
  final Direction8 direction;
  final int attackNumberInCombo;
  final bool isSpecialThirdHit;
  final double damage;
  final double range;
  final double angleDegrees;
  final bool is360Spin;
  final double stunDurationSeconds;
  final double knockbackDistance;
  final bool isDashing;
  final double dashDistance;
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

  Direction8 facing = Direction8.southEast;
  WeaponType activeWeapon = WeaponType.sword;
  WeaponType? pendingWeapon;

  AttackPhase phase = AttackPhase.idle;
  AttackKind currentAttackKind = AttackKind.fast;

  /// 0 = 1st attack (base speed), 1 = 2nd attack in combo, 2 = 3rd attack in combo, etc.
  int comboCount = 0;
  double speedMultiplier = 1.0;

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

  ActiveSwingSpec? activeSwing;
  QueuedAttack? _queuedNextAttack;

  int _swingCounter = 0;

  CombatFeedback lastFeedback = CombatFeedback.none;
  double feedbackTimer = 0.0;

  bool get isAttacking => phase != AttackPhase.idle;

  /// True only when the hero is in the Hit phase, has dealt damage, AND did not
  /// drop the combo by pressing attack early before the Hit window.
  bool get isComboEligibleInHitWindow =>
      phase == AttackPhase.hit &&
      currentAttackDealtDamage &&
      !comboWindowLockedOut;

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
    if (swing == null || !swing.isDashing || swing.dashDistance <= 0) {
      return Vector2.zero();
    }
    if (phase != AttackPhase.backSwing && phase != AttackPhase.forwardSwing) {
      return Vector2.zero();
    }
    final dashTime = currentBackDuration + currentForwardDuration;
    if (dashTime <= 0.0001) return Vector2.zero();
    final speed = swing.dashDistance / dashTime;
    return swing.direction.unitVector * speed;
  }

  void updateConfig(GameConfig newConfig) {
    _config = newConfig;
    if (comboCount > 0) {
      speedMultiplier = _computeSpeedMultiplier(comboCount);
    } else {
      speedMultiplier = 1.0;
    }
  }

  void resetAll() {
    phase = AttackPhase.idle;
    pendingWeapon = null;
    _queuedNextAttack = null;
    activeSwing = null;
    comboCount = 0;
    speedMultiplier = 1.0;
    phaseElapsed = 0.0;
    phaseDuration = 0.0;
    currentAttackDealtDamage = false;
    comboWindowLockedOut = false;
    lastFeedback = CombatFeedback.none;
    feedbackTimer = 0.0;
  }

  /// Registers external confirmation that the current swing dealt damage.
  void notifyDamageDealt() {
    currentAttackDealtDamage = true;
  }

  /// Weapon switch key (1, 2, 3).
  /// Instant when idle; during an attack, completes current swing + return
  /// and switches instantly right after Return finishes.
  void requestWeaponSwitch(WeaponType targetWeapon) {
    if (phase == AttackPhase.idle) {
      if (activeWeapon != targetWeapon) {
        activeWeapon = targetWeapon;
        pendingWeapon = null;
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

  /// Attack key press (`J` for fast, `K` for strong), with optional currently held WASD direction.
  void requestAttack(AttackKind kind, {Direction8? heldWasd}) {
    if (phase == AttackPhase.idle) {
      comboCount = 0;
      speedMultiplier = 1.0;
      _startSwing(kind: kind, dashDir: heldWasd);
      return;
    }

    if (phase == AttackPhase.backSwing || phase == AttackPhase.forwardSwing) {
      if (_config.combo.cancelHitOnEarlyPress) {
        // Cancel hit if the player presses hit before the hit animation:
        // The current attack is cancelled, combo resets back to normal speed,
        // and attack immediately restarts from frame 0 (start frame).
        comboCount = 0;
        speedMultiplier = 1.0;
        _emitHitLog(
          category: HitLogCategory.tooEarly,
          message: 'Too early! Attack cancelled & restarted from frame 0',
        );
        _emitFeedback(CombatFeedback.tooEarlyComboDropped);
        _startSwing(kind: kind, dashDir: heldWasd);
      } else {
        // Ignore missed input, proceed with current attack/hit, but break combo.
        _dropComboImmediately();
        comboWindowLockedOut = true;
        _emitHitLog(
          category: HitLogCategory.tooEarly,
          message:
              'Too early! Input ignored — proceeding with hit, combo dropped',
        );
        _emitFeedback(CombatFeedback.tooEarlyComboDropped);
      }
      return;
    }

    if (phase == AttackPhase.hit) {
      // If we already queued an attack during this hit window, ignore extra mashes.
      if (_queuedNextAttack != null) return;

      if (comboWindowLockedOut) {
        // Combo already dropped because the player pressed early before Hit.
        // Queue a fresh non-combo Attack #1 at normal speed after Return finishes.
        comboCount = 0;
        speedMultiplier = 1.0;
        _queuedNextAttack = QueuedAttack(
          kind: kind,
          dashDirection: heldWasd,
          isCombo: false,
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
        // Combo succeeds! Immediately increase attack speed and play Return -> Back -> Forward -> Hit
        // with the increased speed.
        comboCount += 1;
        speedMultiplier = _computeSpeedMultiplier(comboCount);
        _queuedNextAttack = QueuedAttack(
          kind: kind,
          dashDirection: heldWasd,
          isCombo: true,
        );

        final currentWeaponCfg = _config.weaponFor(activeWeapon);
        final currentAtkCfg = currentWeaponCfg.attackFor(currentAttackKind);
        currentReturnDuration = currentAtkCfg.returnPhase / speedMultiplier;

        phase = AttackPhase.returnPhase;
        phaseElapsed = 0.0;
        phaseDuration = currentReturnDuration;

        final isSpecial =
            comboCount > 0 &&
            ((comboCount + 1) % _config.combo.specialEveryNthHit == 0);
        _emitHitLog(
          category: HitLogCategory.combo,
          message: isSpecial
              ? 'Combo x${comboCount + 1}! (${speedMultiplier.toStringAsFixed(2)}x) SPECIAL 3RD HIT!'
              : 'Combo x${comboCount + 1}! (${speedMultiplier.toStringAsFixed(2)}x speed)',
        );
        _emitFeedback(CombatFeedback.comboTriggered);
      } else {
        // Missed all enemies (no damage dealt): next attack does NOT become part of the combo
        // and animation time resets back to normal.
        _dropComboImmediately();
        _queuedNextAttack = QueuedAttack(
          kind: kind,
          dashDirection: heldWasd,
          isCombo: false,
        );
        _emitHitLog(
          category: HitLogCategory.miss,
          message: 'Miss! No enemy hit — combo reset to 1.0x',
        );
        _emitFeedback(CombatFeedback.missedTargetReset);
      }
      return;
    }

    if (phase == AttackPhase.returnPhase) {
      if (_queuedNextAttack != null) {
        // Player is transitioning into a queued combo attack and pressed again
        // before the next Hit window.
        if (_config.combo.cancelHitOnEarlyPress) {
          // Cancels attack immediately back to frame 0!
          comboCount = 0;
          speedMultiplier = 1.0;
          _queuedNextAttack = null;
          _emitHitLog(
            category: HitLogCategory.tooEarly,
            message: 'Too early! Attack cancelled & restarted from frame 0',
          );
          _emitFeedback(CombatFeedback.tooEarlyComboDropped);
          _startSwing(kind: kind, dashDir: heldWasd);
        } else {
          // Ignore missed input, let queued attack proceed into its swing, but break combo chain.
          _dropComboImmediately();
          _queuedNextAttack = QueuedAttack(
            kind: _queuedNextAttack!.kind,
            dashDirection: _queuedNextAttack!.dashDirection,
            isCombo: false,
          );
          comboWindowLockedOut = true;
          _emitHitLog(
            category: HitLogCategory.tooEarly,
            message:
                'Too early! Input ignored — proceeding with hit, combo dropped',
          );
          _emitFeedback(CombatFeedback.tooEarlyComboDropped);
        }
        return;
      }

      // Hit window was already missed (comboCount is already 0).
      _emitHitLog(
        category: HitLogCategory.tooLate,
        message: 'Too late! Hit window elapsed — starting fresh attack',
      );
      comboCount = 0;
      speedMultiplier = 1.0;
      _startSwing(kind: kind, dashDir: heldWasd);
    }
  }

  /// Resets comboCount to 0 and restores all active phase durations back to 1.0x speed,
  /// preserving proportional progress within the currently running phase.
  void _dropComboImmediately() {
    final progress = phaseProgress;
    comboCount = 0;
    speedMultiplier = 1.0;

    final currentAtkCfg = _config
        .weaponFor(activeWeapon)
        .attackFor(currentAttackKind);
    currentBackDuration = currentAtkCfg.backSwing;
    currentForwardDuration = currentAtkCfg.forwardSwing;
    currentHitDuration = currentAtkCfg.hit;
    currentReturnDuration = currentAtkCfg.returnPhase;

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

    if (phase == AttackPhase.idle) {
      if (heldWasd != null) {
        facing = heldWasd;
      }
      return;
    }

    var remainingDt = dt;
    // Loop through phase transitions accurately even on large frame steps.
    var guard = 0;
    while (remainingDt > 0 && phase != AttackPhase.idle && guard < 8) {
      guard++;
      final needed = phaseDuration - phaseElapsed;
      if (remainingDt < needed) {
        phaseElapsed += remainingDt;
        remainingDt = 0;
        if (phase == AttackPhase.hit && activeSwing != null) {
          final hitNow = onUpdateHitPhase?.call(activeSwing!) ?? false;
          if (hitNow) currentAttackDealtDamage = true;
        }
      } else {
        phaseElapsed = phaseDuration;
        remainingDt -= math.max(0.0, needed);
        if (phase == AttackPhase.hit && activeSwing != null) {
          final hitNow = onUpdateHitPhase?.call(activeSwing!) ?? false;
          if (hitNow) currentAttackDealtDamage = true;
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
          if (hitNow) currentAttackDealtDamage = true;
        }
      case AttackPhase.hit:
        // Hit phase finished naturally without a combo trigger!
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
          speedMultiplier = 1.0;
          final currentAtkCfg = _config
              .weaponFor(activeWeapon)
              .attackFor(currentAttackKind);
          currentReturnDuration = currentAtkCfg.returnPhase;
        }
        phase = AttackPhase.returnPhase;
        phaseElapsed = 0.0;
        phaseDuration = currentReturnDuration;
      case AttackPhase.returnPhase:
        // Swing + Return complete! Apply any queued weapon switch instantly now.
        if (pendingWeapon != null) {
          activeWeapon = pendingWeapon!;
          pendingWeapon = null;
        }

        final queued = _queuedNextAttack;
        _queuedNextAttack = null;
        if (queued != null) {
          if (!queued.isCombo) {
            comboCount = 0;
            speedMultiplier = 1.0;
          }
          _startSwing(kind: queued.kind, dashDir: queued.dashDirection);
        } else {
          comboCount = 0;
          speedMultiplier = 1.0;
          activeSwing = null;
          comboWindowLockedOut = false;
          phase = AttackPhase.idle;
          phaseElapsed = 0.0;
          phaseDuration = 0.0;
        }
    }
  }

  void _startSwing({required AttackKind kind, required Direction8? dashDir}) {
    _swingCounter += 1;
    currentAttackKind = kind;
    currentAttackDealtDamage = false;
    comboWindowLockedOut = false;

    final isDashing = dashDir != null;
    if (dashDir != null) {
      facing = dashDir;
    }

    final weaponCfg = _config.weaponFor(activeWeapon);
    final atkCfg = weaponCfg.attackFor(kind);

    speedMultiplier = comboCount > 0
        ? _computeSpeedMultiplier(comboCount)
        : 1.0;

    currentBackDuration = atkCfg.backSwing / speedMultiplier;
    currentForwardDuration = atkCfg.forwardSwing / speedMultiplier;
    currentHitDuration = atkCfg.hit / speedMultiplier;
    currentReturnDuration = atkCfg.returnPhase / speedMultiplier;

    final attackNumInCombo = comboCount + 1;
    final nth = _config.combo.specialEveryNthHit;
    final isSpecial = comboCount > 0 && (attackNumInCombo % nth == 0);

    var effectiveRange = weaponCfg.range;
    var effectiveAngle = weaponCfg.angleDegrees;
    var effectiveDamage = atkCfg.damage;
    var is360Spin = false;
    var stunSeconds = 0.0;
    var knockbackDist = 0.0;

    if (isSpecial) {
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
      attackNumberInCombo: attackNumInCombo,
      isSpecialThirdHit: isSpecial,
      damage: effectiveDamage,
      range: effectiveRange,
      angleDegrees: effectiveAngle,
      is360Spin: is360Spin,
      stunDurationSeconds: stunSeconds,
      knockbackDistance: knockbackDist,
      isDashing: isDashing,
      dashDistance: isDashing ? atkCfg.dashDistance : 0.0,
    );

    activeSwing = spec;
    phase = AttackPhase.backSwing;
    phaseElapsed = 0.0;
    phaseDuration = currentBackDuration;

    onSwingStarted?.call(spec);
  }

  double _computeSpeedMultiplier(int combo) {
    if (combo <= 0) return 1.0;
    final base = 1.0 + _config.combo.speedRate;
    // Cap at 12x speed just to prevent sub-millisecond floating point issues on 50+ hit combos
    return math.min(12.0, math.pow(base, combo).toDouble());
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
  }) {
    _hitLogCounter += 1;
    final entry = HitLogEntry(
      id: _hitLogCounter,
      category: category,
      message: message,
      weapon: activeWeapon,
      kind: currentAttackKind,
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
