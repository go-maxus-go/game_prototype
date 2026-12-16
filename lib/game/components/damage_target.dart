import 'package:flame/components.dart';

abstract class CombatTarget extends PositionComponent {
  CombatTarget({required super.position, required this.bodyRadius});

  final double bodyRadius;
  final Set<int> _hitSwingIds = <int>{};

  bool get isTargetAlive;

  bool hasBeenHitBySwing(int swingId) => _hitSwingIds.contains(swingId);

  void markHitBySwing(int swingId) {
    _hitSwingIds.add(swingId);
    if (_hitSwingIds.length > 32) {
      _hitSwingIds.remove(_hitSwingIds.first);
    }
  }

  void receiveAttackHit({
    required int swingId,
    required double damage,
    required double stunSeconds,
    required Vector2 knockbackVector,
    required bool isSpecial,
  });

  /// Applies continuous damage-over-time (e.g. Fire Shield, Chakram, Fire Chain, Fire Spirit).
  void receiveContinuousDamage(double damage, {bool isFire = true}) {}

  /// Applies Fire Chain root + attack speed slow + fire DoT.
  void applyFireChain({
    required double durationSeconds,
    required double damagePerSecond,
    required double attackSpeedMultiplier,
    required Vector2 anchorPos,
  }) {}
}
