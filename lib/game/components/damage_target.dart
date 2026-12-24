import 'package:flame/components.dart';

abstract class CombatTarget extends PositionComponent {
  CombatTarget({required super.position, required this.bodyRadius});

  final double bodyRadius;
  final Set<int> _hitSwingIds = <int>{};

  bool get isTargetAlive;

  /// Maximum HP of this target (used by % max-HP abilities like Fire Chakram).
  double get maxHp => 0.0;

  /// True while this target is currently ensnared by Fire Ensnare (3rd F1 ability).
  bool get isFireChained => false;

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

  /// Applies Ultra Sonic Clap disorient (roots enemy so it cannot move and
  /// amplifies all incoming damage by [damageTakenMultiplier], e.g. 1.5x).
  void applyDisorient({
    required double durationSeconds,
    required double damageTakenMultiplier,
  }) {}

  /// Applies pure knockback pushback (e.g. Ultra Sonic Dash bump).
  void applyPushback(Vector2 knockbackVector) {}
}
