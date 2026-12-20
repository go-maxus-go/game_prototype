import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../../config/game_config.dart';

/// Race Track surface supporting two selectable layouts:
/// - [RaceTrackLayout.vertical20k]: a 20,000 px vertical straightaway running
///   South → North so the player can test `W + A/D` Quake 3 strafe-pumping
///   comfortably with 1k..20k distance markers.
/// - [RaceTrackLayout.circuit]: a non-circular closed technical circuit with
///   long straight, fast sweeper, S-chicane, tight hairpin & double-apex corner.
class RaceTrackComponent extends PositionComponent {
  RaceTrackComponent({
    required this.arenaWidth,
    required this.arenaHeight,
    required this.trackHalfWidth,
    required this.visibleRectGetter,
    this.layout = RaceTrackLayout.circuit,
  }) : super(position: Vector2.zero(), priority: -40000) {
    _initPaints();
    if (layout == RaceTrackLayout.vertical20k) {
      _buildVerticalTrack();
    } else {
      _buildCircuitSpline();
    }
  }

  final double arenaWidth;
  final double arenaHeight;
  final double trackHalfWidth;
  final ui.Rect Function() visibleRectGetter;
  final RaceTrackLayout layout;

  late final List<Vector2> _centerline;
  List<Vector2> get centerline => _centerline;

  late final Vector2 startLinePosition;
  late final double startHeadingRadians;

  // Vertical track geometry
  double _vertCenterX = 0.0;
  double _vertStartY = 0.0;
  double _vertFinishY = 0.0;
  double get verticalTrackLength => (_vertStartY - _vertFinishY).abs();
  final Map<int, TextPainter> _distanceMarkerPainters = <int, TextPainter>{};

  final ui.Path _trackPath = ui.Path();
  final ui.Path _chevronPath = ui.Path();

  late final ui.Paint _gravelShoulderPaint;
  late final ui.Paint _curbOuterPaint;
  late final ui.Paint _asphaltPaint;
  late final ui.Paint _laneBorderPaint;
  late final ui.Paint _centerDashPaint;
  static final ui.Paint _gravelFillPaint = ui.Paint()
    ..color = const ui.Color(0x994B4237);
  static final ui.Paint _curbWhiteFillPaint = ui.Paint()
    ..color = const ui.Color(0xCCE2E8F0);
  static final ui.Paint _asphaltFillPaint = ui.Paint()
    ..color = const ui.Color(0xFF232730);
  static final ui.Paint _laneInnerFillPaint = ui.Paint()
    ..color = const ui.Color(0xFF2C313D);
  static final ui.Paint _chevronPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 4.0
    ..strokeCap = ui.StrokeCap.round
    ..strokeJoin = ui.StrokeJoin.round
    ..color = const ui.Color(0x4438BDF8);
  static final ui.Paint _whitePaint = ui.Paint()
    ..color = const ui.Color(0xDDE2E8F0);
  static final ui.Paint _blackPaint = ui.Paint()
    ..color = const ui.Color(0xEE0F172A);
  static final ui.Paint _curbRedPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 10.0
    ..strokeCap = ui.StrokeCap.butt
    ..color = const ui.Color(0xBBE11D48);
  static final ui.Paint _markerLinePaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..color = const ui.Color(0x5538BDF8);

  /// Normalized control points defining a non-circular technical circuit:
  /// long bottom straight -> right sweeper -> top S-chicane -> top-left hairpin -> left bend.
  static const List<(double, double)> _controlPointsNorm = [
    (0.22, 0.82), // Main straight start
    (0.50, 0.82), // Mid main straight
    (0.76, 0.82), // End main straight / heavy braking zone
    (0.88, 0.70), // Wide right sweeper entry
    (0.86, 0.48), // Sweeper apex
    (0.74, 0.30), // Sweeper exit
    (0.62, 0.20), // S-chicane entry
    (0.52, 0.34), // S-chicane south dip
    (0.40, 0.18), // S-chicane north peak
    (0.22, 0.22), // Hairpin approach
    (0.13, 0.34), // Tight hairpin apex
    (0.28, 0.48), // Hairpin exit
    (0.16, 0.62), // Mid-speed double-apex bend
    (0.14, 0.74), // Final corner onto main straight
  ];

  void _initPaints() {
    final trackWidth = trackHalfWidth * 2.0;
    _gravelShoulderPaint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = trackWidth + 46.0
      ..strokeJoin = ui.StrokeJoin.round
      ..strokeCap = ui.StrokeCap.round
      ..color = const ui.Color(0x994B4237);

    _curbOuterPaint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = trackWidth + 16.0
      ..strokeJoin = ui.StrokeJoin.round
      ..strokeCap = ui.StrokeCap.round
      ..color = const ui.Color(0xCCE2E8F0);

    _asphaltPaint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = trackWidth
      ..strokeJoin = ui.StrokeJoin.round
      ..strokeCap = ui.StrokeCap.round
      ..color = const ui.Color(0xFF232730);

    _laneBorderPaint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = trackWidth - 10.0
      ..strokeJoin = ui.StrokeJoin.round
      ..strokeCap = ui.StrokeCap.round
      ..color = const ui.Color(0xFF2C313D);

    _centerDashPaint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..strokeCap = ui.StrokeCap.round
      ..color = const ui.Color(0x44F8FAFC);
  }

  void _buildVerticalTrack() {
    _vertCenterX = arenaWidth * 0.5;
    _vertFinishY = 400.0;
    _vertStartY = math.max(_vertFinishY + 1000.0, arenaHeight - 400.0);

    startLinePosition = Vector2(_vertCenterX, _vertStartY);
    startHeadingRadians = -math.pi * 0.5; // Facing straight North (W)!

    _centerline = List<Vector2>.unmodifiable([
      Vector2(_vertCenterX, _vertStartY),
      Vector2(_vertCenterX, _vertFinishY),
    ]);
  }

  void _buildCircuitSpline() {
    final pts = [
      for (final p in _controlPointsNorm)
        Vector2(p.$1 * arenaWidth, p.$2 * arenaHeight),
    ];

    const samplesPerSegment = 18;
    final sampled = <Vector2>[];
    final n = pts.length;

    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n];
      final p1 = pts[i];
      final p2 = pts[(i + 1) % n];
      final p3 = pts[(i + 2) % n];
      for (var s = 0; s < samplesPerSegment; s++) {
        final t = s / samplesPerSegment;
        sampled.add(_catmullRom(p0, p1, p2, p3, t));
      }
    }
    _centerline = List<Vector2>.unmodifiable(sampled);

    // Start line sits early on the long main straight facing East
    startLinePosition = Vector2(arenaWidth * 0.32, arenaHeight * 0.82);
    startHeadingRadians = 0.0;

    // Pre-bake closed spline path
    _trackPath.reset();
    _trackPath.moveTo(_centerline.first.x, _centerline.first.y);
    for (var i = 1; i < _centerline.length; i++) {
      _trackPath.lineTo(_centerline[i].x, _centerline[i].y);
    }
    _trackPath.close();

    // Pre-bake directional chevrons spaced along the track
    _chevronPath.reset();
    const chevronEvery = 14;
    for (var i = 0; i < _centerline.length; i += chevronEvery) {
      final a = _centerline[i];
      final b = _centerline[(i + 1) % _centerline.length];
      final ang = math.atan2(b.y - a.y, b.x - a.x);
      final cosA = math.cos(ang);
      final sinA = math.sin(ang);
      final nx = -sinA;
      final ny = cosA;
      const tipFwd = 18.0;
      const tailBack = -12.0;
      const wingHalf = 22.0;
      _chevronPath
        ..moveTo(
          a.x + cosA * tailBack + nx * wingHalf,
          a.y + sinA * tailBack + ny * wingHalf,
        )
        ..lineTo(a.x + cosA * tipFwd, a.y + sinA * tipFwd)
        ..lineTo(
          a.x + cosA * tailBack - nx * wingHalf,
          a.y + sinA * tailBack - ny * wingHalf,
        );
    }
  }

  static Vector2 _catmullRom(
    Vector2 p0,
    Vector2 p1,
    Vector2 p2,
    Vector2 p3,
    double t,
  ) {
    final t2 = t * t;
    final t3 = t2 * t;
    final x =
        0.5 *
        ((2.0 * p1.x) +
            (-p0.x + p2.x) * t +
            (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * t2 +
            (-p0.x + 3.0 * p1.x - 3.0 * p2.x + p3.x) * t3);
    final y =
        0.5 *
        ((2.0 * p1.y) +
            (-p0.y + p2.y) * t +
            (2.0 * p0.y - 5.0 * p1.y + 4.0 * p2.y - p3.y) * t2 +
            (-p0.y + 3.0 * p1.y - 3.0 * p2.y + p3.y) * t3);
    return Vector2(x, y);
  }

  /// Minimum Euclidean distance from [worldPos] to the track centerline.
  double distanceToCenterline(Vector2 worldPos) {
    if (layout == RaceTrackLayout.vertical20k) {
      final dx = worldPos.x - _vertCenterX;
      final clampedY = worldPos.y.clamp(_vertFinishY, _vertStartY);
      final dy = worldPos.y - clampedY;
      return math.sqrt(dx * dx + dy * dy);
    }

    final px = worldPos.x;
    final py = worldPos.y;
    var bestSq = double.infinity;
    final n = _centerline.length;
    for (var i = 0; i < n; i++) {
      final a = _centerline[i];
      final b = _centerline[(i + 1) % n];
      final abx = b.x - a.x;
      final aby = b.y - a.y;
      final abLenSq = abx * abx + aby * aby;
      final t = abLenSq <= 1e-6
          ? 0.0
          : (((px - a.x) * abx + (py - a.y) * aby) / abLenSq).clamp(0.0, 1.0);
      final cx = a.x + abx * t;
      final cy = a.y + aby * t;
      final dx = px - cx;
      final dy = py - cy;
      final dSq = dx * dx + dy * dy;
      if (dSq < bestSq) bestSq = dSq;
    }
    return math.sqrt(bestSq);
  }

  /// Returns true when [worldPos] is on the paved asphalt track surface.
  bool isOnTrack(Vector2 worldPos) {
    if (layout == RaceTrackLayout.vertical20k) {
      return (worldPos.x - _vertCenterX).abs() <= trackHalfWidth &&
          worldPos.y >= _vertFinishY - 40.0 &&
          worldPos.y <= _vertStartY + 40.0;
    }
    return distanceToCenterline(worldPos) <= trackHalfWidth;
  }

  TextPainter _distancePainter(int distPx) {
    return _distanceMarkerPainters.putIfAbsent(distPx, () {
      final label = distPx == 0
          ? 'START  (W + A/D ↑)'
          : '${(distPx / 1000).toStringAsFixed(0)}k px';
      return TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Color(0x997DD3FC),
            fontSize: 16.0,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  @override
  void render(ui.Canvas canvas) {
    if (layout == RaceTrackLayout.vertical20k) {
      _renderVerticalTrack(canvas);
    } else {
      _renderCircuitTrack(canvas);
    }
  }

  void _renderVerticalTrack(ui.Canvas canvas) {
    final vis = visibleRectGetter();
    final cx = _vertCenterX;
    final topY = math.max(_vertFinishY - 60.0, vis.top - 80.0);
    final botY = math.min(_vertStartY + 60.0, vis.bottom + 80.0);
    if (botY <= topY) return;

    // 1. Gravel shoulders, white curb border, asphalt surface (strictly viewport-culled!)
    canvas.drawRect(
      ui.Rect.fromLTRB(
        cx - trackHalfWidth - 23.0,
        topY,
        cx + trackHalfWidth + 23.0,
        botY,
      ),
      _gravelFillPaint,
    );
    canvas.drawRect(
      ui.Rect.fromLTRB(
        cx - trackHalfWidth - 8.0,
        topY,
        cx + trackHalfWidth + 8.0,
        botY,
      ),
      _curbWhiteFillPaint,
    );
    canvas.drawRect(
      ui.Rect.fromLTRB(cx - trackHalfWidth, topY, cx + trackHalfWidth, botY),
      _asphaltFillPaint,
    );
    canvas.drawRect(
      ui.Rect.fromLTRB(
        cx - trackHalfWidth + 5.0,
        topY,
        cx + trackHalfWidth - 5.0,
        botY,
      ),
      _laneInnerFillPaint,
    );

    // 2. Red alternating curbs + dashed centerline (only visible Y window!)
    const double segStep = 64.0;
    final firstSeg = ((topY / segStep).floor()) * segStep;
    final leftCurbX = cx - trackHalfWidth - 3.0;
    final rightCurbX = cx + trackHalfWidth + 3.0;
    for (double y = firstSeg; y < botY; y += segStep * 2.0) {
      final y0 = math.max(topY, y);
      final y1 = math.min(botY, y + segStep);
      if (y1 <= y0) continue;
      canvas.drawLine(ui.Offset(leftCurbX, y0), ui.Offset(leftCurbX, y1), _curbRedPaint);
      canvas.drawLine(ui.Offset(rightCurbX, y0), ui.Offset(rightCurbX, y1), _curbRedPaint);
      canvas.drawLine(ui.Offset(cx, y0), ui.Offset(cx, y1), _centerDashPaint);
    }

    // 3. Upward directional chevrons every 260 px
    const double chevStep = 260.0;
    final firstChev = ((topY / chevStep).floor()) * chevStep;
    for (double y = firstChev; y <= botY; y += chevStep) {
      if (y < _vertFinishY || y > _vertStartY) continue;
      final p = ui.Path()
        ..moveTo(cx - 26.0, y + 14.0)
        ..lineTo(cx, y - 14.0)
        ..lineTo(cx + 26.0, y + 14.0);
      canvas.drawPath(p, _chevronPaint);
    }

    // 4. Distance markers every 1,000 px along the 20,000 px straightaway
    const int markerInterval = 1000;
    final maxDist = (_vertStartY - _vertFinishY).round();
    final minVisibleDist = math.max(0, (_vertStartY - botY).floor());
    final maxVisibleDist = math.min(maxDist, (_vertStartY - topY).ceil());
    final firstDist = (minVisibleDist ~/ markerInterval) * markerInterval;
    for (int d = firstDist; d <= maxVisibleDist; d += markerInterval) {
      final my = _vertStartY - d;
      canvas.drawLine(
        ui.Offset(cx - trackHalfWidth + 8.0, my),
        ui.Offset(cx + trackHalfWidth - 8.0, my),
        _markerLinePaint,
      );
      final tp = _distancePainter(d);
      tp.paint(canvas, Offset(cx - tp.width * 0.5, my - tp.height - 6.0));
    }

    // 5. Horizontal checkered Start & Finish lines
    _drawHorizontalCheckeredLine(canvas, vis, cx, _vertStartY);
    _drawHorizontalCheckeredLine(canvas, vis, cx, _vertFinishY);
  }

  void _drawHorizontalCheckeredLine(
    ui.Canvas canvas,
    ui.Rect vis,
    double cx,
    double lineY,
  ) {
    if (lineY < vis.top - 50.0 || lineY > vis.bottom + 50.0) return;
    const rows = 2;
    const cellSize = 18.0;
    final cols = ((trackHalfWidth * 2.0) / cellSize).floor();
    final leftX = cx - (cols * cellSize * 0.5);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final isWhite = (r + c).isEven;
        canvas.drawRect(
          ui.Rect.fromLTWH(
            leftX + c * cellSize,
            lineY - cellSize + r * cellSize,
            cellSize,
            cellSize,
          ),
          isWhite ? _whitePaint : _blackPaint,
        );
      }
    }
  }

  void _renderCircuitTrack(ui.Canvas canvas) {
    final vis = visibleRectGetter();

    // 1. Gravel shoulder + crisp white curb edge + dark asphalt road
    canvas.drawPath(_trackPath, _gravelShoulderPaint);
    canvas.drawPath(_trackPath, _curbOuterPaint);
    canvas.drawPath(_trackPath, _asphaltPaint);
    canvas.drawPath(_trackPath, _laneBorderPaint);

    // 2. Red alternating curb dashes along visible track segments
    final pad = trackHalfWidth + 60.0;
    final n = _centerline.length;
    for (var i = 0; i < n; i += 2) {
      final a = _centerline[i];
      if (a.x < vis.left - pad ||
          a.x > vis.right + pad ||
          a.y < vis.top - pad ||
          a.y > vis.bottom + pad) {
        continue;
      }
      final b = _centerline[(i + 1) % n];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len < 0.01) continue;
      final nx = -dy / len;
      final ny = dx / len;
      final curbOffset = trackHalfWidth + 3.0;
      canvas.drawLine(
        ui.Offset(a.x + nx * curbOffset, a.y + ny * curbOffset),
        ui.Offset(b.x + nx * curbOffset, b.y + ny * curbOffset),
        _curbRedPaint,
      );
      canvas.drawLine(
        ui.Offset(a.x - nx * curbOffset, a.y - ny * curbOffset),
        ui.Offset(b.x - nx * curbOffset, b.y - ny * curbOffset),
        _curbRedPaint,
      );
      canvas.drawLine(
        ui.Offset(a.x, a.y),
        ui.Offset(b.x, b.y),
        _centerDashPaint,
      );
    }

    // 3. Painted directional chevrons
    canvas.drawPath(_chevronPath, _chevronPaint);

    // 4. Start / Finish checkered stripe across the main straight
    final sx = startLinePosition.x;
    final sy = startLinePosition.y;
    if (sx >= vis.left - 80 &&
        sx <= vis.right + 80 &&
        sy >= vis.top - trackHalfWidth - 40 &&
        sy <= vis.bottom + trackHalfWidth + 40) {
      const cols = 2;
      const cellSize = 18.0;
      final rows = ((trackHalfWidth * 2.0) / cellSize).floor();
      final topY = sy - (rows * cellSize * 0.5);
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final isWhite = (r + c).isEven;
          canvas.drawRect(
            ui.Rect.fromLTWH(
              sx - cellSize + c * cellSize,
              topY + r * cellSize,
              cellSize,
              cellSize,
            ),
            isWhite ? _whitePaint : _blackPaint,
          );
        }
      }
    }
  }
}
