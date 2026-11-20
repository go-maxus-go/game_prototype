import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../sprite_bank.dart';
import 'room_arena.dart';
import 'vfx_components.dart';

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
    this.maxLifetime = 3.5,
  }) : _velocity =
           (direction.length2 > 1e-6 ? direction.normalized() : Vector2(1, 0)) *
           speed,
       _angle = direction.length2 > 1e-6
           ? math.atan2(direction.y, direction.x)
           : 0.0,
       super(position: origin.clone(), priority: origin.y.round() + 20);

  final double speed;
  final double damage;
  final double radius;
  final SpriteBank sprites;
  final RoomArena arena;
  final Vector2 Function() heroPosGetter;
  final double Function() heroRadiusGetter;
  final void Function(double damage) onHitHero;
  final double maxLifetime;

  final Vector2 _velocity;
  final double _angle;
  double _elapsed = 0.0;

  static final ui.Paint _shadowPaint = ui.Paint()
    ..color = const ui.Color(0x55000000);
  static final ui.Paint _glowPaint = ui.Paint()
    ..color = const ui.Color(0x55E879F9);
  static final ui.Paint _spritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt;
    if (_elapsed >= maxLifetime) {
      removeFromParent();
      return;
    }

    position.add(_velocity * dt);
    final newP = position.y.round() + 20;
    if (priority != newP) priority = newP;

    // Wall bounds check
    final bounds = arena.walkableBounds;
    if (!bounds.contains(ui.Offset(position.x, position.y))) {
      _spawnImpact();
      removeFromParent();
      return;
    }

    // Solid pillar/statue obstacle check
    for (final obs in arena.obstacles) {
      if (obs.collisionRadius >= 18 &&
          position.distanceTo(obs.position) <=
              obs.collisionRadius + radius * 0.5) {
        _spawnImpact();
        removeFromParent();
        return;
      }
    }

    // Hero hit check (compare near hero torso/feet)
    final heroPos = heroPosGetter();
    final hitDist = heroRadiusGetter() + radius;
    if (position.distanceToSquared(heroPos) <= hitDist * hitDist) {
      onHitHero(damage);
      _spawnImpact();
      removeFromParent();
    }
  }

  void _spawnImpact() {
    parent?.add(
      SpriteSheetBurstVfx(
        sheet: sprites.hitSparkSheet,
        frameCount: 7,
        frameWidth: 32,
        frameHeight: 32,
        worldPos: position,
        renderSize: Vector2.all(42),
        tint: const Color(0xFFF472B6),
      ),
    );
  }

  @override
  void render(ui.Canvas canvas) {
    // Ground shadow
    canvas.drawOval(
      ui.Rect.fromCenter(center: const ui.Offset(0, 18), width: 18, height: 8),
      _shadowPaint,
    );

    canvas.save();
    canvas.translate(0, -18); // Fly at chest height
    canvas.rotate(_angle);

    // Outer arcane glow
    canvas.drawCircle(ui.Offset.zero, radius * 1.6, _glowPaint);

    final frame = ((_elapsed * 14.0).floor()) % 4;
    final src = ui.Rect.fromLTWH(frame * 63.0, 0, 63, 32);
    const drawW = 46.0;
    const drawH = 24.0;
    final dst = ui.Rect.fromLTWH(-drawW * 0.55, -drawH * 0.5, drawW, drawH);
    canvas.drawImageRect(sprites.pulseSheet, src, dst, _spritePaint);
    canvas.restore();
  }
}
