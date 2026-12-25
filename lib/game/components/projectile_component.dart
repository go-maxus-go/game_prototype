import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../sprite_bank.dart';
import 'room_arena.dart';
import 'vfx_components.dart';

/// Fast spinning thrown stone projectile launched by Goblin Rock-Throwers.
class EnemyProjectile extends PositionComponent {
  EnemyProjectile({
    required Vector2 origin,
    required Vector2 direction,
    required this.speed,
    required this.damage,
    required this.radius,
    required this.sprites,
    required this.arena,
    required this.heroPosGetter,
    required this.heroRadiusGetter,
    required this.onHitHero,
    this.maxRange = 480.0,
    this.maxLifetime = 3.5,
  }) : _velocity =
           (direction.length2 > 1e-6 ? direction.normalized() : Vector2(1, 0)) *
           speed,
       _dirX = direction.length2 > 1e-6 ? direction.normalized().x : 1.0,
       _dirY = direction.length2 > 1e-6 ? direction.normalized().y : 0.0,
       super(position: origin.clone(), priority: origin.y.round() + 20);

  final double speed;
  final double damage;
  final double radius;
  final SpriteBank sprites;
  final RoomArena arena;
  final Vector2 Function() heroPosGetter;
  final double Function() heroRadiusGetter;
  final void Function(double damage) onHitHero;
  final double maxRange;
  final double maxLifetime;

  final Vector2 _velocity;
  final double _dirX;
  final double _dirY;
  double _elapsed = 0.0;
  double _traveledDistance = 0.0;
  bool _expired = false;

  double get traveledDistance => _traveledDistance;
  bool get isExpired => _expired;

  static final ui.Paint _shadowPaint = ui.Paint()
    ..color = const ui.Color(0x66000000);
  static final ui.Paint _trailPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeCap = ui.StrokeCap.round
    ..strokeWidth = 3.0
    ..color = const ui.Color(0x4094A3B8);
  static final ui.Paint _subtleHaloPaint = ui.Paint()
    ..color = const ui.Color(0x2294A3B8);
  static final ui.Paint _stoneFillPaint = ui.Paint()
    ..color = const ui.Color(0xFF647080);
  static final ui.Paint _stoneHighlightPaint = ui.Paint()
    ..color = const ui.Color(0xFF8894A4);
  static final ui.Paint _stoneShadePaint = ui.Paint()
    ..color = const ui.Color(0xFF3B4350);
  static final ui.Paint _stoneOutlinePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..color = const ui.Color(0xEE181E26);
  static final ui.Path _stonePath = ui.Path();
  static final ui.Path _highlightPath = ui.Path();
  static final ui.Path _shadePath = ui.Path();

  @override
  void update(double dt) {
    super.update(dt);
    if (_expired) return;

    _elapsed += dt;
    if (_elapsed >= maxLifetime) {
      _finish(spawnImpact: false);
      return;
    }

    final step = _velocity * dt;
    final stepDist = step.length;
    position.add(step);
    _traveledDistance += stepDist;

    final newP = position.y.round() + 20;
    if (priority != newP) priority = newP;

    // Max range check: stone drops to the ground with a subtle dust puff!
    if (maxRange > 0.0 && _traveledDistance >= maxRange) {
      _finish(spawnImpact: true);
      return;
    }

    // Wall bounds check
    final bounds = arena.walkableBounds;
    if (!bounds.contains(ui.Offset(position.x, position.y))) {
      _finish(spawnImpact: true);
      return;
    }

    // Solid pillar/statue obstacle check
    for (final obs in arena.obstacles) {
      if (obs.collisionRadius >= 18 &&
          position.distanceTo(obs.position) <=
              obs.collisionRadius + radius * 0.5) {
        _finish(spawnImpact: true);
        return;
      }
    }

    // Hero hit check (compare near hero torso/feet)
    final heroPos = heroPosGetter();
    final hitDist = heroRadiusGetter() + radius;
    if (position.distanceToSquared(heroPos) <= hitDist * hitDist) {
      onHitHero(damage);
      _finish(spawnImpact: true);
    }
  }

  void _finish({required bool spawnImpact}) {
    if (_expired) return;
    _expired = true;
    if (spawnImpact) {
      _spawnImpact();
    }
    removeFromParent();
  }

  void _spawnImpact() {
    parent?.add(
      SpriteSheetBurstVfx(
        sheet: sprites.hitSparkSheet,
        frameCount: 7,
        frameWidth: 32,
        frameHeight: 32,
        worldPos: position,
        renderSize: Vector2.all(34),
        tint: const Color(0xFFCBD5E1),
      ),
    );
  }

  @override
  void render(ui.Canvas canvas) {
    final progress = maxRange > 0.0
        ? (_traveledDistance / maxRange).clamp(0.0, 1.0)
        : 0.5;
    // Slight lobbed throw arc above the ground shadow (drops cleanly at maxRange)
    final arcLift = math.sin(progress * math.pi) * 22.0;
    final stoneY = -12.0 * (1.0 - progress * 0.65) - arcLift;

    // Soft ground shadow (shrinks slightly at peak of arc)
    final shadowScale = 1.0 - (arcLift / 90.0);
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: const ui.Offset(0, 6),
        width: radius * 1.9 * shadowScale,
        height: radius * 0.9 * shadowScale,
      ),
      _shadowPaint,
    );

    // Subtle muted wind streak behind the spinning stone (noticeable without being bright)
    const trailLen = 22.0;
    canvas.drawLine(
      ui.Offset(0, stoneY),
      ui.Offset(-_dirX * trailLen, stoneY - _dirY * trailLen),
      _trailPaint,
    );

    canvas.save();
    canvas.translate(0, stoneY);

    // Subtle low-contrast visibility rim so the stone reads cleanly over dark stone floors
    canvas.drawCircle(ui.Offset.zero, radius * 1.15, _subtleHaloPaint);

    // Spinning faceted rock silhouette
    canvas.rotate(_elapsed * 14.0);
    final r = radius * 0.92;
    _stonePath
      ..reset()
      ..moveTo(-r * 0.85, -r * 0.35)
      ..lineTo(-r * 0.25, -r * 0.95)
      ..lineTo(r * 0.65, -r * 0.72)
      ..lineTo(r * 0.96, r * 0.05)
      ..lineTo(r * 0.52, r * 0.84)
      ..lineTo(-r * 0.42, r * 0.88)
      ..lineTo(-r * 0.94, r * 0.28)
      ..close();
    canvas.drawPath(_stonePath, _stoneFillPaint);

    // Upper-left rock facet highlight
    _highlightPath
      ..reset()
      ..moveTo(-r * 0.72, -r * 0.26)
      ..lineTo(-r * 0.22, -r * 0.82)
      ..lineTo(r * 0.45, -r * 0.56)
      ..lineTo(0.0, -r * 0.08)
      ..close();
    canvas.drawPath(_highlightPath, _stoneHighlightPaint);

    // Lower-right rock facet shadow
    _shadePath
      ..reset()
      ..moveTo(0.0, -r * 0.05)
      ..lineTo(r * 0.86, r * 0.05)
      ..lineTo(r * 0.48, r * 0.78)
      ..lineTo(-r * 0.36, r * 0.78)
      ..close();
    canvas.drawPath(_shadePath, _stoneShadePaint);

    canvas.drawPath(_stonePath, _stoneOutlinePaint);
    canvas.restore();
  }
}
