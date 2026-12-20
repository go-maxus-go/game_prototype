import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../config/game_config.dart';
import '../sprite_bank.dart';

class PortalComponent extends PositionComponent {
  PortalComponent({
    required Vector2 worldPos,
    required this.destination,
    required this.sprites,
    required this.visibleRectGetter,
    this.activationRadius = 42.0,
  }) : super(position: worldPos.clone(), priority: -1000) {
    final isToBattle = destination == RoomType.battle;
    final isToRace = destination == RoomType.raceTrack;
    final primaryColor = isToBattle
        ? const Color(0xFFEF4444)
        : (isToRace ? const Color(0xFF10B981) : const Color(0xFF38BDF8));
    final secondaryColor = isToBattle
        ? const Color(0xFFF97316)
        : (isToRace ? const Color(0xFF22D3EE) : const Color(0xFF818CF8));

    _glowPaint = ui.Paint()
      ..shader = ui.Gradient.radial(
        ui.Offset.zero,
        62.0,
        [
          primaryColor.withValues(alpha: 0.68),
          secondaryColor.withValues(alpha: 0.30),
          const Color(0x00000000),
        ],
        const [0.0, 0.55, 1.0],
      );

    final label = switch (destination) {
      RoomType.battle => 'PORTAL → BATTLE PIT',
      RoomType.raceTrack => 'PORTAL → RACE TRACK',
      RoomType.training => 'PORTAL → TRAINING ROOM',
    };
    _labelPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: isToBattle
              ? const Color(0xFFFECACA)
              : (isToRace
                    ? const Color(0xFFA7F3D0)
                    : const Color(0xFFBAE6FD)),
          fontSize: 12.0,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.7,
          shadows: const [
            Shadow(
              color: Color(0xEE000000),
              offset: Offset(1, 1),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  final RoomType destination;
  final SpriteBank sprites;
  final ui.Rect Function() visibleRectGetter;
  final double activationRadius;

  late final ui.Paint _glowPaint;
  late final TextPainter _labelPainter;

  static final ui.Paint _arcPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..color = const Color(0xD9FFFFFF);

  static final Vector2 _padPos = Vector2(-64.0, -49.0);
  static final Vector2 _padSize = Vector2(128.0, 98.0);

  double _time = 0.0;
  double _cooldown = 0.85;

  bool canTrigger(Vector2 heroPos) {
    if (_cooldown > 0) return false;
    return heroPos.distanceTo(position) <= activationRadius;
  }

  void resetCooldown([double seconds = 0.85]) {
    _cooldown = seconds;
  }

  @override
  void update(double dt) {
    super.update(dt);
    _time += dt;
    if (_cooldown > 0) {
      _cooldown = math.max(0.0, _cooldown - dt);
    }
  }

  @override
  void render(ui.Canvas canvas) {
    final vis = visibleRectGetter();
    const pad = 160.0;
    if (position.x < vis.left - pad ||
        position.x > vis.right + pad ||
        position.y < vis.top - pad ||
        position.y > vis.bottom + pad) {
      return;
    }

    final isToBattle = destination == RoomType.battle;
    sprites.portalPadSprite.render(canvas, position: _padPos, size: _padSize);

    final pulse = 0.88 + 0.12 * math.sin(_time * 4.5);

    canvas.save();
    canvas.scale(pulse, 0.76 * pulse);
    canvas.drawCircle(ui.Offset.zero, 62.0, _glowPaint);

    const arcRect = ui.Rect.fromLTRB(-34.0, -34.0, 34.0, 34.0);
    for (var i = 0; i < 3; i++) {
      final a = _time * (isToBattle ? 2.6 : -2.6) + i * (2 * math.pi / 3);
      canvas.drawArc(arcRect, a, math.pi * 0.42, false, _arcPaint);
    }
    canvas.restore();

    _labelPainter.paint(
      canvas,
      Offset(-_labelPainter.width * 0.5, -66.0 + math.sin(_time * 3.0) * 3.0),
    );
  }
}
