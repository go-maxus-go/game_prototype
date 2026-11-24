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
  int _cachedAlphaStep = -1;

  TextPainter _painterForAlphaStep(int alphaStep) {
    if (_cachedPainter != null && _cachedAlphaStep == alphaStep) {
      return _cachedPainter!;
    }
    _cachedAlphaStep = alphaStep;
    final alpha = alphaStep / 5.0;
    _cachedPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color.withValues(alpha: alpha),
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          shadows: [
            Shadow(
              color: Color.fromRGBO(0, 0, 0, 0.90 * alpha),
              offset: const Offset(1.5, 1.5),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return _cachedPainter!;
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
    final alphaStep = (alpha * 5.0).round().clamp(1, 5);
    final scale = t < 0.15 ? (0.85 + 0.3 * (t / 0.15)) : 1.0;

    final tp = _painterForAlphaStep(alphaStep);
    final offset = Offset(-tp.width * 0.5, -tp.height * 0.5);
    if (scale != 1.0) {
      canvas.save();
      canvas.scale(scale, scale);
      tp.paint(canvas, offset);
      canvas.restore();
    } else {
      tp.paint(canvas, offset);
    }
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
  }) : _tintPaint = tint == null
           ? null
           : (ui.Paint()
               ..filterQuality = ui.FilterQuality.none
               ..colorFilter = ui.ColorFilter.mode(
                 tint,
                 ui.BlendMode.modulate,
               )),
       super(
         position: worldPos.clone(),
         size: renderSize,
         anchor: Anchor.center,
         priority: 90000,
       );

  static final ui.Paint _defaultPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;

  final ui.Image sheet;
  final int frameCount;
  final double frameWidth;
  final double frameHeight;
  final double duration;
  final Color? tint;
  final ui.Paint? _tintPaint;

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
    canvas.drawImageRect(sheet, src, dst, _tintPaint ?? _defaultPaint);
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

  static final ui.Paint _strokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke;
  static final ui.Paint _roundStrokePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeCap = ui.StrokeCap.round;
  static final ui.Paint _fillPaint = ui.Paint()..style = ui.PaintingStyle.fill;
  static final ui.Path _wavePath = ui.Path();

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
        _strokePaint
          ..strokeWidth = 10.0 * fade + 2.0
          ..color = const Color(0xFF67E8F9).withValues(alpha: 0.75 * fade);
        canvas.drawCircle(ui.Offset.zero, curR, _strokePaint);

        _strokePaint
          ..strokeWidth = 4.0
          ..color = const Color(0xFFE0F2FE).withValues(alpha: 0.9 * fade);
        final innerRect = ui.Rect.fromCircle(
          center: ui.Offset.zero,
          radius: curR * 0.88,
        );
        for (var i = 0; i < 4; i++) {
          final startA = t * 9.0 + i * (math.pi * 0.5);
          canvas.drawArc(
            innerRect,
            startA,
            math.pi * 0.32,
            false,
            _strokePaint,
          );
        }

      case ShockwaveStyle.hammerSlam:
        final curR = radius * (0.25 + 0.75 * Curves.easeOutCubic.transform(t));
        _fillPaint.color = const Color(0xFFF59E0B)
            .withValues(alpha: 0.24 * fade);
        canvas.drawCircle(ui.Offset.zero, curR, _fillPaint);

        _strokePaint
          ..strokeWidth = 8.0 * fade + 2.0
          ..color = const Color(0xFFFBBF24).withValues(alpha: 0.9 * fade);
        canvas.drawCircle(ui.Offset.zero, curR, _strokePaint);

        // Radial ground cracks
        _strokePaint
          ..strokeWidth = 2.5
          ..color = const Color(0xFFFEF3C7).withValues(alpha: 0.8 * fade);
        final r1 = curR * 0.2;
        final r2 = curR * 0.96;
        for (var i = 0; i < 8; i++) {
          final a = i * (math.pi * 0.25) + 0.2;
          final cosA = math.cos(a);
          final sinA = math.sin(a);
          canvas.drawLine(
            ui.Offset(cosA * r1, sinA * r1),
            ui.Offset(cosA * r2, sinA * r2),
            _strokePaint,
          );
        }

      case ShockwaveStyle.spearPierce:
        canvas.save();
        canvas.rotate(angleRadians);
        final len = radius * (0.4 + 0.65 * Curves.easeOutQuart.transform(t));
        _roundStrokePaint
          ..strokeWidth = 14.0 * fade + 2.0
          ..color = const Color(0xFF34D399).withValues(alpha: 0.72 * fade);
        canvas.drawLine(
          const ui.Offset(12, 0),
          ui.Offset(len, 0),
          _roundStrokePaint,
        );

        _roundStrokePaint
          ..strokeWidth = 4.5 * fade + 1.0
          ..color = const Color(0xFFECFDF5).withValues(alpha: 0.95 * fade);
        canvas.drawLine(
          const ui.Offset(8, 0),
          ui.Offset(len + 10, 0),
          _roundStrokePaint,
        );

        // Chevron pushback waves along shaft
        _strokePaint
          ..strokeWidth = 3.0
          ..color = const Color(0xFF6EE7B7).withValues(alpha: 0.85 * fade);
        final halfY = 16.0 * fade;
        for (final frac in const [0.45, 0.72, 0.95]) {
          final wx = len * frac;
          _wavePath
            ..reset()
            ..moveTo(wx - 12, -halfY)
            ..lineTo(wx + 6, 0)
            ..lineTo(wx - 12, halfY);
          canvas.drawPath(_wavePath, _strokePaint);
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
    this.duration = 0.18,
  }) : super(position: worldPos.clone(), priority: worldPos.y.round() - 2);

  static const ui.Rect _dstRect = ui.Rect.fromLTWH(-74.0, -88.8, 148.0, 148.0);
  static final ui.Paint _ghostPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;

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
    // Pure alpha-modulated drawImageRect (zero per-frame ColorFilter allocations!)
    _ghostPaint.color = Color.fromRGBO(255, 255, 255, 0.36 * fade);
    canvas.drawImageRect(sheet, srcRect, _dstRect, _ghostPaint);
  }
}
