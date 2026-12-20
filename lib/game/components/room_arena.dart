import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';

import '../../config/game_config.dart';
import '../sprite_bank.dart';

class ArenaObstacle {
  const ArenaObstacle({
    required this.position,
    required this.collisionRadius,
    required this.kind,
  });

  final Vector2 position;
  final double collisionRadius;
  final ObstacleKind kind;
}

enum ObstacleKind {
  tallPillar,
  brokenPillar,
  statue,
  crate,
  barrel,
  brazier,
  boulder,
}

class RoomArena extends PositionComponent {
  RoomArena({
    required this.roomType,
    required this.arenaWidth,
    required this.arenaHeight,
    required this.sprites,
    required this.obstacles,
    required this.visibleRectGetter,
  }) : super(position: Vector2.zero(), priority: -50000);

  final RoomType roomType;
  final double arenaWidth;
  final double arenaHeight;
  final SpriteBank sprites;
  final List<ArenaObstacle> obstacles;
  final ui.Rect Function() visibleRectGetter;

  static const double wallMargin = 44.0;

  // Cached Paints — zero per-frame shader/paint allocations
  static final ui.Paint _wallPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;
  static final ui.Paint _sideWallPaint = ui.Paint()
    ..color = const ui.Color(0xFF3E3B42);
  static final ui.Paint _sideCapPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..color = const ui.Color(0xFF1A181D);
  static final ui.Paint _trainingRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.5
    ..color = const ui.Color(0x38F59E0B);
  static final ui.Paint _battleRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..color = const ui.Color(0x28EF4444);
  static final ui.Paint _topShadowPaint = ui.Paint()
    ..shader = ui.Gradient.linear(
      const ui.Offset(0, wallMargin),
      const ui.Offset(0, wallMargin + 55),
      const [ui.Color(0x88000000), ui.Color(0x00000000)],
    );

  ui.Rect get walkableBounds => ui.Rect.fromLTRB(
    wallMargin,
    wallMargin + 16.0,
    arenaWidth - wallMargin,
    arenaHeight - wallMargin,
  );

  /// Clamps a circle to the walkable room bounds and pushes it smoothly out of solid obstacles.
  Vector2 resolveMovement(Vector2 desired, double radius) {
    final bounds = walkableBounds;
    var x = desired.x.clamp(bounds.left + radius, bounds.right - radius);
    var y = desired.y.clamp(bounds.top + radius, bounds.bottom - radius);

    for (final obs in obstacles) {
      if (obs.collisionRadius <= 0) continue;
      final dx = x - obs.position.x;
      final dy = y - obs.position.y;
      final minDist = radius + obs.collisionRadius;
      final distSq = dx * dx + dy * dy;
      if (distSq < minDist * minDist) {
        final dist = math.sqrt(distSq);
        if (dist < 0.0001) {
          x += minDist;
        } else {
          final inv = minDist / dist;
          x = obs.position.x + dx * inv;
          y = obs.position.y + dy * inv;
        }
      }
    }

    x = x.clamp(bounds.left + radius, bounds.right - radius);
    y = y.clamp(bounds.top + radius, bounds.bottom - radius);
    return Vector2(x, y);
  }

  @override
  void render(ui.Canvas canvas) {
    final fullRect = ui.Rect.fromLTWH(0, 0, arenaWidth, arenaHeight);
    final vis = visibleRectGetter();

    // 1 SINGLE drawRect call for the entire floor!
    final visibleFloor = fullRect.intersect(vis.inflate(64));
    if (!visibleFloor.isEmpty) {
      final floorPaint = switch (roomType) {
        RoomType.training => sprites.trainingFloorPaint,
        RoomType.battle => sprites.battleFloorPaint,
        RoomType.raceTrack => sprites.raceFloorPaint,
      };
      canvas.drawRect(visibleFloor, floorPaint);
    }

    // Room floor centerpiece emblem (only draw if visible)
    if (roomType == RoomType.training) {
      final dummySpot = ui.Offset(arenaWidth * 0.56, arenaHeight * 0.48);
      final outer = ui.Rect.fromCenter(
        center: dummySpot,
        width: 220,
        height: 165,
      );
      if (outer.overlaps(vis)) {
        canvas.drawOval(outer, _trainingRingPaint);
        canvas.drawOval(
          ui.Rect.fromCenter(center: dummySpot, width: 140, height: 105),
          _trainingRingPaint,
        );
      }
    } else if (roomType == RoomType.battle) {
      final center = ui.Offset(arenaWidth * 0.5, arenaHeight * 0.5);
      final outer = ui.Rect.fromCenter(center: center, width: 420, height: 310);
      if (outer.overlaps(vis)) {
        canvas.drawOval(outer, _battleRingPaint);
        canvas.drawOval(
          ui.Rect.fromCenter(center: center, width: 260, height: 190),
          _battleRingPaint,
        );
      }
    }

    // Viewport-culled top & bottom angled brick walls
    final startX = math.max(0.0, ((vis.left - 128) / 128).floor() * 128.0);
    final endX = math.min(arenaWidth, vis.right + 128);

    final showTopWall = vis.top <= wallMargin + 75;
    final showBottomWall = vis.bottom >= arenaHeight - wallMargin - 20;

    if (showTopWall || showBottomWall) {
      for (double x = startX; x < endX; x += 128) {
        final w = math.min(128.0, arenaWidth - x);
        final src = ui.Rect.fromLTWH(32, 192, w, 64);
        if (showTopWall) {
          canvas.drawImageRect(
            sprites.wall,
            src,
            ui.Rect.fromLTWH(x, 0, w, wallMargin + 18),
            _wallPaint,
          );
        }
        if (showBottomWall) {
          canvas.drawImageRect(
            sprites.wall,
            src,
            ui.Rect.fromLTWH(x, arenaHeight - wallMargin, w, wallMargin + 14),
            _wallPaint,
          );
        }
      }
    }

    // Left and right stone borders (only when visible)
    final sideW = wallMargin * 0.72;
    if (vis.left <= sideW + 10) {
      final leftRect = ui.Rect.fromLTWH(0, 0, sideW, arenaHeight);
      canvas.drawRect(leftRect, _sideWallPaint);
      canvas.drawRect(leftRect, _sideCapPaint);
    }
    if (vis.right >= arenaWidth - sideW - 10) {
      final rightRect = ui.Rect.fromLTWH(
        arenaWidth - sideW,
        0,
        sideW,
        arenaHeight,
      );
      canvas.drawRect(rightRect, _sideWallPaint);
      canvas.drawRect(rightRect, _sideCapPaint);
    }

    // Interior ambient drop-shadow along top wall (only when visible)
    if (showTopWall) {
      canvas.drawRect(
        ui.Rect.fromLTRB(
          math.max(0.0, vis.left),
          wallMargin,
          math.min(arenaWidth, vis.right),
          wallMargin + 55,
        ),
        _topShadowPaint,
      );
    }
  }
}

/// Depth-sorted 2.5D prop component (pillars, statues, braziers, boulders).
class PropComponent extends PositionComponent {
  PropComponent({
    required this.obstacle,
    required this.sprites,
    required this.visibleRectGetter,
  }) : super(
         position: obstacle.position.clone(),
         priority: obstacle.position.y.round(),
       ) {
    switch (obstacle.kind) {
      case ObstacleKind.tallPillar:
        _sprite = sprites.tallPillarSprite;
        _drawSize = Vector2(48, 115);
      case ObstacleKind.brokenPillar:
        _sprite = sprites.brokenPillarSprite;
        _drawSize = Vector2(48, 85);
      case ObstacleKind.statue:
        _sprite = sprites.statueSprite;
        _drawSize = Vector2(56, 108);
      case ObstacleKind.crate:
        _sprite = sprites.crateSprite;
        _drawSize = Vector2(44, 62);
      case ObstacleKind.barrel:
        _sprite = sprites.barrelSprite;
        _drawSize = Vector2(38, 50);
      case ObstacleKind.brazier:
        _sprite = sprites.brazierSprite;
        _drawSize = Vector2(36, 60);
      case ObstacleKind.boulder:
        _sprite = sprites.boulderSprite;
        _drawSize = Vector2(76, 56);
    }
    _drawPos = Vector2(-_drawSize.x * 0.5, -_drawSize.y + 10);
  }

  final ArenaObstacle obstacle;
  final SpriteBank sprites;
  final ui.Rect Function() visibleRectGetter;

  late final Sprite _sprite;
  late final Vector2 _drawSize;
  late final Vector2 _drawPos;
  double _time = 0.0;

  static final ui.Paint _shadowPaint = ui.Paint()
    ..color = const ui.Color(0x66000000);
  static final ui.Paint _flamePaint = ui.Paint()
    ..color = const ui.Color(0xFFFDE047);
  static final ui.Paint _brazierGlowPaint = ui.Paint()
    ..shader = ui.Gradient.radial(
      ui.Offset.zero,
      95.0,
      const [ui.Color(0x55FB923C), ui.Color(0x22F59E0B), ui.Color(0x00000000)],
      const [0.0, 0.45, 1.0],
    );

  @override
  void update(double dt) {
    super.update(dt);
    if (obstacle.kind == ObstacleKind.brazier) {
      _time += dt;
    }
  }

  @override
  void render(ui.Canvas canvas) {
    // Viewport cull off-screen props!
    final vis = visibleRectGetter();
    const pad = 140.0;
    if (position.x < vis.left - pad ||
        position.x > vis.right + pad ||
        position.y < vis.top - pad ||
        position.y > vis.bottom + pad) {
      return;
    }

    // Angled ground shadow ellipse
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: const ui.Offset(4, 2),
        width: math.max(32.0, obstacle.collisionRadius * 2.1),
        height: math.max(18.0, obstacle.collisionRadius * 1.2),
      ),
      _shadowPaint,
    );

    _sprite.render(canvas, position: _drawPos, size: _drawSize);

    if (obstacle.kind == ObstacleKind.brazier) {
      final flicker = 0.88 + 0.12 * math.sin(_time * 11.0);
      canvas.save();
      canvas.translate(0, -38);
      canvas.scale(flicker, flicker);
      canvas.drawCircle(ui.Offset.zero, 95.0, _brazierGlowPaint);
      canvas.restore();

      canvas.drawCircle(
        ui.Offset(math.sin(_time * 15) * 1.5, -42 - flicker * 3),
        5.5 * flicker,
        _flamePaint,
      );
    }
  }
}
