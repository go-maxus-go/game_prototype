import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../audio/combat_audio.dart';
import '../../combat/combat_controller.dart';
import '../../combat/movement_controller.dart';
import '../../combat/quake_skate_controller.dart';
import '../../config/game_config.dart';
import '../sprite_bank.dart';
import 'ability_components.dart';
import 'damage_target.dart';
import 'room_arena.dart';
import 'vfx_components.dart';

class HeroComponent extends PositionComponent {
  HeroComponent({
    required Vector2 startPos,
    required this.sprites,
    required this.combat,
    required this.movement,
    required this.configGetter,
    required this.arenaGetter,
    required this.targetsGetter,
    required this.onHeroDied,
    this.audio,
  }) : super(position: startPos.clone()) {
    maxHp = configGetter().hero.maxHp;
    hp = maxHp;
    maxEnergy = configGetter().abilities.maxEnergy;
    energy = maxEnergy;
    maxRedEnergy = configGetter().abilities.sonicSet.maxRedEnergy;
    redEnergy = 0.0;
    quakeSkate = QuakeSkateController(config: configGetter());
    priority = position.y.round();

    combat.onEnterForwardSwing = _handleEnterForwardSwing;
    combat.onEnterHitPhase = _handleEnterHitPhase;
    combat.onUpdateHitPhase = _checkSwingHits;
    combat.onSwingStarted = _handleSwingStarted;
    combat.onFeedback = _handleFeedback;
  }

  final SpriteBank sprites;
  final HeroCombatController combat;
  final HeroMovementController movement;
  final GameConfig Function() configGetter;
  final RoomArena Function() arenaGetter;
  final Iterable<CombatTarget> Function() targetsGetter;
  final void Function() onHeroDied;
  final CombatAudioEngine? audio;

  late double maxHp;
  late double hp;
  late double maxEnergy;
  late double energy;

  // Active Ability Set (F1 = Fire, F2 = Sonic Redline)
  AbilitySetType activeAbilitySet = AbilitySetType.fire;
  late double maxRedEnergy;
  double redEnergy = 0.0;

  bool get hasRedEnergy => activeAbilitySet == AbilitySetType.sonic;

  // Fire Shield (F1 Ability U) state
  double fireShieldRemaining = 0.0;
  double fireShieldMax = 0.0;
  double fireShieldDurationRemaining = 0.0;
  double fireShieldDurationMax = 0.0;

  bool get isFireShieldActive =>
      fireShieldRemaining > 0.0 && fireShieldDurationRemaining > 0.0;
  bool get isFullEnergy => energy >= maxEnergy - 0.01;

  // F2 Sonic Redline abilities state
  late final QuakeSkateController quakeSkate;
  bool quakeSkateMode = false;

  double _sonicDashRemainingDist = 0.0;
  double _sonicAngleRadians = 0.0;
  bool _isSonicRunning = false;
  final Map<CombatTarget, double> _sonicBumpCooldowns =
      <CombatTarget, double>{};

  double kineticArmorDurationRemaining = 0.0;
  double kineticArmorDurationMax = 0.0;

  double overchargeDurationRemaining = 0.0;
  double overchargeDurationMax = 0.0;

  bool get isSonicDashing => _sonicDashRemainingDist > 0.0;
  bool get isSonicRunning => _isSonicRunning;
  bool get isSonicMoving => isSonicDashing || isSonicRunning;
  double get sonicAngleRadians => _sonicAngleRadians;

  bool get isKineticArmorActive => kineticArmorDurationRemaining > 0.0;
  bool get isOverchargeActive => overchargeDurationRemaining > 0.0;

  double get overchargeMoveSpeedMultiplier => isOverchargeActive
      ? configGetter().abilities.sonicSet.overcharge.moveSpeedMultiplier
      : 1.0;

  double get overchargeAttackSpeedMultiplier => isOverchargeActive
      ? configGetter().abilities.sonicSet.overcharge.attackSpeedMultiplier
      : 1.0;

  /// Percentage damage reduction (0.0..0.80) from Kinetic Armor:
  /// `(redline energy / maxRedEnergy) * 80%`.
  double get kineticArmorDamageReductionFraction {
    if (!isKineticArmorActive || maxRedEnergy <= 0.0) return 0.0;
    final armorCfg = configGetter().abilities.sonicSet.kineticArmor;
    final ratio = (redEnergy / maxRedEnergy).clamp(0.0, 1.0);
    return (ratio * (armorCfg.maxDamageReductionPercent / 100.0))
        .clamp(0.0, 0.95);
  }

  double _invulnTimer = 0.0;
  double _hurtFlashTimer = 0.0;
  double _healFlashTimer = 0.0;
  double _animTime = 0.0;
  double _dashGhostCooldown = 0.0;
  int _lastHitSfxSwingId = -1;
  String _cachedComboBadge = '';
  bool _cachedComboSpecial = false;
  TextPainter? _comboBadgePainter;
  int _warmupSheetIndex = 0;

  // Cached Paints & Paths — zero per-frame allocations during combat & rendering
  static const ui.Rect _heroDstRect = ui.Rect.fromLTWH(-74.0, -88.8, 148.0, 148.0);
  static const ui.Rect _auraOvalRect = ui.Rect.fromLTWH(-22.0, -15.0, 44.0, 30.0);
  static const ui.Rect _warmupSrcRect = ui.Rect.fromLTWH(0, 0, 1, 1);
  static const ui.Rect _warmupDstRect = ui.Rect.fromLTWH(0, 0, 1, 1);

  static final ui.Paint _warmupPaint = ui.Paint()
    ..color = const Color(0x03FFFFFF)
    ..filterQuality = ui.FilterQuality.none;
  static final ui.Paint _baseSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;
  static final ui.Paint _hurtSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      Color(0xAAEF4444),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _healSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      Color(0x664ADE80),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _comboWindowSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      Color(0x44FDE047),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _ringPaint = ui.Paint()..style = ui.PaintingStyle.stroke;
  static final ui.Paint _badgeBgPaint = ui.Paint()
    ..color = const Color(0xCC0B0F19);
  static final ui.Paint _badgeBorderPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.0;
  static final ui.Paint _targetArcPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = ui.StrokeCap.round
    ..color = const Color(0xB8FDE047);
  static final ui.Paint _targetDotFillPaint = ui.Paint()
    ..color = const Color(0xE6FDE047);
  static final ui.Paint _targetDotStrokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.1
    ..color = const Color(0xCC090B10);
  static final ui.Paint _backChevronPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.2
    ..strokeCap = ui.StrokeCap.round
    ..strokeJoin = ui.StrokeJoin.round
    ..color = const Color(0xD9FB923C);
  static final ui.Paint _arrowFillPaint = ui.Paint();
  static final ui.Paint _arrowStrokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.4
    ..color = const Color(0xDD090B10);
  static final ui.Paint _sectorFillPaint = ui.Paint()
    ..style = ui.PaintingStyle.fill;
  static final ui.Paint _sectorStrokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke;
  static final ui.Paint _trailPaint = ui.Paint()
    ..strokeCap = ui.StrokeCap.round
    ..strokeWidth = 3.5;
  static final ui.Paint _fireShieldAuraFillPaint = ui.Paint()
    ..style = ui.PaintingStyle.fill;
  static final ui.Paint _fireShieldAuraStrokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.0;
  static final ui.Paint _fireShieldSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.low;
  static final ui.Paint _sonicSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;
  static final ui.Paint _sonicAuraStrokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.6;
  static final ui.Paint _sonicAuraFillPaint = ui.Paint()
    ..style = ui.PaintingStyle.fill;
  static final ui.Paint _cgazArcPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeCap = ui.StrokeCap.butt;
  static final ui.Paint _cgazNeedlePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeCap = ui.StrokeCap.round
    ..strokeWidth = 3.0;
  static final ui.Paint _cgazTipFillPaint = ui.Paint()
    ..style = ui.PaintingStyle.fill;
  static const ui.Rect _cgazArcRect = ui.Rect.fromLTRB(-56.0, -56.0, 56.0, 56.0);

  final ui.Path _backChevronPath = ui.Path();
  final ui.Path _arrowPath = ui.Path();
  final ui.Path _sectorPath = ui.Path();

  double get hitboxRadius => configGetter().hero.hitboxRadius;

  void syncHeroStatsFromConfig() {
    final newMax = configGetter().hero.maxHp;
    final wasFull = hp >= maxHp - 0.01;
    maxHp = newMax;
    if (wasFull || hp > maxHp) {
      hp = maxHp;
    }

    final newMaxEnergy = configGetter().abilities.maxEnergy;
    final wasFullEnergy = energy >= maxEnergy - 0.01;
    maxEnergy = newMaxEnergy;
    if (wasFullEnergy || energy > maxEnergy) {
      energy = maxEnergy;
    }

    final newMaxRed = configGetter().abilities.sonicSet.maxRedEnergy;
    maxRedEnergy = newMaxRed;
    if (redEnergy > maxRedEnergy) {
      redEnergy = maxRedEnergy;
    }
    quakeSkate.updateConfig(configGetter());
    _syncOverchargeSpeedMultipliers();
  }

  /// Toggles Quake 3 / Roller-Blade skating movement on or off (Space key),
  /// preserving momentum smoothly when switching.
  void setQuakeSkateMode(bool enabled, {bool showPopup = true}) {
    if (quakeSkateMode == enabled) return;
    quakeSkateMode = enabled;
    if (enabled) {
      quakeSkate.seedFromVelocity(
        movement.currentVelocity,
        fallbackHeading: movement.facingAngleRadians,
      );
      movement.cancelDashAndRun();
    } else {
      movement.setFacingAngle(quakeSkate.headingAngleRadians);
      quakeSkate.reset(facingAngleRadians: movement.facingAngleRadians);
    }
    if (showPopup) {
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(0, -86),
          text: enabled ? 'ROLLER-BLADE MODE: ON' : 'ROLLER-BLADE MODE: OFF',
          color: enabled
              ? const Color(0xFF34D399)
              : const Color(0xFFCBD5E1),
          fontSize: 13.5,
          duration: 0.75,
        ),
      );
    }
  }

  /// Current real movement speed in px/s (for Race Track speedometer & HUD).
  double get currentMoveSpeed {
    if (isSonicDashing) {
      final cfg = configGetter();
      final baseDash =
          cfg.hero.dashDistance / math.max(0.01, cfg.hero.dashDuration);
      return baseDash *
          cfg.abilities.sonicSet.ultraSonicDash.dashSpeedMultiplier *
          overchargeMoveSpeedMultiplier;
    }
    if (isSonicRunning) {
      final cfg = configGetter();
      return cfg.hero.runSpeed *
          cfg.abilities.sonicSet.ultraSonicDash.holdRunSpeedMultiplier *
          overchargeMoveSpeedMultiplier;
    }
    if (quakeSkateMode) {
      return quakeSkate.currentSpeed;
    }
    return movement.currentVelocity.length;
  }

  bool get isFullHp => hp >= maxHp - 0.01;

  void restoreFullHp() {
    maxHp = configGetter().hero.maxHp;
    hp = maxHp;
    maxEnergy = configGetter().abilities.maxEnergy;
    energy = maxEnergy;
    maxRedEnergy = configGetter().abilities.sonicSet.maxRedEnergy;
    clearAllAbilityBuffs();
    _invulnTimer = 0.5;
    _hurtFlashTimer = 0.0;
    _healFlashTimer = 0.0;
  }

  void clearAllAbilityBuffs() {
    clearFireShield();
    clearSonicBuffs(resetRedEnergy: true);
  }

  void clearSonicBuffs({bool resetRedEnergy = true}) {
    _sonicDashRemainingDist = 0.0;
    _isSonicRunning = false;
    _sonicBumpCooldowns.clear();
    kineticArmorDurationRemaining = 0.0;
    kineticArmorDurationMax = 0.0;
    overchargeDurationRemaining = 0.0;
    overchargeDurationMax = 0.0;
    if (resetRedEnergy) {
      redEnergy = 0.0;
    }
    _syncOverchargeSpeedMultipliers();
  }

  void _syncOverchargeSpeedMultipliers() {
    combat.setExternalAttackSpeedMultiplier(overchargeAttackSpeedMultiplier);
    movement.setExternalMoveSpeedMultiplier(overchargeMoveSpeedMultiplier);
  }

  /// Adds [amount] redline energy (F2 set only). Any points past [maxRedEnergy]
  /// (including all points gained while Overcharge locks redline at 100) overflow
  /// 1:1 into normal energy!
  void addRedEnergy(double amount, {bool showPopup = false}) {
    if (!hasRedEnergy || amount <= 0.0) return;

    if (isOverchargeActive) {
      redEnergy = maxRedEnergy;
      restoreEnergy(amount, showPopup: showPopup);
      return;
    }

    final headroom = math.max(0.0, maxRedEnergy - redEnergy);
    final addedToRed = math.min(amount, headroom);
    final overflow = amount - addedToRed;
    redEnergy = math.min(maxRedEnergy, redEnergy + addedToRed);

    if (showPopup && addedToRed >= 0.5) {
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(18, -88),
          text: '+${addedToRed.toStringAsFixed(0)} RED',
          color: const Color(0xFFEF4444),
          fontSize: 12.5,
          duration: 0.60,
        ),
      );
    }

    if (overflow > 0.0) {
      restoreEnergy(overflow, showPopup: showPopup);
    }
  }

  /// Training room helper: fills Redline energy to 100 immediately.
  void fillRedEnergy() {
    if (!hasRedEnergy) return;
    redEnergy = maxRedEnergy;
    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -88),
        text: 'REDLINE MAX (100)!',
        color: const Color(0xFFF87171),
        fontSize: 13.5,
        duration: 0.70,
      ),
    );
  }

  /// Starts F2 Ability U: Ultra Sonic Dash (1.5x dash distance, 5x dash speed).
  /// Holding U transitions smoothly into 2.5x run speed Sonic Run.
  void startUltraSonicDash({
    required double aimAngleRadians,
    required bool holdU,
  }) {
    final cfg = configGetter();
    final dashCfg = cfg.abilities.sonicSet.ultraSonicDash;

    addRedEnergy(dashCfg.redEnergyGain);

    _sonicAngleRadians = normalizeAngleRadians(aimAngleRadians);
    _sonicDashRemainingDist =
        cfg.hero.dashDistance * dashCfg.dashDistanceMultiplier;
    _isSonicRunning = holdU;
    _dashGhostCooldown = 0.0;

    movement.cancelDashAndRun();
    movement.setFacingAngle(_sonicAngleRadians);
    if (!combat.isAttacking) {
      combat.setFacingAngle(_sonicAngleRadians);
    }

    parent?.add(
      SonicBurstVfx(
        origin: position.clone(),
        radius: 68.0,
        sprites: sprites,
        duration: 0.30,
      ),
    );
  }

  void stopSonicRun() {
    _isSonicRunning = false;
  }

  /// Activates or refreshes F2 Ability O: Kinetic Armor (20s duration).
  void activateKineticArmor() {
    final armorCfg = configGetter().abilities.sonicSet.kineticArmor;
    final wasActive = isKineticArmorActive;
    kineticArmorDurationMax = armorCfg.durationSeconds;
    kineticArmorDurationRemaining = armorCfg.durationSeconds;

    parent?.add(
      SonicBurstVfx(
        origin: position.clone(),
        radius: 72.0,
        sprites: sprites,
        duration: 0.34,
        accentColor: const Color(0xFF22D3EE),
      ),
    );
    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -88),
        text: wasActive ? 'KINETIC ARMOR REFRESHED!' : 'KINETIC ARMOR!',
        color: const Color(0xFF38BDF8),
        fontSize: 13.5,
        duration: 0.75,
      ),
    );
  }

  /// Activates F2 Ability P: Overcharge (+100% move & attack speed for 30s,
  /// locks red energy at 100, then resets red energy to 0 on expiry).
  void activateOvercharge() {
    final ocCfg = configGetter().abilities.sonicSet.overcharge;
    overchargeDurationMax = ocCfg.durationSeconds;
    overchargeDurationRemaining = ocCfg.durationSeconds;
    redEnergy = maxRedEnergy;
    _syncOverchargeSpeedMultipliers();

    parent?.add(
      SonicBurstVfx(
        origin: position.clone(),
        radius: 120.0,
        sprites: sprites,
        duration: 0.48,
        accentColor: const Color(0xFFEF4444),
        useElectroSprite: true,
      ),
    );
    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -94),
        text: 'OVERCHARGE! 2x SPEED!',
        color: const Color(0xFFF87171),
        fontSize: 15.5,
        duration: 0.95,
      ),
    );
  }

  /// Attempts to spend [cost] energy. Returns true if spent, false if insufficient.
  bool trySpendEnergy(double cost) {
    if (cost <= 0) return true;
    if (energy + 1e-6 < cost) {
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(0, -78),
          text: 'LOW ENERGY',
          color: const Color(0xFF38BDF8),
          fontSize: 13.0,
          duration: 0.65,
        ),
      );
      return false;
    }
    energy = math.max(0.0, energy - cost);
    return true;
  }

  /// Restores [amount] energy (clamped to [maxEnergy]).
  double restoreEnergy(double amount, {bool showPopup = false}) {
    if (amount <= 0) return 0.0;
    final prev = energy;
    energy = math.min(maxEnergy, energy + amount);
    final gained = energy - prev;
    if (showPopup && gained >= 0.5) {
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(0, -90),
          text: '+${gained.toStringAsFixed(0)} EN',
          color: const Color(0xFF38BDF8),
          fontSize: 13.0,
          duration: 0.65,
        ),
      );
    }
    return gained;
  }

  /// Activates or refreshes Fire Shield (Ability U) to full barrier & duration.
  void activateFireShield() {
    final cfg = configGetter().abilities.fireShield;
    final wasActive = isFireShieldActive;
    fireShieldMax = cfg.absorbDamage;
    fireShieldRemaining = cfg.absorbDamage;
    fireShieldDurationMax = cfg.durationSeconds;
    fireShieldDurationRemaining = cfg.durationSeconds;

    final shieldRadius =
        configGetter().sword.range * cfg.radiusSwordRangeMultiplier;
    parent?.add(
      FireBurstVfx(
        origin: position.clone(),
        radius: shieldRadius * 0.72,
        sprites: sprites,
        duration: 0.34,
      ),
    );
    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -88),
        text: wasActive ? 'FIRE SHIELD REFRESHED!' : 'FIRE SHIELD!',
        color: const Color(0xFFFB923C),
        fontSize: 14.0,
        duration: 0.75,
      ),
    );
  }

  void clearFireShield() {
    fireShieldRemaining = 0.0;
    fireShieldMax = 0.0;
    fireShieldDurationRemaining = 0.0;
    fireShieldDurationMax = 0.0;
  }

  /// Heals the hero by [amount] HP (capped at [maxHp]) and returns the actual HP restored.
  /// Returns 0.0 if hero is already at full HP so health packs are not wasted.
  double heal(double amount) {
    if (amount <= 0 || isFullHp) return 0.0;
    final prev = hp;
    hp = math.min(maxHp, hp + amount);
    final restored = hp - prev;
    if (restored <= 0.0) return 0.0;
    _healFlashTimer = 0.24;
    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -78),
        text: '+${restored.toStringAsFixed(0)} HP',
        color: const Color(0xFF4ADE80),
        fontSize: 16.0,
        duration: 0.85,
      ),
    );
    return restored;
  }

  /// Heals the hero by [percent]% of [maxHp] (e.g. 40.0 -> 40% max HP).
  double healPercentOfMaxHp(double percent) {
    if (percent <= 0) return 0.0;
    return heal(maxHp * (percent / 100.0));
  }

  void takeDamage(double amount) {
    if (amount <= 0 || _invulnTimer > 0) return;

    var remainingDamage = amount;

    // Kinetic Armor (F2 Ability O): percentage DR = (redEnergy / maxRedEnergy) * 80%
    // and grants +1 red energy when hit.
    if (isKineticArmorActive) {
      final dr = kineticArmorDamageReductionFraction;
      if (dr > 0.0) {
        remainingDamage = remainingDamage * (1.0 - dr);
      }
      final armorCfg = configGetter().abilities.sonicSet.kineticArmor;
      addRedEnergy(armorCfg.redEnergyOnHit, showPopup: true);
    }

    if (isFireShieldActive) {
      final absorbed = math.min(fireShieldRemaining, remainingDamage);
      fireShieldRemaining = math.max(0.0, fireShieldRemaining - absorbed);
      remainingDamage -= absorbed;

      if (fireShieldRemaining <= 0.0) {
        clearFireShield();
        parent?.add(
          FireBurstVfx(
            origin: position.clone(),
            radius: 75.0,
            sprites: sprites,
            duration: 0.36,
            accentColor: const Color(0xFFEF4444),
          ),
        );
        parent?.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -90),
            text: 'SHIELD BROKEN!',
            color: const Color(0xFFF97316),
            fontSize: 14.5,
            duration: 0.85,
          ),
        );
      } else {
        parent?.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -78),
            text: 'SHIELD -${absorbed.toStringAsFixed(0)}',
            color: const Color(0xFFFBBF24),
            fontSize: 14.0,
            duration: 0.65,
          ),
        );
      }

      if (remainingDamage <= 0.0) {
        _invulnTimer = configGetter().hero.invulnerabilitySeconds;
        return;
      }
    }

    hp = math.max(0.0, hp - remainingDamage);
    _invulnTimer = configGetter().hero.invulnerabilitySeconds;
    _hurtFlashTimer = 0.18;

    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -76),
        text: '-${remainingDamage.toStringAsFixed(0)}',
        color: const Color(0xFFF87171),
        fontSize: 16.0,
      ),
    );

    if (hp <= 0) {
      onHeroDied();
    }
  }

  void _handleFeedback(CombatFeedback feedback, int comboCount) {
    switch (feedback) {
      case CombatFeedback.tooEarlyComboDropped:
        final cancelled = configGetter().combo.cancelHitOnEarlyPress;
        parent?.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -70),
            text: cancelled
                ? 'TOO EARLY (CANCELLED)'
                : 'TOO EARLY (COMBO DROPPED)',
            color: const Color(0xFFF87171),
            fontSize: 13.5,
            duration: 0.70,
          ),
        );
      case CombatFeedback.windowMissed:
        parent?.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -70),
            text: 'TOO LATE',
            color: const Color(0xFFFB923C),
            fontSize: 13.0,
            duration: 0.70,
          ),
        );
      case CombatFeedback.missedTargetReset:
        parent?.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -70),
            text: 'MISS',
            color: const Color(0xFF94A3B8),
            fontSize: 13.0,
            duration: 0.70,
          ),
        );
      case CombatFeedback.comboTriggered:
        parent?.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -74),
            text: 'COMBO x${comboCount + 1}!',
            color: const Color(0xFF38BDF8),
            fontSize: 14.5,
            duration: 0.75,
          ),
        );
      case CombatFeedback.comboMoveTriggered:
      case CombatFeedback.specialTriggered:
      case CombatFeedback.weaponSwitched:
      case CombatFeedback.none:
        break;
    }
  }

  void _handleSwingStarted(ActiveSwingSpec swing) {
    final walkDuring = configGetter().hero.walkDuringAttacks;
    movement.cancelDashAndRun(
      preserveDriftWalkMomentum: walkDuring,
    );
    if (!walkDuring || swing.attackNumberInCombo == 1) {
      movement.setFacingAngle(swing.facingAngleRadians);
    }
    _dashGhostCooldown = 0.0;
    if (swing.comboMove != null) {
      final move = swing.comboMove!;
      final text = swing.repeatIndex == 1
          ? '${move.name.toUpperCase()} (${move.sequenceCode})!'
          : '${move.name.toUpperCase()} x${swing.repeatIndex}!';
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(0, -90),
          text: text,
          color: const Color(0xFFFDE047),
          fontSize: swing.repeatIndex == 1 ? 16.0 : 14.5,
          duration: swing.repeatIndex == 1 ? 0.95 : 0.55,
        ),
      );
    } else if (swing.isSpecialThirdHit) {
      final label = switch (swing.weapon) {
        WeaponType.sword => '360° WHIRLWIND!',
        WeaponType.hammer => 'SEISMIC STUN!',
        WeaponType.spear => 'PIERCING LANCE!',
      };
      final color = switch (swing.weapon) {
        WeaponType.sword => const Color(0xFF67E8F9),
        WeaponType.hammer => const Color(0xFFFBBF24),
        WeaponType.spear => const Color(0xFF6EE7B7),
      };
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(0, -86),
          text: label,
          color: color,
          fontSize: 15.5,
          duration: 0.85,
        ),
      );
    }
  }

  void _handleEnterForwardSwing(ActiveSwingSpec swing, double forwardDuration) {
    audio?.playSwing(durationSeconds: forwardDuration);
  }

  bool _handleEnterHitPhase(ActiveSwingSpec swing) {
    // Spawn signature shockwave right as Hit begins on combo finishers & 3rd-hit specials!
    if (swing.isEnhancedAttack) {
      final ShockwaveStyle style;
      if (swing.is360Spin && swing.weapon == WeaponType.hammer) {
        style = ShockwaveStyle.hammerSlam;
      } else if (swing.is360Spin) {
        style = ShockwaveStyle.swordWhirlwind;
      } else {
        style = switch (swing.weapon) {
          WeaponType.sword => ShockwaveStyle.swordWhirlwind,
          WeaponType.hammer => ShockwaveStyle.hammerSlam,
          WeaponType.spear => ShockwaveStyle.spearPierce,
        };
      }
      parent?.add(
        SpecialAttackVfx(
          origin: position.clone(),
          radius: swing.range,
          style: style,
          angleRadians: swing.facingAngleRadians,
        ),
      );
    }
    return _checkSwingHits(swing);
  }

  bool _checkSwingHits(ActiveSwingSpec swing) {
    var dealtAny = false;
    final halfAngleRad = (swing.angleDegrees * 0.5) * (math.pi / 180.0);
    final facingAngle = swing.facingAngleRadians;

    for (final target in targetsGetter()) {
      if (!target.isTargetAlive || target.hasBeenHitBySwing(swing.swingId)) {
        continue;
      }
      final delta = target.position - position;
      final dist = delta.length;
      if (dist > swing.range + target.bodyRadius) {
        continue;
      }

      if (!swing.is360Spin && swing.angleDegrees < 359.5 && dist > 6.0) {
        final angleToTarget = math.atan2(delta.y, delta.x);
        final diff = _normalizeAngleDiff(angleToTarget - facingAngle).abs();
        // Account for target's angular radius so edges of wide monsters clip naturally
        final angularRadius = dist > target.bodyRadius
            ? math.asin((target.bodyRadius / dist).clamp(0.0, 1.0))
            : math.pi;
        if (diff > halfAngleRad + angularRadius * 0.65) {
          continue;
        }
      }

      final kbDir = dist > 0.01
          ? (delta / dist)
          : Vector2(math.cos(facingAngle), math.sin(facingAngle));
      target.receiveAttackHit(
        swingId: swing.swingId,
        damage: swing.damage,
        stunSeconds: swing.stunDurationSeconds,
        knockbackVector: kbDir * swing.knockbackDistance,
        isSpecial: swing.isEnhancedAttack,
      );
      dealtAny = true;
    }

    if (dealtAny && _lastHitSfxSwingId != swing.swingId) {
      _lastHitSfxSwingId = swing.swingId;
      audio?.playHit();
    }

    return dealtAny;
  }

  static double _normalizeAngleDiff(double a) {
    while (a > math.pi) {
      a -= 2 * math.pi;
    }
    while (a < -math.pi) {
      a += 2 * math.pi;
    }
    return a;
  }

  void stepHero(
    double dt, {
    required Direction8? heldWasd,
    int? heldWasdMask,
    double? energyRegenOverridePerSecond,
    bool holdSonicU = false,
    bool isOffTrack = false,
  }) {
    if (_invulnTimer > 0) {
      _invulnTimer = math.max(0.0, _invulnTimer - dt);
    }
    if (_hurtFlashTimer > 0) {
      _hurtFlashTimer = math.max(0.0, _hurtFlashTimer - dt);
    }
    if (_healFlashTimer > 0) {
      _healFlashTimer = math.max(0.0, _healFlashTimer - dt);
    }

    final cfg = configGetter();
    final sonicCfg = cfg.abilities.sonicSet;

    // Update sonic bump cooldowns
    if (_sonicBumpCooldowns.isNotEmpty) {
      final expired = <CombatTarget>[];
      _sonicBumpCooldowns.forEach((target, rem) {
        final next = rem - dt;
        if (next <= 0.0 || !target.isTargetAlive) {
          expired.add(target);
        } else {
          _sonicBumpCooldowns[target] = next;
        }
      });
      for (final t in expired) {
        _sonicBumpCooldowns.remove(t);
      }
    }

    if (!holdSonicU) {
      _isSonicRunning = false;
    }

    // Passive energy regeneration (+1/s normally, or +50/s inside Training Room Energy Circle).
    // While actively holding Sonic Run outside the Energy Circle, suppress base passive regen
    // so Sonic Run cleanly consumes 1 energy/second.
    final bool suppressBaseRegen =
        _isSonicRunning && energyRegenOverridePerSecond == null;
    final double effectiveRegen = energyRegenOverridePerSecond != null
        ? math.max(
            cfg.abilities.energyRegenPerSecond,
            energyRegenOverridePerSecond,
          )
        : (suppressBaseRegen ? 0.0 : cfg.abilities.energyRegenPerSecond);
    if (energy < maxEnergy && effectiveRegen > 0) {
      energy = math.min(maxEnergy, energy + effectiveRegen * dt);
    }

    // Redline energy decay (0.1/s) and F2 buff timers
    if (hasRedEnergy) {
      if (isKineticArmorActive) {
        kineticArmorDurationRemaining = math.max(
          0.0,
          kineticArmorDurationRemaining - dt,
        );
      }
      if (isOverchargeActive) {
        redEnergy = maxRedEnergy;
        _syncOverchargeSpeedMultipliers();
        overchargeDurationRemaining = math.max(
          0.0,
          overchargeDurationRemaining - dt,
        );
        if (overchargeDurationRemaining <= 0.0) {
          overchargeDurationRemaining = 0.0;
          overchargeDurationMax = 0.0;
          redEnergy = 0.0;
          _syncOverchargeSpeedMultipliers();
          parent?.add(
            FloatingTextComponent(
              worldPos: position + Vector2(0, -86),
              text: 'OVERCHARGE ENDED',
              color: const Color(0xFF94A3B8),
              fontSize: 13.0,
              duration: 0.75,
            ),
          );
        }
      } else if (redEnergy > 0.0 && sonicCfg.redEnergyDecayPerSecond > 0.0) {
        redEnergy = math.max(
          0.0,
          redEnergy - sonicCfg.redEnergyDecayPerSecond * dt,
        );
      }
    }

    // Active Fire Shield (U): tick duration + deal 30 DPS in sword attack radius
    if (isFireShieldActive) {
      final shieldCfg = cfg.abilities.fireShield;
      final activeDt = math.min(dt, fireShieldDurationRemaining);
      fireShieldDurationRemaining = math.max(
        0.0,
        fireShieldDurationRemaining - dt,
      );
      final shieldRadius =
          cfg.sword.range * shieldCfg.radiusSwordRangeMultiplier;
      if (shieldCfg.damagePerSecond > 0 && activeDt > 0) {
        final tickDamage = shieldCfg.damagePerSecond * activeDt;
        for (final target in targetsGetter()) {
          if (!target.isTargetAlive) continue;
          final hitRange = shieldRadius + target.bodyRadius;
          if (position.distanceToSquared(target.position) <=
              hitRange * hitRange) {
            target.receiveContinuousDamage(tickDamage, isFire: true);
          }
        }
      }
      if (fireShieldDurationRemaining <= 0.0) {
        clearFireShield();
      }
    }

    // Movement controller owns locomotion facing across all 4 control modes.
    combat.update(dt);

    final arena = arenaGetter();

    if (isSonicDashing) {
      _stepUltraSonicDash(dt, arena: arena, holdSonicU: holdSonicU);
    } else if (_isSonicRunning) {
      _stepUltraSonicRun(
        dt,
        arena: arena,
        heldWasd: heldWasd,
        holdSonicU: holdSonicU,
      );
    } else if (quakeSkateMode) {
      _stepQuakeSkate(
        dt,
        arena: arena,
        heldMask: heldWasdMask ?? movement.heldMask,
        isOffTrack: isOffTrack,
      );
    } else if (combat.canWalkNormally) {
      final moveDelta = movement.update(dt, movementLocked: false);
      combat.setFacingAngle(movement.facingAngleRadians);
      if (movement.isMovementDashing) {
        _dashGhostCooldown -= dt;
        if (_dashGhostCooldown <= 0) {
          _dashGhostCooldown = 0.04;
          _spawnMovementDashGhost();
        }
      } else {
        _dashGhostCooldown = 0.0;
      }
      if (moveDelta.length2 > 1e-6) {
        final desired = position + moveDelta;
        position.setFrom(arena.resolveMovement(desired, hitboxRadius));
      }
      if (isOffTrack) {
        // Gentle off-track notice only affects speed in Race Track when skating
        quakeSkate.isOnOffTrackRough = true;
      } else {
        quakeSkate.isOnOffTrackRough = false;
      }
    } else {
      final allowWalkDuringAttack = configGetter().hero.walkDuringAttacks;
      final Vector2 walkDelta;
      if (allowWalkDuringAttack) {
        walkDelta = movement.updateWalkDuringAttack(dt);
      } else {
        // Locked normal WASD walking/dashing; only attack-dash velocity applies during Back + Forward swing!
        movement.update(dt, movementLocked: true);
        movement.setFacingAngle(combat.facingAngleRadians);
        walkDelta = Vector2.zero();
      }

      final dashVel = combat.currentDashVelocity;
      var totalDelta = walkDelta;
      if (dashVel.length2 > 1.0) {
        _dashGhostCooldown -= dt;
        if (_dashGhostCooldown <= 0) {
          _dashGhostCooldown = 0.045;
          _spawnAttackDashGhost();
        }
        totalDelta = walkDelta + dashVel * dt;
      } else {
        _dashGhostCooldown = 0.0;
      }

      if (totalDelta.length2 > 1e-6) {
        final desired = position + totalDelta;
        position.setFrom(arena.resolveMovement(desired, hitboxRadius));
      }
    }

    _animTime += dt;
    final newP = position.y.round();
    if (priority != newP) priority = newP;
  }

  void _stepQuakeSkate(
    double dt, {
    required RoomArena arena,
    required int heldMask,
    required bool isOffTrack,
  }) {
    final skateDelta = quakeSkate.update(
      dt,
      heldMask: heldMask,
      externalMoveSpeedMultiplier: overchargeMoveSpeedMultiplier,
      isOffTrack: isOffTrack,
    );

    // Attacks & abilities still work smoothly while gliding!
    final attackDashDelta = combat.isAttacking
        ? combat.currentDashVelocity * dt
        : Vector2.zero();
    final totalDelta = skateDelta + attackDashDelta;

    final startPos = position.clone();
    if (totalDelta.length2 > 1e-6) {
      final dist = totalDelta.length;
      final subSteps = math.max(1, (dist / 20.0).ceil());
      final subDelta = totalDelta / subSteps.toDouble();
      for (var s = 0; s < subSteps; s++) {
        final desired = position + subDelta;
        position.setFrom(arena.resolveMovement(desired, hitboxRadius));
      }
    }
    final actualDelta = position - startPos;
    quakeSkate.syncAfterCollision(
      desiredDelta: totalDelta,
      actualDelta: actualDelta,
      dt: dt,
    );

    movement.setFacingAngle(quakeSkate.headingAngleRadians);
    if (!combat.isAttacking) {
      combat.setFacingAngle(quakeSkate.headingAngleRadians);
    }

    // Spawn sleek skate speed afterimages above 1.6x normal run speed
    final speedRatio = quakeSkate.currentSpeed /
        math.max(1.0, configGetter().hero.runSpeed);
    if (speedRatio >= 1.65) {
      _dashGhostCooldown -= dt;
      if (_dashGhostCooldown <= 0.0) {
        _dashGhostCooldown = (0.065 / speedRatio).clamp(0.018, 0.045);
        _spawnSkateGhost(speedRatio);
      }
    } else {
      _dashGhostCooldown = 0.0;
    }
  }

  void _spawnSkateGhost(double speedRatio) {
    if (!sprites.isLoaded) return;
    final img = sprites.knightImage(KnightSheet.run);
    final col = ((_animTime * (18.0 + speedRatio * 5.0)).floor()) % 15;
    final row = Direction8.fromAngle(quakeSkate.headingAngleRadians).spriteRow;
    final src = ui.Rect.fromLTWH(col * 128.0, row * 128.0, 128, 128);
    final Color color;
    if (speedRatio >= 3.2) {
      color = const Color(0xFFF87171);
    } else if (speedRatio >= 2.2) {
      color = const Color(0xFFFBBF24);
    } else {
      color = const Color(0xFF34D399);
    }
    parent?.add(
      DashGhostVfx(
        sheet: img,
        srcRect: src,
        worldPos: position,
        ghostColor: color,
        duration: 0.16,
      ),
    );
  }

  void _stepUltraSonicDash(
    double dt, {
    required RoomArena arena,
    required bool holdSonicU,
  }) {
    final cfg = configGetter();
    final dashCfg = cfg.abilities.sonicSet.ultraSonicDash;
    final baseDashSpeed =
        cfg.hero.dashDistance / math.max(0.01, cfg.hero.dashDuration);
    final sonicDashSpeed =
        baseDashSpeed *
        dashCfg.dashSpeedMultiplier *
        overchargeMoveSpeedMultiplier;

    final maxStepDist = sonicDashSpeed * dt;
    final moveDist = math.min(_sonicDashRemainingDist, maxStepDist);
    final cosA = math.cos(_sonicAngleRadians);
    final sinA = math.sin(_sonicAngleRadians);

    // Sub-step so high-speed 5x sonic dash never tunnels through enemies or pillars
    final subSteps = math.max(1, (moveDist / 18.0).ceil());
    final subDist = moveDist / subSteps;
    for (var s = 0; s < subSteps; s++) {
      final desired = Vector2(
        position.x + cosA * subDist,
        position.y + sinA * subDist,
      );
      position.setFrom(arena.resolveMovement(desired, hitboxRadius));
      _checkSonicEnemyBumps();
    }

    _sonicDashRemainingDist = math.max(0.0, _sonicDashRemainingDist - moveDist);
    movement.setFacingAngle(_sonicAngleRadians);
    if (!combat.isAttacking) {
      combat.setFacingAngle(_sonicAngleRadians);
    }

    _dashGhostCooldown -= dt;
    if (_dashGhostCooldown <= 0) {
      _dashGhostCooldown = 0.016;
      _spawnSonicGhost();
    }

    if (_sonicDashRemainingDist <= 0.001) {
      _sonicDashRemainingDist = 0.0;
      if (holdSonicU && energy > 0.0) {
        _isSonicRunning = true;
      } else {
        _isSonicRunning = false;
      }
    }
  }

  void _stepUltraSonicRun(
    double dt, {
    required RoomArena arena,
    required Direction8? heldWasd,
    required bool holdSonicU,
  }) {
    final cfg = configGetter();
    final dashCfg = cfg.abilities.sonicSet.ultraSonicDash;

    if (!holdSonicU || energy <= 0.0) {
      _isSonicRunning = false;
      return;
    }

    // Consume 1 energy per second of holding U
    final energyDrain = dashCfg.holdEnergyCostPerSecond * dt;
    energy = math.max(0.0, energy - energyDrain);

    // Slow drift-like steering toward held WASD direction
    final startAngle = _sonicAngleRadians;
    double appliedTurn = 0.0;
    if (heldWasd != null) {
      final diff = normalizeAngleRadians(heldWasd.angleRadians - startAngle);
      final maxTurn =
          (dashCfg.holdTurnRateDegreesPerSecond * math.pi / 180.0) * dt;
      if (diff.abs() <= maxTurn) {
        appliedTurn = diff;
        _sonicAngleRadians = heldWasd.angleRadians;
      } else {
        appliedTurn = (diff >= 0 ? 1.0 : -1.0) * maxTurn;
        _sonicAngleRadians = normalizeAngleRadians(startAngle + appliedTurn);
      }
    }
    final moveAngle = normalizeAngleRadians(startAngle + appliedTurn * 0.5);

    final speed =
        cfg.hero.runSpeed *
        dashCfg.holdRunSpeedMultiplier *
        overchargeMoveSpeedMultiplier;
    final moveDist = speed * dt;
    final cosA = math.cos(moveAngle);
    final sinA = math.sin(moveAngle);

    final subSteps = math.max(1, (moveDist / 20.0).ceil());
    final subDist = moveDist / subSteps;
    for (var s = 0; s < subSteps; s++) {
      final desired = Vector2(
        position.x + cosA * subDist,
        position.y + sinA * subDist,
      );
      position.setFrom(arena.resolveMovement(desired, hitboxRadius));
      _checkSonicEnemyBumps();
    }

    movement.setFacingAngle(_sonicAngleRadians);
    if (!combat.isAttacking) {
      combat.setFacingAngle(_sonicAngleRadians);
    }

    _dashGhostCooldown -= dt;
    if (_dashGhostCooldown <= 0) {
      _dashGhostCooldown = 0.032;
      _spawnSonicGhost();
    }

    if (energy <= 0.0) {
      _isSonicRunning = false;
    }
  }

  void _checkSonicEnemyBumps() {
    final sonicCfg = configGetter().abilities.sonicSet;
    final dashCfg = sonicCfg.ultraSonicDash;
    final armorCfg = sonicCfg.kineticArmor;

    for (final target in targetsGetter()) {
      if (!target.isTargetAlive) continue;
      if (_sonicBumpCooldowns.containsKey(target)) continue;

      final bumpRange = hitboxRadius + target.bodyRadius + 10.0;
      if (position.distanceToSquared(target.position) <=
          bumpRange * bumpRange) {
        _sonicBumpCooldowns[target] = dashCfg.bumpCooldownSeconds;
        final delta = target.position - position;
        final pushDir = delta.length > 0.01
            ? delta.normalized()
            : Vector2(
                math.cos(_sonicAngleRadians),
                math.sin(_sonicAngleRadians),
              );
        target.applyPushback(pushDir * dashCfg.bumpKnockbackDistance);

        if (sprites.isLoaded) {
          parent?.add(
            SpriteSheetBurstVfx(
              sheet: sprites.energySmackSheet,
              frameCount: 8,
              frameWidth: 128,
              frameHeight: 96,
              worldPos: target.position + Vector2(0, -24),
              renderSize: Vector2(72, 54),
              duration: 0.28,
            ),
          );
        }

        // Synergy with Kinetic Armor (O): +1 extra red energy per bumped enemy!
        if (isKineticArmorActive) {
          addRedEnergy(armorCfg.redEnergyOnDashBump, showPopup: true);
        }
      }
    }
  }

  void _spawnSonicGhost() {
    if (!sprites.isLoaded) return;
    final img = sprites.knightImage(
      isSonicDashing ? KnightSheet.roll : KnightSheet.run,
    );
    final col = ((_animTime * 28.0).floor()) % 15;
    final row = Direction8.fromAngle(_sonicAngleRadians).spriteRow;
    final src = ui.Rect.fromLTWH(col * 128.0, row * 128.0, 128, 128);
    parent?.add(
      DashGhostVfx(
        sheet: img,
        srcRect: src,
        worldPos: position,
        ghostColor: isOverchargeActive
            ? const Color(0xFFF87171)
            : const Color(0xFF38BDF8),
        duration: 0.18,
      ),
    );
  }

  void _spawnMovementDashGhost() {
    if (!sprites.isLoaded) return;
    final img = sprites.knightImage(KnightSheet.roll);
    final col = (movement.dashProgress * 14.99).floor().clamp(0, 14);
    final row = movement.dashDirection.spriteRow;
    final src = ui.Rect.fromLTWH(col * 128.0, row * 128.0, 128, 128);
    parent?.add(
      DashGhostVfx(
        sheet: img,
        srcRect: src,
        worldPos: position,
        ghostColor: const Color(0xFF93C5FD),
        duration: 0.16,
      ),
    );
  }

  void _spawnAttackDashGhost() {
    if (!sprites.isLoaded) return;
    final swing = combat.activeSwing;
    if (swing == null) return;
    final sheetEnum = sprites.attackSheetFor(
      weapon: swing.weapon,
      kind: swing.kind,
      isSpecialThirdHit: swing.isSpecialThirdHit,
      is360Spin: swing.is360Spin,
    );
    final img = sprites.knightImage(sheetEnum);
    final col = combat.currentKnightAttackFrame;
    final row = combat.facing.spriteRow;
    final src = ui.Rect.fromLTWH(col * 128.0, row * 128.0, 128, 128);
    final ghostColor = _weaponThemeColor(swing.weapon);

    parent?.add(
      DashGhostVfx(
        sheet: img,
        srcRect: src,
        worldPos: position,
        ghostColor: ghostColor,
      ),
    );
  }

  Color _weaponThemeColor(WeaponType weapon) {
    switch (weapon) {
      case WeaponType.sword:
        return const Color(0xFF38BDF8);
      case WeaponType.hammer:
        return const Color(0xFFF59E0B);
      case WeaponType.spear:
        return const Color(0xFF10B981);
    }
  }

  @override
  void render(ui.Canvas canvas) {
    // Incremental 1-sheet-per-frame GPU texture warmup so all 1920x1024 Knight
    // attack sheets are resident in VRAM before the player presses their first attack.
    if (sprites.isLoaded && _warmupSheetIndex < KnightSheet.values.length) {
      final sheet = sprites.knightImage(KnightSheet.values[_warmupSheetIndex]);
      canvas.drawImageRect(sheet, _warmupSrcRect, _warmupDstRect, _warmupPaint);
      _warmupSheetIndex += 1;
    }

    final weaponColor = _weaponThemeColor(combat.activeWeapon);

    // Subtle weapon-colored aura ring at hero's feet (brightens while sprinting/dashing/skating)
    final double skateSpeedRatio = quakeSkateMode
        ? quakeSkate.currentSpeed / math.max(1.0, configGetter().hero.runSpeed)
        : 0.0;
    final ringColor = quakeSkateMode
        ? (quakeSkate.isBraking
              ? const Color(0xFFF87171)
              : (skateSpeedRatio >= 3.0
                    ? const Color(0xFFEF4444)
                    : (skateSpeedRatio >= 2.0
                          ? const Color(0xFFFBBF24)
                          : const Color(0xFF34D399))))
        : (movement.isMovementDashing
              ? const Color(0xFF93C5FD)
              : (movement.isRunning ? const Color(0xFF67E8F9) : weaponColor));
    final ringAlpha = quakeSkateMode
        ? (quakeSkate.isActivelyPumping ? 0.92 : 0.72)
        : (movement.isMovementDashing
              ? 0.80
              : (movement.isRunning ? 0.72 : 0.45));
    _ringPaint
      ..strokeWidth = quakeSkateMode ||
              movement.isRunning ||
              movement.isMovementDashing
          ? 2.8
          : 2.0
      ..color = ringColor.withValues(alpha: ringAlpha);
    canvas.drawOval(_auraOvalRect, _ringPaint);

    // Ground directional movement/aim arrow (highlights turning arc & target heading)
    _renderMovementDirectionArrow(canvas, ringColor);

    // Render Fire Shield ground burn zone behind hero when active
    if (isFireShieldActive) {
      _renderFireShieldBack(canvas);
    }

    // Render live ground attack hitbox sector & dynamic weapon trail during attacks!
    if (combat.isAttacking && combat.activeSwing != null) {
      _renderAttackZoneAndWeaponArc(canvas, combat.activeSwing!);
    }

    // Select Knight 8-directional spritesheet & frame
    late final ui.Image sheetImg;
    late final int frameCol;
    if (combat.isAttacking && combat.activeSwing != null) {
      final swing = combat.activeSwing!;
      sheetImg = sprites.knightImage(
        sprites.attackSheetFor(
          weapon: swing.weapon,
          kind: swing.kind,
          isSpecialThirdHit: swing.isSpecialThirdHit,
          is360Spin: swing.is360Spin,
        ),
      );
      frameCol = combat.currentKnightAttackFrame;
    } else if (isSonicDashing) {
      sheetImg = sprites.knightImage(KnightSheet.roll);
      frameCol = ((_animTime * 36.0).floor()) % 15;
    } else if (_isSonicRunning) {
      sheetImg = sprites.knightImage(KnightSheet.run);
      frameCol = ((_animTime * 32.0).floor()) % 15;
    } else if (quakeSkateMode && quakeSkate.currentSpeed > 18.0) {
      sheetImg = sprites.knightImage(KnightSheet.run);
      final speedScale = (quakeSkate.currentSpeed / 330.0).clamp(0.6, 3.2);
      frameCol = ((_animTime * 16.0 * speedScale).floor()) % 15;
    } else if (movement.isMovementDashing) {
      sheetImg = sprites.knightImage(KnightSheet.roll);
      frameCol = (movement.dashProgress * 14.99).floor().clamp(0, 14);
    } else if (movement.isRunning) {
      sheetImg = sprites.knightImage(KnightSheet.run);
      frameCol = ((_animTime * 21.0).floor()) % 15;
    } else if (movement.isWalking) {
      sheetImg = sprites.knightImage(KnightSheet.walk);
      frameCol = ((_animTime * 15.0).floor()) % 15;
    } else {
      sheetImg = sprites.knightImage(KnightSheet.idle);
      frameCol = ((_animTime * 10.0).floor()) % 15;
    }

    final dirRow = combat.facing.spriteRow;
    final src = ui.Rect.fromLTWH(frameCol * 128.0, dirRow * 128.0, 128, 128);
    final spritePaint = _hurtFlashTimer > 0
        ? _hurtSpritePaint
        : (_healFlashTimer > 0
              ? _healSpritePaint
              : (combat.isComboEligibleInHitWindow
                    ? _comboWindowSpritePaint
                    : _baseSpritePaint));
    canvas.drawImageRect(sheetImg, src, _heroDstRect, spritePaint);

    // Render blazing Fire Shield dome/ring around the hero
    if (isFireShieldActive) {
      _renderFireShieldFront(canvas);
    }

    // Render F2 Kinetic Armor & Overcharge visual effects around hero
    if (isOverchargeActive) {
      _renderOverchargeAura(canvas);
    }
    if (isKineticArmorActive) {
      _renderKineticArmorBubble(canvas);
    }

    // Compact overhead combo badge when chaining combos!
    if (combat.comboCount > 0) {
      final isSpecialNow = combat.activeSwing?.isEnhancedAttack ?? false;
      final badgeText =
          'x${combat.comboCount + 1} (${combat.speedMultiplier.toStringAsFixed(2)}x)';
      if (_comboBadgePainter == null ||
          _cachedComboBadge != badgeText ||
          _cachedComboSpecial != isSpecialNow) {
        _cachedComboBadge = badgeText;
        _cachedComboSpecial = isSpecialNow;
        _comboBadgePainter = TextPainter(
          text: TextSpan(
            text: badgeText,
            style: TextStyle(
              color: isSpecialNow
                  ? const Color(0xFFFDE047)
                  : const Color(0xFF67E8F9),
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
              shadows: const [
                ui.Shadow(
                  color: Color(0xFF000000),
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
      }
      final p = _comboBadgePainter!;
      final badgeW = p.width + 12;
      final badgeH = p.height + 4;
      const topY = -86.0;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: const Offset(0, topY), width: badgeW, height: badgeH),
        const Radius.circular(5),
      );
      canvas.drawRRect(rrect, _badgeBgPaint);
      _badgeBorderPaint.color = isSpecialNow
          ? const Color(0xFFFDE047)
          : const Color(0xFF38BDF8);
      canvas.drawRRect(rrect, _badgeBorderPaint);
      p.paint(canvas, Offset(-p.width * 0.5, topY - p.height * 0.5));
    }
  }

  void _renderMovementDirectionArrow(ui.Canvas canvas, Color accentColor) {
    final angle = combat.isAttacking
        ? combat.facingAngleRadians
        : (quakeSkateMode
              ? quakeSkate.headingAngleRadians
              : movement.facingAngleRadians);
    final mode = movement.mode;
    final isSteeredMode = quakeSkateMode || mode != HeroMovementMode.instant8Way;

    // Render live Quake 3 CGaz sweet-spot arc + Virtual Camera needle when skating
    if (quakeSkateMode) {
      _renderCgazSweetSpotArc(canvas);
    } else if (!combat.isAttacking) {
      final targetAngle = movement.targetAngleRadians;
      if (targetAngle != null) {
        final diff = normalizeAngleRadians(targetAngle - angle);
        if (diff.abs() > 0.06) {
          canvas.drawArc(
            const ui.Rect.fromLTRB(-33.0, -33.0, 33.0, 33.0),
            angle,
            diff,
            false,
            _targetArcPaint,
          );
          final targetPos = ui.Offset(
            math.cos(targetAngle) * 39.0,
            math.sin(targetAngle) * 39.0,
          );
          canvas.drawCircle(targetPos, 4.0, _targetDotFillPaint);
          canvas.drawCircle(targetPos, 4.0, _targetDotStrokePaint);
        }
      }

      // Subtle rear chevron when backpedaling / backstepping in Tank mode
      if (movement.isBackpedaling) {
        final backAngle = angle + math.pi;
        _backChevronPath
          ..reset()
          ..moveTo(
            math.cos(backAngle - 0.30) * 25.0,
            math.sin(backAngle - 0.30) * 25.0,
          )
          ..lineTo(math.cos(backAngle) * 34.0, math.sin(backAngle) * 34.0)
          ..lineTo(
            math.cos(backAngle + 0.30) * 25.0,
            math.sin(backAngle + 0.30) * 25.0,
          );
        canvas.drawPath(_backChevronPath, _backChevronPaint);
      }
    }

    // Main directional movement/aim arrow chevron at hero's feet
    final tipDist = isSteeredMode ? 43.0 : 37.0;
    final wingDist = isSteeredMode ? 28.0 : 26.0;
    final notchDist = isSteeredMode ? 32.0 : 29.0;
    final wingSpread = isSteeredMode ? 0.33 : 0.28;

    final cosA = math.cos(angle);
    final sinA = math.sin(angle);
    _arrowPath
      ..reset()
      ..moveTo(cosA * tipDist, sinA * tipDist)
      ..lineTo(
        math.cos(angle - wingSpread) * wingDist,
        math.sin(angle - wingSpread) * wingDist,
      )
      ..lineTo(cosA * notchDist, sinA * notchDist)
      ..lineTo(
        math.cos(angle + wingSpread) * wingDist,
        math.sin(angle + wingSpread) * wingDist,
      )
      ..close();

    final arrowAlpha = isSteeredMode ? 0.92 : 0.65;
    final fillColor = movement.isTankTurning
        ? const Color(0xFFFDE047)
        : accentColor;
    _arrowFillPaint.color = fillColor.withValues(alpha: arrowAlpha);
    canvas.drawPath(_arrowPath, _arrowFillPaint);
    canvas.drawPath(_arrowPath, _arrowStrokePaint);
  }

  void _renderCgazSweetSpotArc(ui.Canvas canvas) {
    final velAngle = quakeSkate.headingAngleRadians;
    final camAngle = quakeSkate.virtualCameraAngleRadians;
    final camOffset = quakeSkate.cameraOffsetRadians;
    final sweetOuter = quakeSkate.currentSweetSpotOuterRadians;
    final maxSweetRef =
        configGetter().quakeSkate.maxSweetSpotDegrees * (math.pi / 180.0);
    final zone = quakeSkate.currentZone;
    final eff = quakeSkate.currentAccelEfficiency.clamp(0.0, 1.0);

    // 1. Subtle outer reference arc (±45° neutral zone) so the player immediately
    //    sees how narrow the shrinking green sweet spot has become!
    const double fortyFiveRad = 45.0 * (math.pi / 180.0);
    final outerRefSpan = math.max(0.0, math.max(fortyFiveRad, maxSweetRef) - sweetOuter);
    if (outerRefSpan > 0.01) {
      final overLeft = zone == SkateZone.overTurn && camOffset < 0.0;
      final overRight = zone == SkateZone.overTurn && camOffset > 0.0;
      _cgazArcPaint
        ..strokeWidth = overLeft ? 5.5 : 3.8
        ..color = overLeft
            ? const Color(0xAA94A3B8)
            : const Color(0x4464748B);
      canvas.drawArc(
        _cgazArcRect,
        velAngle - math.max(fortyFiveRad, maxSweetRef),
        outerRefSpan,
        false,
        _cgazArcPaint,
      );
      _cgazArcPaint
        ..strokeWidth = overRight ? 5.5 : 3.8
        ..color = overRight
            ? const Color(0xAA94A3B8)
            : const Color(0x4464748B);
      canvas.drawArc(
        _cgazArcRect,
        velAngle + sweetOuter,
        outerRefSpan,
        false,
        _cgazArcPaint,
      );
    }

    // 2. Left & Right shrinking Sweet-Spot wedges (0° -> ±sweetOuter)
    //    Inner 70% = emerald green (gentle ramp), outer 30% = bright lime-gold (PEAK edge!)
    final leftLit = zone == SkateZone.sweetSpot && camOffset < 0.0;
    final rightLit = zone == SkateZone.sweetSpot && camOffset > 0.0;
    final innerSpan = sweetOuter * 0.70;
    final peakSpan = sweetOuter * 0.30;

    // Left inner emerald
    _cgazArcPaint
      ..strokeWidth = leftLit ? (6.5 + 3.5 * eff) : 5.5
      ..color = leftLit
          ? Color.lerp(const Color(0xCC34D399), const Color(0xFFBEF264), eff)!
          : const Color(0x8810B981);
    canvas.drawArc(
      _cgazArcRect,
      velAngle - innerSpan,
      innerSpan,
      false,
      _cgazArcPaint,
    );
    // Left outer peak tip (maximum acceleration zone!)
    _cgazArcPaint
      ..strokeWidth = leftLit ? (8.0 + 4.0 * eff) : 7.0
      ..color = leftLit
          ? const Color(0xFFFDE047)
          : const Color(0xCC4ADE80);
    canvas.drawArc(
      _cgazArcRect,
      velAngle - sweetOuter,
      peakSpan,
      false,
      _cgazArcPaint,
    );

    // Right inner emerald
    _cgazArcPaint
      ..strokeWidth = rightLit ? (6.5 + 3.5 * eff) : 5.5
      ..color = rightLit
          ? Color.lerp(const Color(0xCC34D399), const Color(0xFFBEF264), eff)!
          : const Color(0x8810B981);
    canvas.drawArc(
      _cgazArcRect,
      velAngle,
      innerSpan,
      false,
      _cgazArcPaint,
    );
    // Right outer peak tip (maximum acceleration zone!)
    _cgazArcPaint
      ..strokeWidth = rightLit ? (8.0 + 4.0 * eff) : 7.0
      ..color = rightLit
          ? const Color(0xFFFDE047)
          : const Color(0xCC4ADE80);
    canvas.drawArc(
      _cgazArcRect,
      velAngle + innerSpan,
      peakSpan,
      false,
      _cgazArcPaint,
    );

    // 3. Crisp bright peak boundary ticks right at ±sweetOuter
    _cgazNeedlePaint
      ..strokeWidth = 2.2
      ..color = const Color(0xEEFEF08A);
    for (final sign in const [-1.0, 1.0]) {
      final edgeAngle = velAngle + sign * sweetOuter;
      final cosE = math.cos(edgeAngle);
      final sinE = math.sin(edgeAngle);
      canvas.drawLine(
        ui.Offset(cosE * 49.0, sinE * 49.0),
        ui.Offset(cosE * 63.0, sinE * 63.0),
        _cgazNeedlePaint,
      );
    }

    // 4. Virtual Camera needle + glowing tip dot
    final needleColor = switch (zone) {
      SkateZone.sweetSpot => Color.lerp(
        const Color(0xFF86EFAC),
        const Color(0xFFFEF08A),
        eff,
      )!,
      SkateZone.overTurn => const Color(0xFFCBD5E1),
      SkateZone.braking => const Color(0xFFEF4444),
      SkateZone.deadZone || SkateZone.idle => const Color(0xFFFDE047),
    };
    final cosC = math.cos(camAngle);
    final sinC = math.sin(camAngle);
    final innerPt = ui.Offset(cosC * 24.0, sinC * 24.0);
    final tipPt = ui.Offset(cosC * 65.0, sinC * 65.0);
    _cgazNeedlePaint
      ..strokeWidth = zone == SkateZone.sweetSpot ? (2.8 + 1.4 * eff) : 2.6
      ..color = needleColor;
    canvas.drawLine(innerPt, tipPt, _cgazNeedlePaint);

    _cgazTipFillPaint.color = needleColor;
    canvas.drawCircle(
      tipPt,
      zone == SkateZone.sweetSpot ? (4.4 + 1.6 * eff) : 4.2,
      _cgazTipFillPaint,
    );
    canvas.drawCircle(tipPt, 5.0, _targetDotStrokePaint);
  }

  void _renderAttackZoneAndWeaponArc(ui.Canvas canvas, ActiveSwingSpec swing) {
    final facingAngle = swing.facingAngleRadians;
    final r = swing.range;
    final themeColor = _weaponThemeColor(swing.weapon);

    // Alpha scales up toward Hit phase so the telegraph is readable and punchy
    final phaseAlpha = switch (combat.phase) {
      AttackPhase.idle => 0.0,
      AttackPhase.backSwing => 0.14 * combat.phaseProgress,
      AttackPhase.forwardSwing => 0.14 + 0.22 * combat.phaseProgress,
      AttackPhase.hit => 0.40 * (1.0 - combat.phaseProgress * 0.4),
      AttackPhase.returnPhase => 0.16 * (1.0 - combat.phaseProgress),
    };

    if (phaseAlpha <= 0.01) return;

    if (swing.is360Spin || swing.angleDegrees >= 359.0) {
      // Full circle area (e.g. 3rd combo Sword whirlwind)
      _sectorFillPaint.color = themeColor.withValues(alpha: phaseAlpha * 0.45);
      canvas.drawCircle(ui.Offset.zero, r, _sectorFillPaint);
      _sectorStrokePaint
        ..strokeWidth = 2.2
        ..color = themeColor.withValues(alpha: (phaseAlpha * 1.2).clamp(0.0, 1.0));
      canvas.drawCircle(ui.Offset.zero, r, _sectorStrokePaint);
    } else {
      // Sector arc
      final halfAngleRad = (swing.angleDegrees * 0.5) * (math.pi / 180.0);
      final startAngle = facingAngle - halfAngleRad;
      final sweepAngle = halfAngleRad * 2.0;

      _sectorPath
        ..reset()
        ..moveTo(0, 0)
        ..arcTo(
          ui.Rect.fromCircle(center: ui.Offset.zero, radius: r),
          startAngle,
          sweepAngle,
          false,
        )
        ..close();

      _sectorFillPaint.color = themeColor.withValues(alpha: phaseAlpha * 0.40);
      canvas.drawPath(_sectorPath, _sectorFillPaint);
      _sectorStrokePaint
        ..strokeWidth = 1.8
        ..color = themeColor.withValues(alpha: (phaseAlpha * 1.1).clamp(0.0, 1.0));
      canvas.drawPath(_sectorPath, _sectorStrokePaint);
    }

    // Dynamic blade slash trail during forwardSwing + Hit
    if (combat.phase == AttackPhase.forwardSwing ||
        combat.phase == AttackPhase.hit) {
      final progress = combat.phase == AttackPhase.forwardSwing
          ? combat.phaseProgress * 0.6
          : 0.6 + combat.phaseProgress * 0.4;
      final halfAngleRad = (swing.angleDegrees * 0.5) * (math.pi / 180.0);
      final currentAngle =
          facingAngle - halfAngleRad + halfAngleRad * 2.0 * progress;
      final tip = ui.Offset(
        math.cos(currentAngle) * r,
        math.sin(currentAngle) * r,
      );

      _trailPaint.color = (swing.isEnhancedAttack
              ? const Color(0xFFFDE047)
              : const Color(0xFFFFFFFF))
          .withValues(alpha: 0.85);
      canvas.drawLine(ui.Offset.zero, tip, _trailPaint);
    }
  }

  void _renderFireShieldBack(ui.Canvas canvas) {
    final cfg = configGetter();
    final radius =
        cfg.sword.range * cfg.abilities.fireShield.radiusSwordRangeMultiplier;
    final pulse = 0.5 + 0.5 * math.sin(_animTime * 8.0);
    _fireShieldAuraFillPaint.color = const Color(
      0xFFFF5500,
    ).withValues(alpha: 0.07 + 0.04 * pulse);
    canvas.drawCircle(ui.Offset.zero, radius, _fireShieldAuraFillPaint);

    _fireShieldAuraStrokePaint
      ..strokeWidth = 2.0
      ..color = const Color(0xFFFF8C00).withValues(alpha: 0.42 + 0.22 * pulse);
    canvas.drawCircle(ui.Offset.zero, radius, _fireShieldAuraStrokePaint);
  }

  void _renderFireShieldFront(ui.Canvas canvas) {
    final shieldFrac = fireShieldMax > 0
        ? (fireShieldRemaining / fireShieldMax).clamp(0.0, 1.0)
        : 0.0;
    final pulse = 1.0 + math.sin(_animTime * 9.0) * 0.045;

    // Blazing fire ring sprite encircling the hero
    if (sprites.isLoaded) {
      final frame = ((_animTime * 11.0).floor()) % 5;
      final src = ui.Rect.fromLTWH(frame * 192.0, 0, 192, 192);
      final ringSize = 112.0 * pulse;
      canvas.save();
      canvas.translate(0, -24.0);
      canvas.rotate(_animTime * 1.4);
      _fireShieldSpritePaint.color = ui.Color.fromRGBO(
        255,
        255,
        255,
        0.58 + 0.34 * shieldFrac,
      );
      canvas.drawImageRect(
        sprites.fireRingSheet,
        src,
        ui.Rect.fromCenter(
          center: ui.Offset.zero,
          width: ringSize,
          height: ringSize,
        ),
        _fireShieldSpritePaint,
      );
      canvas.restore();
    } else {
      _fireShieldAuraStrokePaint
        ..strokeWidth = 3.5
        ..color = const Color(0xDDFF7A00);
      canvas.drawCircle(const ui.Offset(0, -24.0), 46.0 * pulse, _fireShieldAuraStrokePaint);
    }

    // Subtle remaining barrier arc around hero chest
    _fireShieldAuraStrokePaint
      ..strokeWidth = 2.6
      ..color = const Color(0xCCFDE047);
    canvas.drawArc(
      ui.Rect.fromCircle(center: const ui.Offset(0, -24.0), radius: 42.0),
      -math.pi * 0.5,
      math.pi * 2.0 * shieldFrac,
      false,
      _fireShieldAuraStrokePaint,
    );
  }

  void _renderKineticArmorBubble(ui.Canvas canvas) {
    final redFrac = maxRedEnergy > 0
        ? (redEnergy / maxRedEnergy).clamp(0.0, 1.0)
        : 0.0;
    final pulse = 1.0 + math.sin(_animTime * 10.0) * 0.04;
    final ringColor = Color.lerp(
      const Color(0xFF38BDF8),
      const Color(0xFFEF4444),
      redFrac,
    )!;

    if (sprites.isLoaded) {
      final frame = ((_animTime * 14.0).floor()) % 8;
      final src = ui.Rect.fromLTWH(frame * 51.0, 0, 51, 47);
      final w = 104.0 * pulse;
      final h = w * (47.0 / 51.0);
      _sonicSpritePaint.color = ui.Color.fromRGBO(255, 255, 255, 0.72);
      canvas.drawImageRect(
        sprites.energyShieldSheet,
        src,
        ui.Rect.fromCenter(center: const ui.Offset(0, -26.0), width: w, height: h),
        _sonicSpritePaint,
      );
    }

    _sonicAuraStrokePaint
      ..strokeWidth = 2.5 + 1.5 * redFrac
      ..color = ringColor.withValues(alpha: 0.55 + 0.40 * redFrac);
    canvas.drawCircle(const ui.Offset(0, -26.0), 46.0 * pulse, _sonicAuraStrokePaint);
  }

  void _renderOverchargeAura(ui.Canvas canvas) {
    final pulse = 0.5 + 0.5 * math.sin(_animTime * 16.0);
    _sonicAuraFillPaint.color = const Color(
      0xFFEF4444,
    ).withValues(alpha: 0.14 + 0.08 * pulse);
    canvas.drawCircle(const ui.Offset(0, -20.0), 56.0 + 6.0 * pulse, _sonicAuraFillPaint);

    _sonicAuraStrokePaint
      ..strokeWidth = 3.0
      ..color = const Color(0xFFFCA5A5).withValues(alpha: 0.85);
    canvas.drawCircle(const ui.Offset(0, -20.0), 52.0 + 4.0 * pulse, _sonicAuraStrokePaint);

    if (sprites.isLoaded) {
      final frame = ((_animTime * 16.0).floor()) % 9;
      final src = ui.Rect.fromLTWH(frame * 128.0, 0, 128, 96);
      _sonicSpritePaint.color = const ui.Color(0xBBFF6B6B);
      canvas.drawImageRect(
        sprites.electroShockSheet,
        src,
        ui.Rect.fromCenter(
          center: const ui.Offset(0, -34.0),
          width: 132.0,
          height: 99.0,
        ),
        _sonicSpritePaint,
      );
    }
  }
}
