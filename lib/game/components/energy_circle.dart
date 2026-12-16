import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

/// Glowing arcane Energy Circle placed in the Training Room (practice location).
/// Standing inside grants rapid energy regeneration (default 50 energy/sec).
class EnergyCircleComponent extends PositionComponent {
  EnergyCircleComponent({
    required Vector2 worldPos,
    required this.radius,
    required this.regenPerSecond,
    required this.visibleRectGetter,
  }) : super(position: worldPos.clone(), priority: -950) {
    _idleGlowPaint = ui.Paint()
      ..shader = ui.Gradient.radial(
        ui.Offset.zero,
        radius * 1.18,
        const [
          Color(0x5538BDF8),
          Color(0x2A0EA5E9),
          Color(0x00000000),
        ],
        const [0.0, 0.65, 1.0],
      );
    _activeGlowPaint = ui.Paint()
      ..shader = ui.Gradient.radial(
        ui.Offset.zero,
        radius * 1.24,
        const [
          Color(0x997DD3FC),
          Color(0x550EA5E9),
          Color(0x00000000),
        ],
        const [0.0, 0.62, 1.0],
      );
    _rebuildLabelPainter(active: false);
  }

  final double radius;
  final double regenPerSecond;
  final ui.Rect Function() visibleRectGetter;

  late final ui.Paint _idleGlowPaint;
  late final ui.Paint _activeGlowPaint;
  late TextPainter _labelPainter;
  bool _labelActive = false;

  bool isHeroInside = false;
  double _time = 0.0;

  static final ui.Paint _outerRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.4;
  static final ui.Paint _innerArcPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..strokeCap = ui.StrokeCap.round;
  static final ui.Paint _runeTickPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..strokeCap = ui.StrokeCap.round;
  static final ui.Paint _motePaint = ui.Paint()..style = ui.PaintingStyle.fill;

  bool containsPosition(Vector2 worldPos) {
    return worldPos.distanceToSquared(position) <= radius * radius;
  }

  void _rebuildLabelPainter({required bool active}) {
    _labelActive = active;
    final rateText = regenPerSecond.toStringAsFixed(0);
    final label = active
        ? 'ENERGY CIRCLE (+$rateText/s ACTIVE)'
        : 'ENERGY CIRCLE (+$rateText/s)';
    _labelPainter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: active ? const Color(0xFFE0F2FE) : const Color(0xFF7DD3FC),
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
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

  @override
  void update(double dt) {
    super.update(dt);
    _time += dt;
    if (_labelActive != isHeroInside) {
      _rebuildLabelPainter(active: isHeroInside);
    }
  }

  @override
  void render(ui.Canvas canvas) {
    final vis = visibleRectGetter();
    final pad = radius + 80.0;
    if (position.x < vis.left - pad ||
        position.x > vis.right + pad ||
        position.y < vis.top - pad ||
        position.y > vis.bottom + pad) {
      return;
    }

    final pulse = 1.0 + math.sin(_time * (isHeroInside ? 7.0 : 3.2)) * 0.04;

    // Ground glow disc
    canvas.drawCircle(
      ui.Offset.zero,
      radius * (isHeroInside ? 1.24 : 1.18) * pulse,
      isHeroInside ? _activeGlowPaint : _idleGlowPaint,
    );

    // Exact activation boundary circle
    _outerRingPaint
      ..strokeWidth = isHeroInside ? 3.2 : 2.2
      ..color = isHeroInside
          ? const Color(0xEEBAE6FD)
          : const Color(0xAA38BDF8);
    canvas.drawCircle(ui.Offset.zero, radius, _outerRingPaint);

    // Rotating arcane arcs inside the circle
    final innerR = radius * 0.74;
    final innerRect = ui.Rect.fromCircle(center: ui.Offset.zero, radius: innerR);
    _innerArcPaint.color = isHeroInside
        ? const Color(0xFFF0F9FF)
        : const Color(0xCC7DD3FC);
    final spinSpeed = isHeroInside ? 2.6 : 1.1;
    for (var i = 0; i < 4; i++) {
      final start = _time * spinSpeed + i * (math.pi * 0.5);
      canvas.drawArc(innerRect, start, math.pi * 0.28, false, _innerArcPaint);
    }

    // Counter-rotating rune ticks along the outer ring
    _runeTickPaint.color = isHeroInside
        ? const Color(0xCC38BDF8)
        : const Color(0x770EA5E9);
    for (var i = 0; i < 8; i++) {
      final a = -_time * 0.65 + i * (math.pi * 0.25);
      final cosA = math.cos(a);
      final sinA = math.sin(a);
      canvas.drawLine(
        ui.Offset(cosA * (radius * 0.84), sinA * (radius * 0.84)),
        ui.Offset(cosA * (radius * 0.96), sinA * (radius * 0.96)),
        _runeTickPaint,
      );
    }

    // Rising arcane energy motes (stronger & faster while hero is charging)
    final moteCount = isHeroInside ? 8 : 4;
    for (var i = 0; i < moteCount; i++) {
      final cycle = (_time * (isHeroInside ? 1.35 : 0.65) + i / moteCount) % 1.0;
      final angle = i * (2 * math.pi / moteCount) + _time * 0.8;
      final radial = radius * (0.25 + 0.55 * (1.0 - cycle * 0.5));
      final mx = math.cos(angle) * radial;
      final my = math.sin(angle) * radial * 0.7 - cycle * (isHeroInside ? 52.0 : 28.0);
      final alpha = (1.0 - cycle).clamp(0.0, 1.0) * (isHeroInside ? 0.95 : 0.55);
      _motePaint.color = const Color(0xFFBAE6FD).withValues(alpha: alpha);
      canvas.drawCircle(ui.Offset(mx, my), isHeroInside ? 3.2 : 2.2, _motePaint);
    }

    _labelPainter.paint(
      canvas,
      Offset(
        -_labelPainter.width * 0.5,
        -radius - 20.0 + math.sin(_time * 2.8) * 2.0,
      ),
    );
  }
}
