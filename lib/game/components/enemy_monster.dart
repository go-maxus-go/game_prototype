import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';

import '../../config/game_config.dart';
import '../sprite_bank.dart';
import 'damage_target.dart';
import 'projectile_component.dart';
import 'room_arena.dart';
import 'vfx_components.dart';

enum MonsterArchetype { melee, ranged }

enum _MonsterState { chasing, windup, striking, cooldown }

class EnemyMonster extends CombatTarget {
  EnemyMonster({
    required this.archetype,
    required Vector2 spawnPos,
    required this.sprites,
    required this.arena,
    required this.visibleRectGetter,
    required this.configGetter,
    required this.cameraWidthGetter,
    required this.heroPosGetter,
    required this.heroRadiusGetter,
    required this.siblingsGetter,
    required this.onDamageHero,
    required this.onKilled,
    required this.hpMultiplier,
    required this.damageMultiplier,
    required this.speedMultiplier,
    required this.tierNumber,
  }) : super(
         position: spawnPos.clone(),
         bodyRadius: archetype == MonsterArchetype.melee ? 24.0 : 20.0,
       ) {
    _maxHp = _computeBaseMaxHp() * hpMultiplier;
    _hp = _maxHp;
    priority = position.y.round();
  }

  static const double _strikeDurationSeconds = 0.26;

  final MonsterArchetype archetype;
  final SpriteBank sprites;
  final RoomArena arena;
  final ui.Rect Function() visibleRectGetter;
  final GameConfig Function() configGetter;
  final double Function() cameraWidthGetter;
  final Vector2 Function() heroPosGetter;
  final double Function() heroRadiusGetter;
  final Iterable<EnemyMonster> Function() siblingsGetter;
  final void Function(double damage) onDamageHero;
  final void Function(EnemyMonster monster) onKilled;

  final double hpMultiplier;
  final double damageMultiplier;
  final double speedMultiplier;
  final int tierNumber;

  late double _maxHp;
  late double _hp;
  bool _dead = false;

  _MonsterState _state = _MonsterState.chasing;
  double _stateTimer = 0.0;
  double _stunTimer = 0.0;
  double _hitFlashTimer = 0.0;
  double _animClock = 0.0;
  bool _facingLeft = false;
  double _attackAngle = 0.0;

  Vector2 _knockbackVelocity = Vector2.zero();

  // Cached Paints — avoid allocating ui.Paint/ColorFilter every frame for every monster
  static final ui.Paint _shadowPaint = ui.Paint()
    ..color = const ui.Color(0x55000000);
  static final ui.Paint _baseSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;
  static final ui.Paint _hitFlashSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      ui.Color(0xCCFFFFFF),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _stunSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      ui.Color(0x66FACC15),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _windupSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      ui.Color(0x38EF4444),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _starPaint = ui.Paint()
    ..color = const ui.Color(0xFFFDE047);
  static final ui.Paint _hpBgPaint = ui.Paint()
    ..color = const ui.Color(0xCC0F172A);
  static final ui.Paint _meleeHpPaint = ui.Paint()
    ..color = const ui.Color(0xFFEF4444);
  static final ui.Paint _rangedHpPaint = ui.Paint()
    ..color = const ui.Color(0xFFD946EF);
  static final ui.Paint _windupRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.5;
  static final ui.Paint _meleeSlashArcPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeCap = ui.StrokeCap.round;

  @override
  bool get isTargetAlive => !_dead && _hp > 0;

  void _syncPriority() {
    final p = position.y.round();
    if (priority != p) priority = p;
  }

  double _computeBaseMaxHp() {
    final cfg = configGetter().battleRoom;
    return archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.maxHp
        : cfg.rangedMonster.maxHp;
  }

  double get _effectiveDamage {
    final cfg = configGetter().battleRoom;
    final base = archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.damage
        : cfg.rangedMonster.damage;
    return base * damageMultiplier;
  }

  double get _effectiveMoveSpeed {
    final cfg = configGetter().battleRoom;
    final base = archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.moveSpeed
        : cfg.rangedMonster.moveSpeed;
    return base * speedMultiplier;
  }

  double get _effectiveAttackRange {
    final cfg = configGetter().battleRoom;
    if (archetype == MonsterArchetype.melee) {
      return cfg.meleeMonster.attackRange;
    }
    final camW = math.max(640.0, cameraWidthGetter());
    return camW * cfg.rangedMonster.attackRangeScreenFraction;
  }

  double get _windupDuration {
    final cfg = configGetter().battleRoom;
    final raw = archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.attackWindupSeconds
        : cfg.rangedMonster.attackWindupSeconds;
    return math.max(0.05, raw);
  }

  double get _cooldownDuration {
    final cfg = configGetter().battleRoom;
    return archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.attackCooldownSeconds
        : cfg.rangedMonster.attackCooldownSeconds;
  }

  @override
  void receiveAttackHit({
    required int swingId,
    required double damage,
    required double stunSeconds,
    required Vector2 knockbackVector,
    required bool isSpecial,
  }) {
    if (_dead) return;
    markHitBySwing(swingId);
    _hp -= damage;
    _hitFlashTimer = 0.14;

    if (stunSeconds > 0) {
      _stunTimer = math.max(_stunTimer, stunSeconds);
      _state = _MonsterState.chasing;
      _stateTimer = 0.0;
    }

    if (knockbackVector.length2 > 1.0) {
      _knockbackVelocity = knockbackVector * 7.5;
    }

    final parentWorld = parent;
    if (parentWorld != null) {
      parentWorld.add(
        SpriteSheetBurstVfx(
          sheet: sprites.hitSparkSheet,
          frameCount: 7,
          frameWidth: 32,
          frameHeight: 32,
          worldPos: position + Vector2(0, -28),
          renderSize: Vector2.all(isSpecial ? 64 : 46),
        ),
      );
      parentWorld.add(
        FloatingTextComponent(
          worldPos: position + Vector2((swingId % 3 - 1) * 10.0, -64),
          text: '-${damage.toStringAsFixed(0)}',
          color: isSpecial
              ? const ui.Color(0xFFFDE047)
              : const ui.Color(0xFFF8FAFC),
          fontSize: isSpecial ? 18.0 : 14.5,
        ),
      );
      if (stunSeconds > 0 && _hp > 0) {
        parentWorld.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -84),
            text: 'STUN!',
            color: const ui.Color(0xFFFBBF24),
            fontSize: 13.0,
          ),
        );
      }
    }

    if (_hp <= 0) {
      _die();
    }
  }

  void _die() {
    if (_dead) return;
    _dead = true;
    parent?.add(
      SpriteSheetBurstVfx(
        sheet: sprites.explosionSheet,
        frameCount: 8,
        frameWidth: 48,
        frameHeight: 48,
        worldPos: position + Vector2(0, -24),
        renderSize: Vector2.all(84),
        duration: 0.42,
      ),
    );
    onKilled(this);
    removeFromParent();
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_dead) return;

    if (_hitFlashTimer > 0) {
      _hitFlashTimer = math.max(0.0, _hitFlashTimer - dt);
    }

    if (_knockbackVelocity.length2 > 4.0) {
      final desired = Vector2(
        position.x + _knockbackVelocity.x * dt,
        position.y + _knockbackVelocity.y * dt,
      );
      position.setFrom(arena.resolveMovement(desired, bodyRadius));
      _knockbackVelocity.scale(math.pow(0.0004, dt).toDouble());
      _syncPriority();
    } else {
      _knockbackVelocity.setZero();
    }

    if (_stunTimer > 0) {
      _stunTimer = math.max(0.0, _stunTimer - dt);
      return;
    }

    _animClock += dt;

    final heroPos = heroPosGetter();
    final toHeroX = heroPos.x - position.x;
    final toHeroY = heroPos.y - position.y;
    final distToHero = math.sqrt(toHeroX * toHeroX + toHeroY * toHeroY);
    if (_state != _MonsterState.striking && toHeroX.abs() > 2.0) {
      _facingLeft = toHeroX < 0;
    }

    final atkRange = _effectiveAttackRange;

    switch (_state) {
      case _MonsterState.chasing:
        if (distToHero <= atkRange) {
          _state = _MonsterState.windup;
          _stateTimer = _windupDuration;
          _attackAngle = math.atan2(toHeroY, toHeroX);
        } else {
          _moveTowardHero(toHeroX, toHeroY, distToHero, dt);
        }

      case _MonsterState.windup:
        _attackAngle = math.atan2(toHeroY, toHeroX);
        _stateTimer -= dt;
        if (_stateTimer <= 0) {
          _executeAttack(heroPos, distToHero);
          if (archetype == MonsterArchetype.melee) {
            _state = _MonsterState.striking;
            _stateTimer = _strikeDurationSeconds;
          } else {
            _state = _MonsterState.cooldown;
            _stateTimer = _cooldownDuration;
          }
        }

      case _MonsterState.striking:
        _stateTimer -= dt;
        if (_stateTimer <= 0) {
          _state = _MonsterState.cooldown;
          _stateTimer = math.max(
            0.15,
            _cooldownDuration - _strikeDurationSeconds,
          );
        }

      case _MonsterState.cooldown:
        _stateTimer -= dt;
        if (archetype == MonsterArchetype.ranged &&
            distToHero < atkRange * 0.45) {
          final inv = distToHero > 0.01 ? 1.0 / distToHero : 0.0;
          final awayX = distToHero > 0.01 ? -toHeroX * inv : 1.0;
          final awayY = distToHero > 0.01 ? -toHeroY * inv : 0.0;
          final step = _effectiveMoveSpeed * 0.45 * dt;
          final desired = Vector2(
            position.x + awayX * step,
            position.y + awayY * step,
          );
          position.setFrom(arena.resolveMovement(desired, bodyRadius));
          _syncPriority();
        }
        if (_stateTimer <= 0) {
          _state = _MonsterState.chasing;
        }
    }
  }

  void _moveTowardHero(
    double toHeroX,
    double toHeroY,
    double distToHero,
    double dt,
  ) {
    if (distToHero < 0.001) return;
    final seekX = toHeroX / distToHero;
    final seekY = toHeroY / distToHero;

    // Zero-allocation scalar separation steering
    double sepX = 0.0;
    double sepY = 0.0;
    final px = position.x;
    final py = position.y;
    for (final other in siblingsGetter()) {
      if (identical(other, this) || !other.isTargetAlive) continue;
      final dx = px - other.position.x;
      final dy = py - other.position.y;
      final minSep = bodyRadius + other.bodyRadius + 10.0;
      final d2 = dx * dx + dy * dy;
      if (d2 > 0.01 && d2 < minSep * minSep) {
        final d = math.sqrt(d2);
        final w = (minSep - d) / (minSep * d);
        sepX += dx * w;
        sepY += dy * w;
      }
    }

    var steerX = seekX + sepX * 1.15;
    var steerY = seekY + sepY * 1.15;
    final steerLenSq = steerX * steerX + steerY * steerY;
    if (steerLenSq > 0.0001) {
      final inv = 1.0 / math.sqrt(steerLenSq);
      steerX *= inv;
      steerY *= inv;
    }

    final step = _effectiveMoveSpeed * dt;
    final desired = Vector2(px + steerX * step, py + steerY * step);
    position.setFrom(arena.resolveMovement(desired, bodyRadius));
    _syncPriority();
  }

  void _executeAttack(Vector2 heroPos, double distToHero) {
    if (archetype == MonsterArchetype.melee) {
      final reach = _effectiveAttackRange + heroRadiusGetter() + 14.0;
      if (distToHero <= reach) {
        onDamageHero(_effectiveDamage);
        parent?.add(
          SpriteSheetBurstVfx(
            sheet: sprites.hitSparkSheet,
            frameCount: 7,
            frameWidth: 32,
            frameHeight: 32,
            worldPos: heroPos + Vector2(0, -24),
            renderSize: Vector2.all(52),
            tint: const ui.Color(0xFFEF4444),
          ),
        );
      }
    } else {
      final rCfg = configGetter().battleRoom.rangedMonster;
      final dir = heroPos - position;
      if (dir.length2 < 0.001) dir.setValues(1, 0);
      parent?.add(
        EnemyProjectile(
          origin: position.clone(),
          direction: dir,
          speed: rCfg.projectileSpeed,
          damage: _effectiveDamage,
          radius: rCfg.projectileRadius,
          sprites: sprites,
          arena: arena,
          heroPosGetter: heroPosGetter,
          heroRadiusGetter: heroRadiusGetter,
          onHitHero: onDamageHero,
        ),
      );
    }
  }

  @override
  void render(ui.Canvas canvas) {
    // Viewport culling: skip drawing monsters well outside camera view!
    final vis = visibleRectGetter();
    const pad = 160.0;
    if (position.x < vis.left - pad ||
        position.x > vis.right + pad ||
        position.y < vis.top - pad ||
        position.y > vis.bottom + pad) {
      return;
    }

    // Ground shadow ellipse
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: const ui.Offset(0, 3),
        width: bodyRadius * 2.0,
        height: bodyRadius * 1.15,
      ),
      _shadowPaint,
    );

    // Attack windup ground telegraph
    if (_state == _MonsterState.windup) {
      final p = (1.0 - (_stateTimer / _windupDuration)).clamp(0.0, 1.0);
      final teleColor = archetype == MonsterArchetype.melee
          ? const ui.Color(0xFFEF4444)
          : const ui.Color(0xFFD946EF);
      _windupRingPaint.color = teleColor.withValues(alpha: 0.45 + 0.5 * p);
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset.zero,
          width: bodyRadius * (2.1 + p * 0.8),
          height: bodyRadius * (1.5 + p * 0.55),
        ),
        _windupRingPaint,
      );
    }

    // Melee strike cleave arc VFX right during impact frames
    if (archetype == MonsterArchetype.melee &&
        _state == _MonsterState.striking) {
      final t = (1.0 - (_stateTimer / _strikeDurationSeconds)).clamp(0.0, 1.0);
      final fade = (1.0 - t).clamp(0.0, 1.0);
      _meleeSlashArcPaint
        ..strokeWidth = 7.0 * fade + 2.0
        ..color = const ui.Color(0xFFEF4444).withValues(alpha: 0.85 * fade);
      final arcRadius = _effectiveAttackRange * 0.92;
      canvas.drawArc(
        ui.Rect.fromCircle(center: const ui.Offset(0, -18), radius: arcRadius),
        _attackAngle - 0.85,
        1.7,
        false,
        _meleeSlashArcPaint,
      );
    }

    final ui.Paint spritePaint;
    if (_hitFlashTimer > 0) {
      spritePaint = _hitFlashSpritePaint;
    } else if (_stunTimer > 0) {
      spritePaint = _stunSpritePaint;
    } else if (_state == _MonsterState.windup) {
      spritePaint = _windupSpritePaint;
    } else {
      spritePaint = _baseSpritePaint;
    }

    if (archetype == MonsterArchetype.melee) {
      _renderMeleeOgre(canvas, spritePaint);
    } else {
      _renderRangedWitch(canvas, spritePaint);
    }

    if (_stunTimer > 0) {
      for (var i = 0; i < 3; i++) {
        final a = _animClock * 8.0 + _stunTimer * 7.0 + i * (2 * math.pi / 3);
        canvas.drawCircle(
          ui.Offset(math.cos(a) * 18.0, -96.0 + math.sin(a) * 6.0),
          3.5,
          _starPaint,
        );
      }
    }

    // Overhead HP bar
    final barTop = archetype == MonsterArchetype.melee ? -96.0 : -92.0;
    const barW = 52.0;
    const barH = 6.0;
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(-barW * 0.5, barTop, barW, barH),
        const ui.Radius.circular(2.5),
      ),
      _hpBgPaint,
    );
    final hpRatio = (_hp / _maxHp).clamp(0.0, 1.0);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(
          -barW * 0.5 + 1,
          barTop + 1,
          (barW - 2) * hpRatio,
          barH - 2,
        ),
        const ui.Radius.circular(1.5),
      ),
      archetype == MonsterArchetype.melee ? _meleeHpPaint : _rangedHpPaint,
    );
  }

  void _renderMeleeOgre(ui.Canvas canvas, ui.Paint spritePaint) {
    // Ogre sprites face LEFT natively (club swings toward -X).
    // Flip horizontally when facing RIGHT toward the hero!
    final ui.Image sheet;
    final int frame;
    double lungeOffset = 0.0;

    switch (_state) {
      case _MonsterState.chasing:
        sheet = sprites.ogreWalkSheet;
        frame = ((_animClock * 9.0).floor()) % 6;
      case _MonsterState.windup:
        // Frames 0..3: raise giant spiked club overhead
        sheet = sprites.ogreAttackSheet;
        final p = (1.0 - (_stateTimer / _windupDuration)).clamp(0.0, 0.999);
        frame = (p * 4.0).floor().clamp(0, 3);
        lungeOffset = -4.0 * p; // Slight coil back before slam
      case _MonsterState.striking:
        // Frames 4..6: heavy overhead club smash arc + follow-through!
        sheet = sprites.ogreAttackSheet;
        final t = (1.0 - (_stateTimer / _strikeDurationSeconds)).clamp(
          0.0,
          0.999,
        );
        frame = 4 + (t * 3.0).floor().clamp(0, 2);
        lungeOffset = 10.0 * (1.0 - t); // Forward lunge on smash!
      case _MonsterState.cooldown:
        sheet = sprites.ogreIdleSheet;
        frame = ((_animClock * 6.0).floor()) % 4;
    }

    canvas.save();
    if (!_facingLeft) {
      canvas.scale(-1.0, 1.0);
    }
    // In local space, -X is forward (direction of club swing)
    final src = ui.Rect.fromLTWH(frame * 144.0, 0, 144, 80);
    const drawW = 208.0;
    const drawH = 116.0;
    final dst = ui.Rect.fromLTWH(
      -drawW * 0.5 - lungeOffset,
      -drawH + 10.0,
      drawW,
      drawH,
    );
    canvas.drawImageRect(sheet, src, dst, spritePaint);
    canvas.restore();
  }

  void _renderRangedWitch(ui.Canvas canvas, ui.Paint spritePaint) {
    canvas.save();
    if (_facingLeft) {
      canvas.scale(-1.0, 1.0);
    }
    final frame = ((_animClock * 7.5).floor()) % 5;
    final src = ui.Rect.fromLTWH(frame * 55.0, 0, 55, 93);
    const drawW = 58.0;
    const drawH = 98.0;
    final hover = math.sin(_animClock * 4.5) * 3.5;
    final dst = ui.Rect.fromLTWH(
      -drawW * 0.5,
      -drawH + 10.0 + hover,
      drawW,
      drawH,
    );
    canvas.drawImageRect(sprites.witchSheet, src, dst, spritePaint);
    canvas.restore();
  }
}
