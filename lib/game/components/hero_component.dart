import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../audio/combat_audio.dart';
import '../../combat/combat_controller.dart';
import '../../combat/movement_controller.dart';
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

  // Fire Shield (Ability U) state
  double fireShieldRemaining = 0.0;
  double fireShieldMax = 0.0;
  double fireShieldDurationRemaining = 0.0;
  double fireShieldDurationMax = 0.0;

  bool get isFireShieldActive =>
      fireShieldRemaining > 0.0 && fireShieldDurationRemaining > 0.0;
  bool get isFullEnergy => energy >= maxEnergy - 0.01;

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
  }

  bool get isFullHp => hp >= maxHp - 0.01;

  void restoreFullHp() {
    maxHp = configGetter().hero.maxHp;
    hp = maxHp;
    maxEnergy = configGetter().abilities.maxEnergy;
    energy = maxEnergy;
    clearFireShield();
    _invulnTimer = 0.5;
    _hurtFlashTimer = 0.0;
    _healFlashTimer = 0.0;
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
    double? energyRegenOverridePerSecond,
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
    // Passive energy regeneration (+1/s normally, or +50/s inside Training Room Energy Circle)
    final effectiveRegen = energyRegenOverridePerSecond != null
        ? math.max(cfg.abilities.energyRegenPerSecond, energyRegenOverridePerSecond)
        : cfg.abilities.energyRegenPerSecond;
    if (energy < maxEnergy && effectiveRegen > 0) {
      energy = math.min(maxEnergy, energy + effectiveRegen * dt);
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

    if (combat.canWalkNormally) {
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

    // Subtle weapon-colored aura ring at hero's feet (brightens while sprinting/dashing)
    final ringColor = movement.isMovementDashing
        ? const Color(0xFF93C5FD)
        : (movement.isRunning ? const Color(0xFF67E8F9) : weaponColor);
    final ringAlpha = movement.isMovementDashing
        ? 0.80
        : (movement.isRunning ? 0.72 : 0.45);
    _ringPaint
      ..strokeWidth = movement.isRunning || movement.isMovementDashing
          ? 2.6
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
        : movement.facingAngleRadians;
    final mode = movement.mode;
    final isSteeredMode = mode != HeroMovementMode.instant8Way;

    // Show live steering arc + desired WASD target marker in Smooth Turn & Momentum Drift
    if (!combat.isAttacking) {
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
}
