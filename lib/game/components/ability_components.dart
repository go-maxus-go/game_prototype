import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/animation.dart';

import '../sprite_bank.dart';
import 'damage_target.dart';

enum ChakramPhase { outbound, hovering, returning }

/// Spinning blazing Fire Chakram (F1 Ability U).
///
/// Flies outbound at 2x hero run speed up to 1 screen length, then returns to the
/// hero. Pressing U while outbound stops it in place for 5s; pressing U while
/// hovering immediately recalls it. Cannot be thrown again until it returns.
/// Deals continuous % of target max-HP damage per second (doubled against enemies
/// caught by Fire Ensnare) in all phases and passes through arena obstacles.
class FireChakramComponent extends PositionComponent {
  FireChakramComponent({
    required Vector2 origin,
    required this.directionAngle,
    required this.speed,
    required this.radius,
    required this.maxDistance,
    required this.damageMaxHpPercentPerSecond,
    required this.ensnaredDamageMaxHpPercentPerSecond,
    required this.hoverDurationSeconds,
    required this.sprites,
    required this.heroPosGetter,
    required this.heroRadiusGetter,
    required this.targetsGetter,
    required this.onFinished,
  }) : super(position: origin.clone(), priority: 86000);

  final double directionAngle;
  final double speed;
  final double radius;
  final double maxDistance;
  final double damageMaxHpPercentPerSecond;
  final double ensnaredDamageMaxHpPercentPerSecond;
  final double hoverDurationSeconds;
  final SpriteBank sprites;
  final Vector2 Function() heroPosGetter;
  final double Function() heroRadiusGetter;
  final Iterable<CombatTarget> Function() targetsGetter;
  final void Function(FireChakramComponent chakram) onFinished;

  ChakramPhase _phase = ChakramPhase.outbound;
  ChakramPhase get phase => _phase;

  double _traveledDistance = 0.0;
  double get traveledDistance => _traveledDistance;

  double _hoverRemaining = 0.0;
  double get hoverRemaining => _hoverRemaining;

  double _spinAngle = 0.0;
  double _animTime = 0.0;
  bool _finished = false;
  final List<Vector2> _trail = <Vector2>[];
  double _trailAccum = 0.0;

  static final ui.Paint _spritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.low;
  static final ui.Paint _outerGlowPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 3.0;
  static final ui.Paint _coreFillPaint = ui.Paint()
    ..style = ui.PaintingStyle.fill;
  static final ui.Paint _bladePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = ui.StrokeCap.round;
  static final ui.Paint _trailPaint = ui.Paint()
    ..style = ui.PaintingStyle.fill;

  /// 2nd press while flying outbound: stops in place for [hoverDurationSeconds].
  void stopAndHover() {
    if (_phase != ChakramPhase.outbound || _finished) return;
    _phase = ChakramPhase.hovering;
    _hoverRemaining = hoverDurationSeconds;
    _trail.clear();
  }

  /// 3rd press while hovering: immediately flies back to the hero.
  void startReturn() {
    if (_phase == ChakramPhase.returning || _finished) return;
    _phase = ChakramPhase.returning;
    _hoverRemaining = 0.0;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_finished) return;

    _animTime += dt;
    final spinRate = _phase == ChakramPhase.hovering ? 16.0 : 12.0;
    _spinAngle += spinRate * dt;

    switch (_phase) {
      case ChakramPhase.outbound:
        final step = speed * dt;
        final remaining = math.max(0.0, maxDistance - _traveledDistance);
        final move = math.min(step, remaining);
        position.x += math.cos(directionAngle) * move;
        position.y += math.sin(directionAngle) * move;
        _traveledDistance += move;
        if (_traveledDistance >= maxDistance - 1e-3) {
          _phase = ChakramPhase.returning;
        }

      case ChakramPhase.hovering:
        _hoverRemaining = math.max(0.0, _hoverRemaining - dt);
        if (_hoverRemaining <= 0.0) {
          _phase = ChakramPhase.returning;
        }

      case ChakramPhase.returning:
        final heroPos = heroPosGetter();
        final dx = heroPos.x - position.x;
        final dy = heroPos.y - position.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        final catchDist = heroRadiusGetter() + 18.0;
        final step = speed * dt;
        if (dist <= catchDist || dist <= step) {
          position.setFrom(heroPos);
          _dealOverlapDamage(dt);
          _complete();
          return;
        }
        position.x += (dx / dist) * step;
        position.y += (dy / dist) * step;
    }

    // Record ember trail while moving
    if (_phase != ChakramPhase.hovering) {
      _trailAccum += dt;
      if (_trailAccum >= 0.025) {
        _trailAccum = 0.0;
        _trail.add(position.clone());
        if (_trail.length > 8) {
          _trail.removeAt(0);
        }
      }
    }

    _dealOverlapDamage(dt);
  }

  void _dealOverlapDamage(double dt) {
    if (dt <= 0) return;
    for (final target in targetsGetter()) {
      if (!target.isTargetAlive) continue;
      final hitRange = radius + target.bodyRadius;
      if (position.distanceToSquared(target.position) <= hitRange * hitRange) {
        final pct = target.isFireChained
            ? ensnaredDamageMaxHpPercentPerSecond
            : damageMaxHpPercentPerSecond;
        if (pct > 0.0 && target.maxHp > 0.0) {
          final tickDamage = target.maxHp * (pct / 100.0) * dt;
          target.receiveContinuousDamage(tickDamage, isFire: true);
        }
      }
    }
  }

  void _complete() {
    if (_finished) return;
    _finished = true;
    onFinished(this);
    removeFromParent();
  }

  @override
  void render(ui.Canvas canvas) {
    // Ember trail behind moving chakram
    for (var i = 0; i < _trail.length; i++) {
      final t = (i + 1) / (_trail.length + 1);
      final pt = _trail[i] - position;
      _trailPaint.color = const ui.Color(0xFFFF6B00).withValues(alpha: 0.28 * t);
      canvas.drawCircle(ui.Offset(pt.x, pt.y - 14.0), radius * 0.45 * t, _trailPaint);
    }

    canvas.save();
    canvas.translate(0, -14.0);

    // Subtle ground hitbox ring so the 2x-hero radius is crisp & readable
    final pulse = 1.0 + math.sin(_animTime * 14.0) * 0.05;
    _coreFillPaint.color = const ui.Color(0x28FF5500);
    canvas.drawCircle(ui.Offset.zero, radius, _coreFillPaint);
    _outerGlowPaint.color = (_phase == ChakramPhase.hovering
            ? const ui.Color(0xDDFFF066)
            : const ui.Color(0xAAFB923C))
        .withValues(alpha: 0.85);
    canvas.drawCircle(ui.Offset.zero, radius * pulse, _outerGlowPaint);

    // Hover countdown arc when stationary
    if (_phase == ChakramPhase.hovering && hoverDurationSeconds > 0) {
      final frac = (_hoverRemaining / hoverDurationSeconds).clamp(0.0, 1.0);
      _bladePaint
        ..strokeWidth = 3.2
        ..color = const ui.Color(0xFFFDE047);
      canvas.drawArc(
        ui.Rect.fromCircle(center: ui.Offset.zero, radius: radius + 6.0),
        -math.pi * 0.5,
        math.pi * 2.0 * frac,
        false,
        _bladePaint,
      );
    }

    // Spinning metallic/molten chakram core blades
    canvas.save();
    canvas.rotate(_spinAngle);
    _bladePaint
      ..strokeWidth = 2.6
      ..color = const ui.Color(0xFFFEF08A);
    for (var i = 0; i < 4; i++) {
      final a = i * (math.pi * 0.5);
      canvas.drawArc(
        ui.Rect.fromCircle(center: ui.Offset.zero, radius: radius * 0.62),
        a,
        0.55,
        false,
        _bladePaint,
      );
    }

    if (sprites.isLoaded) {
      final frame = ((_animTime * 14.0).floor()) % 5;
      final src = ui.Rect.fromLTWH(frame * 192.0, 0, 192, 192);
      final drawSize = radius * 2.38;
      final dst = ui.Rect.fromCenter(
        center: ui.Offset.zero,
        width: drawSize,
        height: drawSize,
      );
      canvas.drawImageRect(sprites.fireRingSheet, src, dst, _spritePaint);
    }
    canvas.restore();
    canvas.restore();
  }
}

/// Blazing Fire Spirit (Ability P).
///
/// Travels at hero run speed up to 0.5 screen length, dealing 50 DPS to enemies
/// it passes through. Casting Fire Chain (O) while active also chains enemies
/// around the spirit. Pressing P again teleports the hero to the spirit's
/// position for 0 energy and consumes the spirit.
class FireSpiritComponent extends PositionComponent {
  FireSpiritComponent({
    required Vector2 origin,
    required this.directionAngle,
    required this.speed,
    required this.radius,
    required this.maxDistance,
    required this.damagePerSecond,
    required this.sprites,
    required this.targetsGetter,
    required this.onExpired,
  }) : super(position: origin.clone(), priority: 85500);

  final double directionAngle;
  final double speed;
  final double radius;
  final double maxDistance;
  final double damagePerSecond;
  final SpriteBank sprites;
  final Iterable<CombatTarget> Function() targetsGetter;
  final void Function(FireSpiritComponent spirit) onExpired;

  double _traveledDistance = 0.0;
  double get traveledDistance => _traveledDistance;
  double get progress =>
      maxDistance <= 0 ? 1.0 : (_traveledDistance / maxDistance).clamp(0.0, 1.0);

  double _animTime = 0.0;
  bool _expired = false;
  bool get isActive => !_expired;
  final List<Vector2> _trail = <Vector2>[];
  double _trailAccum = 0.0;

  static final ui.Paint _spritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.low;
  static final ui.Paint _auraFillPaint = ui.Paint()
    ..style = ui.PaintingStyle.fill;
  static final ui.Paint _ringStrokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.2;
  static final ui.Paint _trailPaint = ui.Paint()
    ..style = ui.PaintingStyle.fill;

  @override
  void update(double dt) {
    super.update(dt);
    if (_expired) return;

    _animTime += dt;
    final step = speed * dt;
    final remaining = math.max(0.0, maxDistance - _traveledDistance);
    final move = math.min(step, remaining);
    position.x += math.cos(directionAngle) * move;
    position.y += math.sin(directionAngle) * move;
    _traveledDistance += move;

    _trailAccum += dt;
    if (_trailAccum >= 0.03) {
      _trailAccum = 0.0;
      _trail.add(position.clone());
      if (_trail.length > 7) {
        _trail.removeAt(0);
      }
    }

    if (damagePerSecond > 0 && dt > 0) {
      final tickDamage = damagePerSecond * dt;
      for (final target in targetsGetter()) {
        if (!target.isTargetAlive) continue;
        final hitRange = radius + target.bodyRadius;
        if (position.distanceToSquared(target.position) <= hitRange * hitRange) {
          target.receiveContinuousDamage(tickDamage, isFire: true);
        }
      }
    }

    if (_traveledDistance >= maxDistance - 1e-3) {
      _expired = true;
      onExpired(this);
      removeFromParent();
    }
  }

  @override
  void render(ui.Canvas canvas) {
    // Glowing ember trail
    for (var i = 0; i < _trail.length; i++) {
      final t = (i + 1) / (_trail.length + 1);
      final pt = _trail[i] - position;
      _trailPaint.color = const ui.Color(0xFFFF7A00).withValues(alpha: 0.30 * t);
      canvas.drawCircle(ui.Offset(pt.x, pt.y - 16.0), radius * 0.55 * t, _trailPaint);
    }

    // Ground teleport marker ring
    final fadeOut = progress > 0.85 ? (1.0 - (progress - 0.85) / 0.15) : 1.0;
    _auraFillPaint.color = const ui.Color(0x30FF7A00).withValues(alpha: 0.30 * fadeOut);
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: ui.Offset.zero,
        width: radius * 2.1,
        height: radius * 1.45,
      ),
      _auraFillPaint,
    );
    _ringStrokePaint.color = const ui.Color(0xFFFDE047).withValues(alpha: 0.85 * fadeOut);
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: ui.Offset.zero,
        width: radius * 2.1,
        height: radius * 1.45,
      ),
      _ringStrokePaint,
    );

    // Directional blazing Fire Spirit sprite
    final bob = math.sin(_animTime * 11.0) * 4.0;
    canvas.save();
    canvas.translate(0, -18.0 + bob);
    canvas.rotate(directionAngle);
    if (sprites.isLoaded) {
      final frame = ((_animTime * 11.0).floor()) % 3;
      final src = ui.Rect.fromLTWH(frame * 160.0, 0, 160, 160);
      final drawSize = radius * 3.1;
      final dst = ui.Rect.fromCenter(
        center: ui.Offset(-radius * 0.35, 0),
        width: drawSize,
        height: drawSize,
      );
      canvas.drawImageRect(sprites.fireSpiritSheet, src, dst, _spritePaint);
    } else {
      _auraFillPaint.color = const ui.Color(0xDDFF8C00);
      canvas.drawCircle(ui.Offset.zero, radius, _auraFillPaint);
    }
    canvas.restore();
  }
}

/// Expanding fiery shockwave burst used for Fire Chain cast, Fire Shield
/// activation/shatter, and Fire Spirit teleport departure/arrival.
class FireBurstVfx extends PositionComponent {
  FireBurstVfx({
    required Vector2 origin,
    required this.radius,
    required this.sprites,
    this.duration = 0.42,
    this.accentColor = const ui.Color(0xFFFF6B00),
    this.showChainSpokes = false,
  }) : super(position: origin.clone(), priority: 87000);

  final double radius;
  final SpriteBank sprites;
  final double duration;
  final ui.Color accentColor;
  final bool showChainSpokes;

  double _elapsed = 0.0;

  static final ui.Paint _fillPaint = ui.Paint()..style = ui.PaintingStyle.fill;
  static final ui.Paint _strokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeCap = ui.StrokeCap.round;
  static final ui.Paint _spritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.low;

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt;
    if (_elapsed >= duration) {
      removeFromParent();
    }
  }

  @override
  void render(ui.Canvas canvas) {
    final t = (_elapsed / duration).clamp(0.0, 1.0);
    final fade = (1.0 - t).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(t);
    final curR = radius * (0.28 + 0.72 * eased);

    _fillPaint.color = accentColor.withValues(alpha: 0.18 * fade);
    canvas.drawCircle(ui.Offset.zero, curR, _fillPaint);

    _strokePaint
      ..strokeWidth = 6.0 * fade + 1.5
      ..color = const ui.Color(0xFFFDE047).withValues(alpha: 0.85 * fade);
    canvas.drawCircle(ui.Offset.zero, curR, _strokePaint);

    if (showChainSpokes) {
      _strokePaint
        ..strokeWidth = 2.6
        ..color = const ui.Color(0xFFFB923C).withValues(alpha: 0.82 * fade);
      for (var i = 0; i < 8; i++) {
        final a = i * (math.pi * 0.25) + t * 0.4;
        final cosA = math.cos(a);
        final sinA = math.sin(a);
        canvas.drawLine(
          ui.Offset(cosA * (curR * 0.18), sinA * (curR * 0.18)),
          ui.Offset(cosA * curR, sinA * curR),
          _strokePaint,
        );
      }
    }

    if (sprites.isLoaded) {
      final frame = (t * 4.99).floor().clamp(0, 4);
      final src = ui.Rect.fromLTWH(frame * 192.0, 0, 192, 192);
      final drawSize = curR * 2.25;
      final dst = ui.Rect.fromCenter(
        center: ui.Offset.zero,
        width: drawSize,
        height: drawSize,
      );
      _spritePaint.color = ui.Color.fromRGBO(255, 255, 255, fade * 0.9);
      canvas.drawImageRect(sprites.fireRingSheet, src, dst, _spritePaint);
    }
  }
}

/// Expanding electric-cyan / redline sonic shockwave burst used for
/// Ultra Sonic Dash, Ultra Sonic Clap, Kinetic Armor, and Overcharge.
class SonicBurstVfx extends PositionComponent {
  SonicBurstVfx({
    required Vector2 origin,
    required this.radius,
    required this.sprites,
    this.duration = 0.42,
    this.accentColor = const ui.Color(0xFF38BDF8),
    this.useElectroSprite = false,
  }) : super(position: origin.clone(), priority: 87000);

  final double radius;
  final SpriteBank sprites;
  final double duration;
  final ui.Color accentColor;
  final bool useElectroSprite;

  double _elapsed = 0.0;

  static final ui.Paint _fillPaint = ui.Paint()..style = ui.PaintingStyle.fill;
  static final ui.Paint _strokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeCap = ui.StrokeCap.round;
  static final ui.Paint _spritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt;
    if (_elapsed >= duration) {
      removeFromParent();
    }
  }

  @override
  void render(ui.Canvas canvas) {
    final t = (_elapsed / duration).clamp(0.0, 1.0);
    final fade = (1.0 - t).clamp(0.0, 1.0);
    final eased = Curves.easeOutCubic.transform(t);
    final curR = radius * (0.22 + 0.78 * eased);

    _fillPaint.color = accentColor.withValues(alpha: 0.16 * fade);
    canvas.drawCircle(ui.Offset.zero, curR, _fillPaint);

    // Double concentric sonic rings
    _strokePaint
      ..strokeWidth = 6.5 * fade + 1.5
      ..color = accentColor.withValues(alpha: 0.92 * fade);
    canvas.drawCircle(ui.Offset.zero, curR, _strokePaint);

    _strokePaint
      ..strokeWidth = 2.6 * fade + 1.0
      ..color = const ui.Color(0xFFE0F2FE).withValues(alpha: 0.85 * fade);
    canvas.drawCircle(ui.Offset.zero, curR * 0.76, _strokePaint);

    if (sprites.isLoaded) {
      if (useElectroSprite) {
        final frame = (t * 8.99).floor().clamp(0, 8);
        final src = ui.Rect.fromLTWH(frame * 128.0, 0, 128, 96);
        final drawW = curR * 1.9;
        final drawH = drawW * (96.0 / 128.0);
        final dst = ui.Rect.fromCenter(
          center: const ui.Offset(0, -18),
          width: drawW,
          height: drawH,
        );
        _spritePaint.color = ui.Color.fromRGBO(255, 255, 255, fade);
        canvas.drawImageRect(sprites.electroShockSheet, src, dst, _spritePaint);
      } else {
        final frame = (t * 7.99).floor().clamp(0, 7);
        final src = ui.Rect.fromLTWH(frame * 128.0, 0, 128, 96);
        final drawW = curR * 1.6;
        final drawH = drawW * (96.0 / 128.0);
        final dst = ui.Rect.fromCenter(
          center: const ui.Offset(0, -14),
          width: drawW,
          height: drawH,
        );
        _spritePaint.color = ui.Color.fromRGBO(255, 255, 255, fade * 0.92);
        canvas.drawImageRect(sprites.energySmackSheet, src, dst, _spritePaint);
      }
    }
  }
}
