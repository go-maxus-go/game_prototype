import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../combat/combat_controller.dart';
import '../../combat/movement_controller.dart';
import '../../config/game_config.dart';
import '../sprite_bank.dart';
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
  }) : super(position: startPos.clone()) {
    maxHp = configGetter().hero.maxHp;
    hp = maxHp;
    priority = position.y.round();

    combat.onEnterHitPhase = _handleEnterHitPhase;
    combat.onUpdateHitPhase = _checkSwingHits;
    combat.onSwingStarted = _handleSwingStarted;
  }

  final SpriteBank sprites;
  final HeroCombatController combat;
  final HeroMovementController movement;
  final GameConfig Function() configGetter;
  final RoomArena Function() arenaGetter;
  final Iterable<CombatTarget> Function() targetsGetter;
  final void Function() onHeroDied;

  late double maxHp;
  late double hp;

  double _invulnTimer = 0.0;
  double _hurtFlashTimer = 0.0;
  double _animTime = 0.0;
  double _dashGhostCooldown = 0.0;
  String _cachedComboBadge = '';
  bool _cachedComboSpecial = false;
  TextPainter? _comboBadgePainter;

  double get hitboxRadius => configGetter().hero.hitboxRadius;

  void syncHeroStatsFromConfig() {
    final newMax = configGetter().hero.maxHp;
    final wasFull = hp >= maxHp - 0.01;
    maxHp = newMax;
    if (wasFull || hp > maxHp) {
      hp = maxHp;
    }
  }

  void restoreFullHp() {
    maxHp = configGetter().hero.maxHp;
    hp = maxHp;
    _invulnTimer = 0.5;
    _hurtFlashTimer = 0.0;
  }

  void takeDamage(double amount) {
    if (amount <= 0 || _invulnTimer > 0) return;
    hp = math.max(0.0, hp - amount);
    _invulnTimer = configGetter().hero.invulnerabilitySeconds;
    _hurtFlashTimer = 0.18;

    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -76),
        text: '-${amount.toStringAsFixed(0)}',
        color: const Color(0xFFF87171),
        fontSize: 16.0,
      ),
    );

    if (hp <= 0) {
      onHeroDied();
    }
  }

  void _handleSwingStarted(ActiveSwingSpec swing) {
    movement.cancelDashAndRun();
    movement.facing = swing.direction;
    _dashGhostCooldown = 0.0;
    if (swing.isSpecialThirdHit) {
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

  bool _handleEnterHitPhase(ActiveSwingSpec swing) {
    // Spawn signature 3rd-combo special shockwave right as Hit begins!
    if (swing.isSpecialThirdHit) {
      final style = switch (swing.weapon) {
        WeaponType.sword => ShockwaveStyle.swordWhirlwind,
        WeaponType.hammer => ShockwaveStyle.hammerSlam,
        WeaponType.spear => ShockwaveStyle.spearPierce,
      };
      parent?.add(
        SpecialAttackVfx(
          origin: position.clone(),
          radius: swing.range,
          style: style,
          angleRadians: swing.direction.angleRadians,
        ),
      );
    }
    return _checkSwingHits(swing);
  }

  bool _checkSwingHits(ActiveSwingSpec swing) {
    var dealtAny = false;
    final halfAngleRad = (swing.angleDegrees * 0.5) * (math.pi / 180.0);
    final facingAngle = swing.direction.angleRadians;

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

      final kbDir = dist > 0.01 ? (delta / dist) : swing.direction.unitVector;
      target.receiveAttackHit(
        swingId: swing.swingId,
        damage: swing.damage,
        stunSeconds: swing.stunDurationSeconds,
        knockbackVector: kbDir * swing.knockbackDistance,
        isSpecial: swing.isSpecialThirdHit,
      );
      dealtAny = true;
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

  void stepHero(double dt, {required Direction8? heldWasd}) {
    if (_invulnTimer > 0) {
      _invulnTimer = math.max(0.0, _invulnTimer - dt);
    }
    if (_hurtFlashTimer > 0) {
      _hurtFlashTimer = math.max(0.0, _hurtFlashTimer - dt);
    }

    combat.update(dt, heldWasd: heldWasd);

    final arena = arenaGetter();

    if (combat.canWalkNormally) {
      final moveDelta = movement.update(dt, movementLocked: false);
      if (movement.state != MovementState.idle) {
        combat.facing = movement.facing;
      }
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
      // Locked normal WASD walking/dashing; only attack-dash velocity applies during Back + Forward swing!
      movement.update(dt, movementLocked: true);
      movement.facing = combat.facing;
      final dashVel = combat.currentDashVelocity;
      if (dashVel.length2 > 1.0) {
        _dashGhostCooldown -= dt;
        if (_dashGhostCooldown <= 0) {
          _dashGhostCooldown = 0.045;
          _spawnAttackDashGhost();
        }
        final desired = position + dashVel * dt;
        position.setFrom(arena.resolveMovement(desired, hitboxRadius));
      }
    }

    _animTime += dt;
    final newP = position.y.round();
    if (priority != newP) priority = newP;
  }

  void _spawnMovementDashGhost() {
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
    final swing = combat.activeSwing;
    if (swing == null) return;
    final sheetEnum = sprites.attackSheetFor(
      weapon: swing.weapon,
      kind: swing.kind,
      isSpecialThirdHit: swing.isSpecialThirdHit,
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

  static Color _weaponThemeColor(WeaponType w) {
    switch (w) {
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
    final weaponColor = _weaponThemeColor(combat.activeWeapon);

    // Subtle weapon-colored aura ring at hero's feet (brightens while sprinting/dashing)
    final ringColor = movement.isMovementDashing
        ? const Color(0xFF93C5FD)
        : (movement.isRunning ? const Color(0xFF67E8F9) : weaponColor);
    final ringAlpha = movement.isMovementDashing
        ? 0.80
        : (movement.isRunning ? 0.72 : 0.45);
    canvas.drawOval(
      ui.Rect.fromCenter(center: ui.Offset.zero, width: 44, height: 30),
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = movement.isRunning || movement.isMovementDashing
            ? 2.6
            : 2.0
        ..color = ringColor.withValues(alpha: ringAlpha),
    );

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
    // Body feet in the 128x128 Knight spritesheet sit around (64, 76), so offset (-74, -89) on 148x148
    const drawW = 148.0;
    const drawH = 148.0;
    final dst = ui.Rect.fromLTWH(-drawW * 0.5, -drawH * 0.60, drawW, drawH);

    final spritePaint = ui.Paint()..filterQuality = ui.FilterQuality.low;
    if (_hurtFlashTimer > 0) {
      spritePaint.colorFilter = const ui.ColorFilter.mode(
        Color(0xAAEF4444),
        ui.BlendMode.srcATop,
      );
    } else if (combat.isComboEligibleInHitWindow) {
      // Subtle golden highlight right during an active combo-eligible Hit window!
      spritePaint.colorFilter = const ui.ColorFilter.mode(
        Color(0x44FDE047),
        ui.BlendMode.srcATop,
      );
    }
    canvas.drawImageRect(sheetImg, src, dst, spritePaint);

    // Compact overhead combo badge when chaining combos!
    if (combat.comboCount > 0) {
      final isSpecialNow = combat.activeSwing?.isSpecialThirdHit ?? false;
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
              fontWeight: FontWeight.w800,
              shadows: const [
                Shadow(
                  color: Color(0xEE000000),
                  offset: Offset(1, 1),
                  blurRadius: 3,
                ),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
      }
      final tp = _comboBadgePainter!;
      tp.paint(canvas, Offset(-tp.width * 0.5, -82));
    }
  }

  void _renderAttackZoneAndWeaponArc(ui.Canvas canvas, ActiveSwingSpec swing) {
    final phase = combat.phase;
    final p = combat.phaseProgress;
    final baseColor = _weaponThemeColor(swing.weapon);
    final isStrong = swing.kind == AttackKind.strong;

    // Ground hitbox cone / circle indicator
    double fillAlpha = 0.08;
    double borderAlpha = 0.28;
    Color borderColor = baseColor;

    switch (phase) {
      case AttackPhase.idle:
        return;
      case AttackPhase.backSwing:
        fillAlpha = 0.06 + 0.06 * p;
        borderAlpha = 0.25 + 0.15 * p;
      case AttackPhase.forwardSwing:
        fillAlpha = 0.14 + 0.12 * p;
        borderAlpha = 0.45 + 0.25 * p;
      case AttackPhase.hit:
        fillAlpha = 0.28;
        borderAlpha = 0.90;
        if (combat.isComboEligibleInHitWindow) {
          borderColor = const Color(0xFFFDE047); // Gold = PRESS J/K TO COMBO!
        }
      case AttackPhase.returnPhase:
        fillAlpha = 0.10 * (1.0 - p);
        borderAlpha = 0.25 * (1.0 - p);
    }

    final rect = ui.Rect.fromCircle(
      center: ui.Offset.zero,
      radius: swing.range,
    );
    final fillPaint = ui.Paint()
      ..style = ui.PaintingStyle.fill
      ..color = baseColor.withValues(alpha: fillAlpha);
    final strokePaint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = phase == AttackPhase.hit ? 2.6 : 1.5
      ..color = borderColor.withValues(alpha: borderAlpha);

    if (swing.is360Spin || swing.angleDegrees >= 359.5) {
      canvas.drawCircle(ui.Offset.zero, swing.range, fillPaint);
      canvas.drawCircle(ui.Offset.zero, swing.range, strokePaint);
    } else {
      final sweepRad = swing.angleDegrees * (math.pi / 180.0);
      final startRad = swing.direction.angleRadians - sweepRad * 0.5;
      canvas.drawArc(rect, startRad, sweepRad, true, fillPaint);
      canvas.drawArc(rect, startRad, sweepRad, true, strokePaint);
    }

    // Distinct weapon swing visual per weapon & attack type (Fast vs Strong)
    if (phase == AttackPhase.forwardSwing || phase == AttackPhase.hit) {
      final swingT = phase == AttackPhase.forwardSwing
          ? p * 0.7
          : (0.7 + p * 0.3);
      _renderWeaponSpecificOverlay(canvas, swing, swingT, isStrong);
    } else if (phase == AttackPhase.backSwing) {
      // Windup glint behind/beside hero
      final glintAngle = swing.direction.angleRadians - math.pi * 0.65;
      final glintPos = ui.Offset(
        math.cos(glintAngle) * 28.0,
        math.sin(glintAngle) * 28.0 - 24.0,
      );
      canvas.drawCircle(
        glintPos,
        (isStrong ? 7.0 : 4.5) * p,
        ui.Paint()..color = baseColor.withValues(alpha: 0.7 * p),
      );
    }
  }

  void _renderWeaponSpecificOverlay(
    ui.Canvas canvas,
    ActiveSwingSpec swing,
    double t,
    bool isStrong,
  ) {
    final dirRad = swing.direction.angleRadians;
    canvas.save();
    canvas.translate(0, -22); // Weapon chest height

    switch (swing.weapon) {
      case WeaponType.sword:
        final sweep =
            (swing.is360Spin ? 360.0 : swing.angleDegrees) * (math.pi / 180.0);
        final start = swing.is360Spin
            ? (dirRad + t * math.pi * 1.4)
            : (dirRad - sweep * 0.5);
        final curSweep = swing.is360Spin
            ? math.pi * 1.35
            : sweep * (0.35 + 0.65 * t);
        final arcColor = isStrong
            ? const Color(0xFFF43F5E)
            : const Color(0xFF38BDF8);
        final bladePaint = ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeCap = ui.StrokeCap.round
          ..strokeWidth = isStrong ? 9.0 : 5.5
          ..color = arcColor.withValues(alpha: 0.78);
        canvas.drawArc(
          ui.Rect.fromCircle(
            center: ui.Offset.zero,
            radius: swing.range * 0.85,
          ),
          start,
          curSweep,
          false,
          bladePaint,
        );
        if (isStrong) {
          // Twin inner heavy cleave arc for Strong attack
          canvas.drawArc(
            ui.Rect.fromCircle(
              center: ui.Offset.zero,
              radius: swing.range * 0.68,
            ),
            start + 0.08,
            curSweep * 0.9,
            false,
            ui.Paint()
              ..style = ui.PaintingStyle.stroke
              ..strokeWidth = 3.5
              ..color = const Color(0xFFFDE047).withValues(alpha: 0.85),
          );
        }

      case WeaponType.hammer:
        final sweep = swing.angleDegrees * (math.pi / 180.0);
        final headAngle = dirRad - sweep * 0.45 + sweep * 0.9 * t;
        final reach = swing.range * (isStrong ? 0.88 : 0.78);
        final hx = math.cos(headAngle) * reach;
        final hy = math.sin(headAngle) * reach;
        // Heavy shaft
        canvas.drawLine(
          ui.Offset.zero,
          ui.Offset(hx, hy),
          ui.Paint()
            ..strokeWidth = 4.0
            ..color = const Color(0xFFD97706),
        );
        // Warhammer head block
        canvas.save();
        canvas.translate(hx, hy);
        canvas.rotate(headAngle);
        final headRect = ui.Rect.fromCenter(
          center: ui.Offset.zero,
          width: isStrong ? 18 : 14,
          height: isStrong ? 30 : 22,
        );
        canvas.drawRRect(
          ui.RRect.fromRectAndRadius(headRect, const ui.Radius.circular(3)),
          ui.Paint()
            ..color = isStrong
                ? const Color(0xFFFB923C)
                : const Color(0xFFFBBF24),
        );
        canvas.restore();

      case WeaponType.spear:
        canvas.rotate(dirRad);
        final thrustFrac = 0.45 + 0.55 * math.sin(t * math.pi * 0.5);
        final tipX = swing.range * thrustFrac;
        // Spear shaft
        canvas.drawLine(
          const ui.Offset(-14, 0),
          ui.Offset(tipX - 14, 0),
          ui.Paint()
            ..strokeWidth = isStrong ? 4.5 : 3.0
            ..color = const Color(0xFFA7F3D0),
        );
        // Gleaming spearhead diamond
        final tipPath = ui.Path()
          ..moveTo(tipX + 6, 0)
          ..lineTo(tipX - 16, isStrong ? -9 : -6)
          ..lineTo(tipX - 10, 0)
          ..lineTo(tipX - 16, isStrong ? 9 : 6)
          ..close();
        canvas.drawPath(
          tipPath,
          ui.Paint()
            ..color = isStrong
                ? const Color(0xFFFDE047)
                : const Color(0xFF34D399),
        );
    }

    canvas.restore();
  }
}
