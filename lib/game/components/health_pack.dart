import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';

enum DropPickupKind { health, energy }

/// Collectible health or energy pack dropped by defeated monsters in the Battle Room.
class HealthPackComponent extends PositionComponent {
  HealthPackComponent({
    required Vector2 worldPos,
    required this.visibleRectGetter,
    required this.heroPosGetter,
    required this.heroRadiusGetter,
    required this.onTryCollect,
    this.kind = DropPickupKind.health,
    this.onExpired,
    this.pickupRadius = 22.0,
    this.lifetimeSeconds = 45.0,
  }) : super(position: worldPos.clone()) {
    priority = position.y.round();
  }

  final DropPickupKind kind;

  final ui.Rect Function() visibleRectGetter;
  final Vector2 Function() heroPosGetter;
  final double Function() heroRadiusGetter;

  /// Returns true when the hero consumed the health pack (e.g. hero was below max HP).
  final bool Function(HealthPackComponent pack) onTryCollect;
  final void Function(HealthPackComponent pack)? onExpired;

  final double pickupRadius;
  final double lifetimeSeconds;

  double _age = 0.0;
  bool _collected = false;

  bool get isCollected => _collected;

  // Cached Paints to avoid per-frame allocations in the Battle Room
  static final ui.Paint _shadowPaint = ui.Paint()
    ..color = const ui.Color(0x66000000);
  static final ui.Paint _outerGlowPaint = ui.Paint()
    ..color = const ui.Color(0x44EF4444);
  static final ui.Paint _ringPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..color = const ui.Color(0xAAFCA5A5);
  static final ui.Paint _boxFillPaint = ui.Paint()
    ..color = const ui.Color(0xFFDC2626);
  static final ui.Paint _boxHighlightPaint = ui.Paint()
    ..color = const ui.Color(0x55FFFFFF);
  static final ui.Paint _boxBorderPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..color = const ui.Color(0xFFFEF2F2);
  static final ui.Paint _crossPaint = ui.Paint()
    ..color = const ui.Color(0xFFFFFFFF);

  // Cached Paints for Energy drops
  static final ui.Paint _energyOuterGlowPaint = ui.Paint()
    ..color = const ui.Color(0x4438BDF8);
  static final ui.Paint _energyRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..color = const ui.Color(0xAA7DD3FC);
  static final ui.Paint _energyFillPaint = ui.Paint()
    ..color = const ui.Color(0xFF0284C7);
  static final ui.Paint _energyBorderPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..color = const ui.Color(0xFFE0F2FE);
  static final ui.Paint _energyBoltPaint = ui.Paint()
    ..color = const ui.Color(0xFFFEF08A);
  static final ui.Path _boltPath = ui.Path();

  bool isWithinPickupRange(Vector2 heroPos, double heroRadius) {
    final reach = pickupRadius + heroRadius;
    return position.distanceToSquared(heroPos) <= reach * reach;
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_collected) return;

    _age += dt;
    if (_age >= lifetimeSeconds) {
      _collected = true;
      onExpired?.call(this);
      removeFromParent();
      return;
    }

    if (isWithinPickupRange(heroPosGetter(), heroRadiusGetter())) {
      if (onTryCollect(this)) {
        _collected = true;
        removeFromParent();
      }
    }
  }

  @override
  void render(ui.Canvas canvas) {
    if (_collected) return;

    // Viewport culling (skip off-screen drops)
    final vis = visibleRectGetter();
    if (position.x < vis.left - 48 ||
        position.x > vis.right + 48 ||
        position.y < vis.top - 48 ||
        position.y > vis.bottom + 48) {
      return;
    }

    // Subtle blink during the last 5 seconds before despawning
    final remaining = lifetimeSeconds - _age;
    if (remaining < 5.0 && ((_age * 8.0).floor().isOdd)) {
      return;
    }

    // Drop pop-in arc over first 0.24s, then gentle floating bob
    final dropBounce = _age < 0.24
        ? -math.sin((_age / 0.24) * math.pi) * 16.0
        : 0.0;
    final bob = math.sin(_age * 4.5) * 3.0;
    final pulse = 1.0 + math.sin(_age * 5.2) * 0.12;
    final yOffset = -10.0 + dropBounce + bob;

    // Ground shadow & pulsing aura ring
    canvas.drawOval(
      ui.Rect.fromCenter(center: const ui.Offset(0, 2), width: 28, height: 14),
      _shadowPaint,
    );

    if (kind == DropPickupKind.energy) {
      canvas.drawCircle(
        ui.Offset(0, yOffset),
        17.5 * pulse,
        _energyOuterGlowPaint,
      );
      canvas.drawCircle(
        ui.Offset(0, yOffset),
        14.5 * pulse,
        _energyRingPaint,
      );

      // Glowing arcane energy cell / orb
      canvas.drawCircle(ui.Offset(0, yOffset), 10.8, _energyFillPaint);
      canvas.drawCircle(ui.Offset(0, yOffset), 10.8, _energyBorderPaint);

      // Crisp yellow-white energy bolt emblem
      _boltPath
        ..reset()
        ..moveTo(1.5, yOffset - 6.8)
        ..lineTo(-4.0, yOffset + 0.6)
        ..lineTo(0.2, yOffset + 0.6)
        ..lineTo(-1.5, yOffset + 6.8)
        ..lineTo(4.0, yOffset - 0.6)
        ..lineTo(-0.2, yOffset - 0.6)
        ..close();
      canvas.drawPath(_boltPath, _energyBoltPaint);
      return;
    }

    canvas.drawCircle(ui.Offset(0, yOffset), 17.5 * pulse, _outerGlowPaint);
    canvas.drawCircle(ui.Offset(0, yOffset), 14.5 * pulse, _ringPaint);

    // Medpack body (rounded square pouch)
    final boxRect = ui.RRect.fromRectAndRadius(
      ui.Rect.fromCenter(center: ui.Offset(0, yOffset), width: 22, height: 20),
      const ui.Radius.circular(5),
    );
    canvas.drawRRect(boxRect, _boxFillPaint);

    // Top sheen
    final sheenRect = ui.RRect.fromRectAndRadius(
      ui.Rect.fromCenter(
        center: ui.Offset(0, yOffset - 5.2),
        width: 16,
        height: 4.5,
      ),
      const ui.Radius.circular(2),
    );
    canvas.drawRRect(sheenRect, _boxHighlightPaint);
    canvas.drawRRect(boxRect, _boxBorderPaint);

    // Crisp white medical cross
    canvas.drawRect(
      ui.Rect.fromCenter(center: ui.Offset(0, yOffset), width: 4.2, height: 12),
      _crossPaint,
    );
    canvas.drawRect(
      ui.Rect.fromCenter(center: ui.Offset(0, yOffset), width: 12, height: 4.2),
      _crossPaint,
    );
  }
}
