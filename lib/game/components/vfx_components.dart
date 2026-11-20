import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

class FloatingTextComponent extends PositionComponent {
  FloatingTextComponent({
    required Vector2 worldPos,
    required this.text,
    required this.color,
    this.fontSize = 15.0,
    this.duration = 0.75,
    this.riseDistance = 36.0,
  }) : _startPos = worldPos.clone(),
       super(position: worldPos.clone(), priority: 100000);

  final String text;
  final Color color;
  final double fontSize;
  final double duration;
  final double riseDistance;
  final Vector2 _startPos;

  double _elapsed = 0.0;
  TextPainter? _cachedPainter;

  TextPainter get _painter {
    return _cachedPainter ??= (TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          shadows: const [
            Shadow(
              color: Color(0xEE000000),
              offset: Offset(1.5, 1.5),
              blurRadius: 3.0,
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout());
  }

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt;
    if (_elapsed >= duration) {
      removeFromParent();
      return;
    }
    final t = (_elapsed / duration).clamp(0.0, 1.0);
    final easeOut = 1.0 - math.pow(1.0 - t, 2.2);
    position.setValues(_startPos.x, _startPos.y - riseDistance * easeOut);
  }

  @override
  void render(ui.Canvas canvas) {
    final t = (_elapsed / duration).clamp(0.0, 1.0);
    final alpha = t < 0.65 ? 1.0 : ((1.0 - t) / 0.35).clamp(0.0, 1.0);
    final scale = t < 0.15 ? (0.85 + 0.3 * (t / 0.15)) : 1.0;

    final tp = _painter;
    final offset = Offset(-tp.width * 0.5, -tp.height * 0.5);
    canvas.save();
    if (scale != 1.0) canvas.scale(scale, scale);
    if (alpha < 0.99) {
      canvas.saveLayer(
        ui.Rect.fromLTWH(offset.dx - 4, offset.dy - 4, tp.width + 8, tp.height + 8),
        ui.Paint()..color = ui.Color.fromRGBO(255, 255, 255, alpha),
      );
      tp.paint(canvas, offset);
      canvas.restore();
    } else {
      tp.paint(canvas, offset);
    }
    canvas.restore();
  }
}

class SpriteSheetBurstVfx extends PositionComponent {
  SpriteSheetBurstVfx({
    required this.sheet,
    required this.frameCount,
    required this.frameWidth,
    required this.frameHeight,
    required Vector2 worldPos,
    required Vector2 renderSize,
    this.duration = 0.32,
    this.tint,
  }) : super(
         position: worldPos.clone(),
         size: renderSize,
         anchor: Anchor.center,
         priority: 90000,
       );

  final ui.Image sheet;
  final int frameCount;
  final double frameWidth;
  final double frameHeight;
  final double duration;
  final Color? tint;

  double _elapsed = 0.0;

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
    final t = (_elapsed / duration).clamp(0.0, 0.999);
    final frame = (t * frameCount).floor().clamp(0, frameCount - 1);
    final src = ui.Rect.fromLTWH(
      frame * frameWidth,
      0,
      frameWidth,
      frameHeight,
    );
    final dst = ui.Rect.fromLTWH(0, 0, size.x, size.y);
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.none;
    if (tint != null) {
      paint.colorFilter = ui.ColorFilter.mode(tint!, ui.BlendMode.modulate);
    }
    canvas.drawImageRect(sheet, src, dst, paint);
  }
}

enum ShockwaveStyle { swordWhirlwind, hammerSlam, spearPierce }

class SpecialAttackVfx extends PositionComponent {
  SpecialAttackVfx({
    required Vector2 origin,
    required this.radius,
    required this.style,
    this.angleRadians = 0.0,
    this.duration = 0.38,
  }) : super(position: origin.clone(), priority: 85000);

  final double radius;
  final ShockwaveStyle style;
  final double angleRadians;
  final double duration;
  double _elapsed = 0.0;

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

    switch (style) {
      case ShockwaveStyle.swordWhirlwind:
        final curR = radius * (0.45 + 0.55 * math.sqrt(t));
        final ringPaint = ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 10.0 * fade + 2.0
          ..color = const Color(0xFF67E8F9).withValues(alpha: 0.75 * fade);
        canvas.drawCircle(ui.Offset.zero, curR, ringPaint);

        final innerPaint = ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 4.0
          ..color = const Color(0xFFE0F2FE).withValues(alpha: 0.9 * fade);
        for (var i = 0; i < 4; i++) {
          final startA = t * 9.0 + i * (math.pi * 0.5);
          canvas.drawArc(
            ui.Rect.fromCircle(center: ui.Offset.zero, radius: curR * 0.88),
            startA,
            math.pi * 0.32,
            false,
            innerPaint,
          );
        }

      case ShockwaveStyle.hammerSlam:
        final curR = radius * (0.25 + 0.75 * Curves.easeOutCubic.transform(t));
        final fillPaint = ui.Paint()
          ..style = ui.PaintingStyle.fill
          ..color = const Color(0xFFF59E0B).withValues(alpha: 0.24 * fade);
        canvas.drawCircle(ui.Offset.zero, curR, fillPaint);

        final ringPaint = ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 8.0 * fade + 2.0
          ..color = const Color(0xFFFBBF24).withValues(alpha: 0.9 * fade);
        canvas.drawCircle(ui.Offset.zero, curR, ringPaint);

        // Radial ground cracks
        final crackPaint = ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = const Color(0xFFFEF3C7).withValues(alpha: 0.8 * fade);
        for (var i = 0; i < 8; i++) {
          final a = i * (math.pi * 0.25) + 0.2;
          final r1 = curR * 0.2;
          final r2 = curR * 0.96;
          canvas.drawLine(
            ui.Offset(math.cos(a) * r1, math.sin(a) * r1),
            ui.Offset(math.cos(a) * r2, math.sin(a) * r2),
            crackPaint,
          );
        }

      case ShockwaveStyle.spearPierce:
        canvas.save();
        canvas.rotate(angleRadians);
        final len = radius * (0.4 + 0.65 * Curves.easeOutQuart.transform(t));
        final beamPaint = ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeCap = ui.StrokeCap.round
          ..strokeWidth = 14.0 * fade + 2.0
          ..color = const Color(0xFF34D399).withValues(alpha: 0.72 * fade);
        canvas.drawLine(const ui.Offset(12, 0), ui.Offset(len, 0), beamPaint);

        final corePaint = ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeCap = ui.StrokeCap.round
          ..strokeWidth = 4.5 * fade + 1.0
          ..color = const Color(0xFFECFDF5).withValues(alpha: 0.95 * fade);
        canvas.drawLine(
          const ui.Offset(8, 0),
          ui.Offset(len + 10, 0),
          corePaint,
        );

        // Chevron pushback waves along shaft
        final wavePaint = ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..color = const Color(0xFF6EE7B7).withValues(alpha: 0.85 * fade);
        for (final frac in [0.45, 0.72, 0.95]) {
          final wx = len * frac;
          final path = ui.Path()
            ..moveTo(wx - 12, -16 * fade)
            ..lineTo(wx + 6, 0)
            ..lineTo(wx - 12, 16 * fade);
          canvas.drawPath(path, wavePaint);
        }
        canvas.restore();
    }
  }
}

class DashGhostVfx extends PositionComponent {
  DashGhostVfx({
    required this.sheet,
    required this.srcRect,
    required Vector2 worldPos,
    required this.ghostColor,
    this.duration = 0.20,
  }) : super(position: worldPos.clone(), priority: worldPos.y.round() - 2);

  final ui.Image sheet;
  final ui.Rect srcRect;
  final Color ghostColor;
  final double duration;
  double _elapsed = 0.0;

  @override
  void update(double dt) {
    super.update(dt);
    _elapsed += dt;
    if (_elapsed >= duration) removeFromParent();
  }

  @override
  void render(ui.Canvas canvas) {
    final fade = (1.0 - (_elapsed / duration)).clamp(0.0, 1.0);
    const drawW = 148.0;
    const drawH = 148.0;
    final dst = ui.Rect.fromLTWH(-drawW * 0.5, -drawH * 0.60, drawW, drawH);
    final paint = ui.Paint()
      ..colorFilter = ui.ColorFilter.mode(
        ghostColor.withValues(alpha: 0.42 * fade),
        ui.BlendMode.srcATop,
      )
      ..color = Color.fromRGBO(255, 255, 255, 0.42 * fade);
    canvas.drawImageRect(sheet, srcRect, dst, paint);
  }
}
