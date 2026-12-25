import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:combat_prototype/audio/combat_audio.dart';
import 'package:combat_prototype/combat/combat_controller.dart';
import 'package:combat_prototype/combat/movement_controller.dart';
import 'package:combat_prototype/config/game_config.dart';
import 'package:combat_prototype/game/combat_game.dart';
import 'package:combat_prototype/game/components/ability_components.dart';
import 'package:combat_prototype/game/components/damage_target.dart';
import 'package:combat_prototype/game/components/enemy_monster.dart';
import 'package:combat_prototype/game/components/energy_circle.dart';
import 'package:combat_prototype/game/components/health_pack.dart';
import 'package:combat_prototype/game/components/hero_component.dart';
import 'package:combat_prototype/game/components/projectile_component.dart';
import 'package:combat_prototype/game/components/race_track_component.dart';
import 'package:combat_prototype/game/components/room_arena.dart';
import 'package:combat_prototype/game/components/vfx_components.dart';
import 'package:combat_prototype/game/sprite_bank.dart';
import 'package:combat_prototype/ui/hud_overlay.dart';
import 'package:combat_prototype/ui/training_config_panel.dart';
import 'package:flame/cache.dart';
import 'package:flame/components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class _RecordingAudioEngine implements CombatAudioEngine {
  final List<double> swingDurations = <double>[];
  int hitCount = 0;
  int stopSwingCount = 0;

  @override
  Future<void> initialize() async {}

  @override
  void unlock() {}

  @override
  void playSwing({required double durationSeconds}) {
    swingDurations.add(durationSeconds);
  }

  @override
  void playHit() {
    hitCount += 1;
  }

  @override
  void stopSwing() {
    stopSwingCount += 1;
  }
}

class _MockCombatTarget extends CombatTarget {
  _MockCombatTarget({
    required super.position,
    super.bodyRadius = 22.0,
    this.mockMaxHp = 1000.0,
  });

  final double mockMaxHp;
  bool isChained = false;
  double totalDamage = 0.0;
  double continuousDamage = 0.0;
  int chainCount = 0;
  double lastChainDuration = 0.0;
  double lastChainDps = 0.0;
  double lastChainAttackSpeedMult = 1.0;
  Vector2? lastChainAnchor;
  int disorientCount = 0;
  double lastDisorientDuration = 0.0;
  double lastDisorientDamageMult = 1.0;
  int pushbackCount = 0;
  Vector2 lastPushback = Vector2.zero();

  @override
  bool get isTargetAlive => true;

  @override
  double get maxHp => mockMaxHp;

  @override
  bool get isFireChained => isChained;

  @override
  void receiveAttackHit({
    required int swingId,
    required double damage,
    required double stunSeconds,
    required Vector2 knockbackVector,
    required bool isSpecial,
  }) {
    markHitBySwing(swingId);
    totalDamage += damage;
  }

  @override
  void receiveContinuousDamage(double damage, {bool isFire = true}) {
    continuousDamage += damage;
    totalDamage += damage;
  }

  @override
  void applyFireChain({
    required double durationSeconds,
    required double damagePerSecond,
    required double attackSpeedMultiplier,
    required Vector2 anchorPos,
  }) {
    isChained = true;
    chainCount += 1;
    lastChainDuration = durationSeconds;
    lastChainDps = damagePerSecond;
    lastChainAttackSpeedMult = attackSpeedMultiplier;
    lastChainAnchor = anchorPos.clone();
  }

  @override
  void applyDisorient({
    required double durationSeconds,
    required double damageTakenMultiplier,
  }) {
    disorientCount += 1;
    lastDisorientDuration = durationSeconds;
    lastDisorientDamageMult = damageTakenMultiplier;
  }

  @override
  void applyPushback(Vector2 knockbackVector) {
    pushbackCount += 1;
    lastPushback = knockbackVector.clone();
  }
}

void main() {
  group('HeroCombatController mechanics', () {
    test('8-directional WASD mapping covers all 8 directions cleanly', () {
      expect(
        Direction8.fromWasd(w: false, a: false, s: false, d: true),
        Direction8.east,
      );
      expect(
        Direction8.fromWasd(w: false, a: false, s: true, d: true),
        Direction8.southEast,
      );
      expect(
        Direction8.fromWasd(w: false, a: false, s: true, d: false),
        Direction8.south,
      );
      expect(
        Direction8.fromWasd(w: false, a: true, s: true, d: false),
        Direction8.southWest,
      );
      expect(
        Direction8.fromWasd(w: false, a: true, s: false, d: false),
        Direction8.west,
      );
      expect(
        Direction8.fromWasd(w: true, a: true, s: false, d: false),
        Direction8.northWest,
      );
      expect(
        Direction8.fromWasd(w: true, a: false, s: false, d: false),
        Direction8.north,
      );
      expect(
        Direction8.fromWasd(w: true, a: false, s: false, d: true),
        Direction8.northEast,
      );
      // Opposing keys cancel out
      expect(Direction8.fromWasd(w: true, a: false, s: true, d: false), isNull);
    });

    test('Pressing attack before Hit window cancels current attack and restarts from frame 0', () {
      final cfg = GameConfig.defaults().copyWith(
        combo: GameConfig.defaults().combo.copyWith(
          allowEarlyComboBuffer: false,
          skipReturnOnCombo: false,
          cancelHitOnEarlyPress: true,
        ),
      );
      final hitLogs = <HitLogEntry>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onHitLog: hitLogs.add,
      );

      // Attack #1: clean timing into Hit -> combos into Attack #2
      ctrl.requestAttack(AttackKind.light);
      ctrl.update(0.24); // inside Hit
      expect(ctrl.phase, AttackPhase.hit);
      expect(ctrl.isComboEligibleInHitWindow, isTrue);

      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.comboCount, 1);
      final expectedMult = 1.0 + cfg.combo.speedRate;
      expect(ctrl.speedMultiplier, closeTo(expectedMult, 1e-6));
      expect(ctrl.phase, AttackPhase.returnPhase);
      expect(
        ctrl.phaseDuration,
        closeTo(cfg.sword.lightAttack.returnPhase / expectedMult, 1e-6),
      );
      expect(hitLogs.last.category, HitLogCategory.combo);

      // Finish Return -> Attack #2 starts in Back Swing with comboCount = 1
      ctrl.update(ctrl.phaseDuration);
      expect(ctrl.phase, AttackPhase.backSwing);
      expect(ctrl.comboCount, 1);

      // Advance halfway into Back Swing (frame progress ~0.5)
      ctrl.update(ctrl.currentBackDuration * 0.5);
      expect(ctrl.phase, AttackPhase.backSwing);
      expect(ctrl.phaseProgress, closeTo(0.5, 0.05));

      // Press J early before Hit -> CANCELS attack, resets combo to 0 & 1.0x,
      // and restarts immediately in Back Swing from frame 0 (phaseProgress == 0)!
      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.comboCount, 0);
      expect(ctrl.speedMultiplier, 1.0);
      expect(ctrl.phase, AttackPhase.backSwing);
      expect(ctrl.phaseProgress, 0.0);
      expect(ctrl.currentKnightAttackFrame, 0);
      expect(ctrl.lastFeedback, CombatFeedback.tooEarlyComboDropped);
      expect(hitLogs.last.category, HitLogCategory.tooEarly);
    });

    test('Pressing attack during Return while combo is queued also cancels attack to frame 0', () {
      final cfg = GameConfig.defaults().copyWith(
        combo: GameConfig.defaults().combo.copyWith(
          allowEarlyComboBuffer: false,
          skipReturnOnCombo: false,
          cancelHitOnEarlyPress: true,
        ),
      );
      final hitLogs = <HitLogEntry>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onHitLog: hitLogs.add,
      );

      ctrl.requestAttack(AttackKind.light);
      ctrl.update(0.24); // Hit
      ctrl.requestAttack(AttackKind.light); // Combos into Return -> Attack #2
      expect(ctrl.comboCount, 1);
      expect(ctrl.phase, AttackPhase.returnPhase);

      // Mash J again during Return before Attack #2 Hit window -> cancels attack to frame 0!
      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.comboCount, 0);
      expect(ctrl.speedMultiplier, 1.0);
      expect(ctrl.phase, AttackPhase.backSwing);
      expect(ctrl.phaseProgress, 0.0);
      expect(ctrl.lastFeedback, CombatFeedback.tooEarlyComboDropped);
      expect(hitLogs.last.category, HitLogCategory.tooEarly);
    });

    test(
      'When cancelHitOnEarlyPress is false, early attack ignores input, proceeds to hit, but breaks combo',
      () {
        final cfg = GameConfig.defaults().copyWith(
          combo: GameConfig.defaults().combo.copyWith(
            allowEarlyComboBuffer: false,
            cancelHitOnEarlyPress: false,
          ),
        );
        final hitLogs = <HitLogEntry>[];
        var damagedMonster = false;
        final ctrl = HeroCombatController(
          config: cfg,
          onEnterHitPhase: (_) {
            damagedMonster = true;
            return true;
          },
          onUpdateHitPhase: (_) => true,
          onHitLog: hitLogs.add,
        );

        // Attack #1 starts
        ctrl.requestAttack(AttackKind.light);
        expect(ctrl.phase, AttackPhase.backSwing);

        // Advance halfway through Back Swing
        ctrl.update(ctrl.currentBackDuration * 0.5);
        expect(ctrl.phase, AttackPhase.backSwing);
        final progressBefore = ctrl.phaseProgress;
        expect(progressBefore, closeTo(0.5, 0.05));

        // Press attack too early!
        ctrl.requestAttack(AttackKind.light);

        // Attack was NOT cancelled or restarted:
        expect(ctrl.phase, AttackPhase.backSwing);
        expect(ctrl.phaseProgress, closeTo(progressBefore, 0.01));
        expect(ctrl.comboWindowLockedOut, isTrue);
        expect(ctrl.comboCount, 0);
        expect(hitLogs.last.category, HitLogCategory.tooEarly);
        expect(
          hitLogs.last.message,
          contains('Too early! Input ignored — proceeding with hit, combo dropped'),
        );

        // Proceed forward into Hit phase
        ctrl.update(
          (ctrl.currentBackDuration * 0.5) + ctrl.currentForwardDuration + 0.01,
        );
        expect(ctrl.phase, AttackPhase.hit);
        expect(damagedMonster, isTrue);
        // Combo is locked out so isComboEligibleInHitWindow is false
        expect(ctrl.isComboEligibleInHitWindow, isFalse);

        // Pressing attack during Hit cannot combo chain into Attack #2
        ctrl.requestAttack(AttackKind.light);
        expect(ctrl.comboCount, 0);

        // Attack finishes into Return phase
        ctrl.update(ctrl.currentHitDuration + 0.01);
        expect(ctrl.phase, AttackPhase.returnPhase);
      },
    );

    test('Infinite multiplicative combo scaling and every 3rd hit special across weapons', () {
      final cfg = GameConfig.defaults().copyWith(
        combo: GameConfig.defaults().combo.copyWith(skipReturnOnCombo: false),
      );
      final startedSwings = <ActiveSwingSpec>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: startedSwings.add,
      );

      // Attack #1: Sword Fast
      ctrl.requestAttack(AttackKind.light);
      expect(startedSwings.last.attackNumberInCombo, 1);
      expect(startedSwings.last.isSpecialThirdHit, isFalse);

      // Advance to Hit of Attack #1, queue switch to Hammer (2) + Strong Attack (K)
      ctrl.update(0.24);
      expect(ctrl.phase, AttackPhase.hit);
      ctrl.requestWeaponSwitch(WeaponType.hammer);
      // Weapon does NOT switch mid-swing; still Sword during Return!
      expect(ctrl.activeWeapon, WeaponType.sword);
      expect(ctrl.pendingWeapon, WeaponType.hammer);

      ctrl.requestAttack(AttackKind.strong);
      expect(ctrl.phase, AttackPhase.returnPhase);
      expect(ctrl.activeWeapon, WeaponType.sword);

      // Complete Return -> switches instantly to Hammer for Attack #2!
      ctrl.update(ctrl.phaseDuration + 0.01);
      expect(ctrl.activeWeapon, WeaponType.hammer);
      expect(ctrl.pendingWeapon, isNull);
      expect(startedSwings.last.weapon, WeaponType.hammer);
      expect(startedSwings.last.kind, AttackKind.strong);
      expect(startedSwings.last.attackNumberInCombo, 2);
      expect(startedSwings.last.isSpecialThirdHit, isFalse);

      // Advance into Hit of Attack #2 (Hammer Strong at 1.12x speed)
      ctrl.update(
        ctrl.currentBackDuration + ctrl.currentForwardDuration + 0.02,
      );
      expect(ctrl.phase, AttackPhase.hit);

      // Switch to Spear (3) and combo into Attack #3 (#3 in combo -> SPECIAL!)
      ctrl.requestWeaponSwitch(WeaponType.spear);
      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.comboCount, 2);
      expect(
        ctrl.speedMultiplier,
        closeTo(math.pow(1.0 + cfg.combo.speedRate, 2).toDouble(), 1e-6),
      );

      // Finish Return -> Attack #3 starts with Spear + 3rd-hit special (longer range + pushback)
      ctrl.update(ctrl.phaseDuration + 0.01);
      expect(ctrl.activeWeapon, WeaponType.spear);
      expect(startedSwings.last.attackNumberInCombo, 3);
      expect(startedSwings.last.isSpecialThirdHit, isTrue);
      expect(startedSwings.last.knockbackDistance, greaterThan(0));
      expect(
        startedSwings.last.range,
        closeTo(cfg.spear.range * cfg.spear.specialRangeMultiplier, 1e-5),
      );
    });

    test('Missing target (0 damage) resets combo and animation speed back to normal', () {
      final cfg = GameConfig.defaults();
      var dealDamage = true;
      final hitLogs = <HitLogEntry>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => dealDamage,
        onUpdateHitPhase: (_) => dealDamage,
        onHitLog: hitLogs.add,
      );

      // Attack #1 hits -> combo to Attack #2
      ctrl.requestAttack(AttackKind.light);
      ctrl.update(0.24);
      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.comboCount, 1);

      // Attack #2 misses (deals no damage)
      dealDamage = false;
      ctrl.update(
        ctrl.phaseDuration +
            ctrl.currentBackDuration +
            ctrl.currentForwardDuration +
            0.02,
      );
      while (ctrl.phase != AttackPhase.hit) {
        ctrl.update(0.02);
      }
      expect(ctrl.currentAttackDealtDamage, isFalse);

      // Pressing J during missed Hit does NOT combo; logs miss and resets speed to 1.0
      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.comboCount, 0);
      expect(ctrl.speedMultiplier, 1.0);
      expect(hitLogs.last.category, HitLogCategory.miss);
    });

    test('Missing Hit window resets combo and speed back to normal and logs too late', () {
      final cfg = GameConfig.defaults();
      final hitLogs = <HitLogEntry>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onHitLog: hitLogs.add,
      );

      ctrl.requestAttack(AttackKind.light);
      ctrl.update(0.24);
      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.comboCount, 1);

      // Let Attack #2 play all the way past Hit without pressing J/K
      ctrl.update(1.0);
      expect(ctrl.comboCount, 0);
      expect(ctrl.speedMultiplier, 1.0);
      expect(ctrl.phase, AttackPhase.idle);
      expect(hitLogs.any((e) => e.category == HitLogCategory.tooLate), isTrue);
    });

    test(
      'Dash movement runs across Back Swing + Forward Swing and stops at Hit',
      () {
        final cfg = GameConfig.defaults().copyWith(
          hero: GameConfig.defaults().hero.copyWith(allowDashAttacks: true),
        );
        final ctrl = HeroCombatController(
          config: cfg,
          onEnterHitPhase: (_) => false,
          onUpdateHitPhase: (_) => false,
        );

        ctrl.requestAttack(AttackKind.strong, heldWasd: Direction8.northEast);
        expect(ctrl.facing, Direction8.northEast);
        expect(ctrl.canWalkNormally, isFalse);

        final dashTime = ctrl.currentBackDuration + ctrl.currentForwardDuration;
        final expectedSpeed = cfg.sword.strongAttack.dashDistance / dashTime;
        expect(ctrl.currentDashVelocity.length, closeTo(expectedSpeed, 1e-4));

        // Advance into Hit -> dash velocity becomes zero (hero has landed!)
        ctrl.update(dashTime + 0.01);
        expect(ctrl.phase, AttackPhase.hit);
        expect(ctrl.currentDashVelocity.length, 0.0);
      },
    );

    test('YAML config round-trip preserves movement and combat values', () {
      final original = GameConfig.defaults();
      final yamlStr = original.toYamlString();
      final reparsed = GameConfig.fromYamlString(yamlStr);

      expect(reparsed.hero.runSpeed, original.hero.runSpeed);
      expect(reparsed.hero.dashDistance, original.hero.dashDistance);
      expect(
        reparsed.movement.heroMass,
        original.movement.heroMass,
      );
      expect(
        reparsed.movement.frictionCoefficient,
        original.movement.frictionCoefficient,
      );
      expect(
        reparsed.combo.speedIncreasePercent,
        original.combo.speedIncreasePercent,
      );
      expect(
        reparsed.combo.cancelHitOnEarlyPress,
        original.combo.cancelHitOnEarlyPress,
      );

      // Verify false setting survives YAML serialization
      final modified = original.copyWith(
        combo: original.combo.copyWith(cancelHitOnEarlyPress: false),
      );
      final reparsedModified = GameConfig.fromYamlString(modified.toYamlString());
      expect(reparsedModified.combo.cancelHitOnEarlyPress, isFalse);
      expect(
        reparsed.sword.lightAttack.damage,
        original.sword.lightAttack.damage,
      );
      expect(
        reparsed.sword.mediumAttack.damage,
        original.sword.mediumAttack.damage,
      );
      expect(
        reparsed.sword.strongAttack.damage,
        original.sword.strongAttack.damage,
      );
      expect(reparsed.sword.combos.length, original.sword.combos.length);
      expect(reparsed.sword.combos.first.sequenceCode, 'JJL');
      expect(reparsed.hammer.combos.length, original.hammer.combos.length);
      expect(reparsed.spear.combos.length, original.spear.combos.length);
      expect(
        reparsed.hammer.specialStunDurationSeconds,
        original.hammer.specialStunDurationSeconds,
      );
      expect(
        reparsed.spear.specialKnockbackDistance,
        original.spear.specialKnockbackDistance,
      );
      expect(
        reparsed.battleRoom.spawnIntervalSeconds,
        original.battleRoom.spawnIntervalSeconds,
      );
    });
  });

  group('Medium attack (K) and weapon-specific combo moves & chaining', () {
    /// Helper to step the combat controller to the next AttackPhase.hit
    /// (automatically stepping through any Return/Back/Forward or auto-repeat bursts).
    void advanceToComboEligibleHit(HeroCombatController ctrl) {
      for (var i = 0; i < 400; i++) {
        if (ctrl.isComboEligibleInHitWindow) return;
        ctrl.update(0.01);
      }
      fail(
        'Timed out waiting for combo-eligible Hit window (phase=${ctrl.phase}, '
        'dealtDamage=${ctrl.currentAttackDealtDamage}, repeats=${ctrl.isInAutoRepeatBurst})',
      );
    }

    test('Medium attack (K) has distinct balanced timing, damage, and dash between Light and Strong', () {
      final cfg = GameConfig.defaults();
      for (final weapon in [cfg.sword, cfg.hammer, cfg.spear]) {
        expect(weapon.mediumAttack.damage, greaterThan(weapon.lightAttack.damage));
        expect(weapon.mediumAttack.damage, lessThan(weapon.strongAttack.damage));
        expect(
          weapon.mediumAttack.totalDuration,
          greaterThan(weapon.lightAttack.totalDuration),
        );
        expect(
          weapon.mediumAttack.totalDuration,
          lessThan(weapon.strongAttack.totalDuration),
        );
        expect(
          weapon.mediumAttack.dashDistance,
          greaterThan(weapon.lightAttack.dashDistance),
        );
        expect(
          weapon.mediumAttack.dashDistance,
          lessThan(weapon.strongAttack.dashDistance),
        );
      }
    });

    test('Sword JJL triggers Execution Slash with 2.0x Strong damage', () {
      final cfg = GameConfig.defaults();
      final startedSwings = <ActiveSwingSpec>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: startedSwings.add,
      );

      // J -> J -> L
      ctrl.requestAttack(AttackKind.light);
      advanceToComboEligibleHit(ctrl);
      ctrl.requestAttack(AttackKind.light);
      advanceToComboEligibleHit(ctrl);
      ctrl.requestAttack(AttackKind.strong);
      advanceToComboEligibleHit(ctrl);

      final finisher = startedSwings.last;
      expect(finisher.kind, AttackKind.strong);
      expect(finisher.comboMove?.name, 'Execution Slash');
      expect(finisher.comboMove?.sequenceCode, 'JJL');
      expect(
        finisher.damage,
        closeTo(cfg.sword.strongAttack.damage * 2.0, 1e-5),
      );
      // Buffer is consumed after triggering so player can immediately start another combo!
      expect(ctrl.comboSequenceBuffer, isEmpty);
    });

    test('Sword LKJJJ triggers Whirlwind Flurry and repeats final strike 3x rapidly with 360° spin', () {
      final cfg = GameConfig.defaults();
      final startedSwings = <ActiveSwingSpec>[];
      final hitSwings = <ActiveSwingSpec>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (spec) {
          hitSwings.add(spec);
          return true;
        },
        onUpdateHitPhase: (_) => true,
        onSwingStarted: startedSwings.add,
      );

      // L -> K -> J -> J -> J
      final seq = [
        AttackKind.strong,
        AttackKind.medium,
        AttackKind.light,
        AttackKind.light,
        AttackKind.light,
      ];
      ctrl.requestAttack(seq[0]);
      for (var i = 1; i < seq.length; i++) {
        advanceToComboEligibleHit(ctrl);
        ctrl.requestAttack(seq[i]);
      }

      // Advance until the 3rd spin reaches its combo-eligible Hit window!
      advanceToComboEligibleHit(ctrl);

      final flurrySwings = startedSwings
          .where((s) => s.comboMove?.sequenceCode == 'LKJJJ')
          .toList();
      expect(flurrySwings.length, 3);
      expect(flurrySwings.map((s) => s.repeatIndex).toList(), [1, 2, 3]);
      expect(flurrySwings.every((s) => s.repeatTotal == 3), isTrue);
      expect(flurrySwings.every((s) => s.is360Spin), isTrue);
      // Each repeat has a unique swingId so targets get struck 3 separate times!
      expect(flurrySwings.map((s) => s.swingId).toSet().length, 3);

      final flurryHits = hitSwings
          .where((s) => s.comboMove?.sequenceCode == 'LKJJJ')
          .toList();
      expect(flurryHits.length, 3);
    });

    test('Chaining combos back-to-back (JJLLKJJJ) triggers 2 combos in one continuous accelerating chain', () {
      final cfg = GameConfig.defaults();
      final startedSwings = <ActiveSwingSpec>[];
      final hitLogs = <HitLogEntry>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: startedSwings.add,
        onHitLog: hitLogs.add,
      );

      // J J L L K J J J (8 attacks: JJL followed immediately by LKJJJ!)
      const chain = [
        AttackKind.light, // 1: J
        AttackKind.light, // 2: J
        AttackKind.strong, // 3: L -> Execution Slash (JJL)
        AttackKind.strong, // 4: L
        AttackKind.medium, // 5: K
        AttackKind.light, // 6: J
        AttackKind.light, // 7: J
        AttackKind.light, // 8: J -> Whirlwind Flurry (LKJJJ) x3 spins
      ];

      final recordedMultipliers = <double>[];
      ctrl.requestAttack(chain[0]);
      recordedMultipliers.add(ctrl.speedMultiplier);

      for (var i = 1; i < chain.length; i++) {
        advanceToComboEligibleHit(ctrl);
        ctrl.requestAttack(chain[i]);
        recordedMultipliers.add(ctrl.speedMultiplier);
      }

      // Let the 3-spin Whirlwind Flurry finish onto Spin 3's Hit window
      advanceToComboEligibleHit(ctrl);

      // Combo count incremented across all 8 inputs without dropping!
      expect(ctrl.comboCount, 7);
      // Speed multiplier increased monotonically on every single combo press
      for (var i = 1; i < recordedMultipliers.length; i++) {
        expect(recordedMultipliers[i], greaterThan(recordedMultipliers[i - 1]));
      }
      expect(
        ctrl.speedMultiplier,
        closeTo(math.pow(1.0 + cfg.combo.speedRate, 7).toDouble(), 1e-5),
      );

      // Both combos fired in sequence: JJL (1 swing) + LKJJJ (3 spin swings)!
      final jjlSwings = startedSwings
          .where((s) => s.comboMove?.sequenceCode == 'JJL')
          .toList();
      final lkjjjSwings = startedSwings
          .where((s) => s.comboMove?.sequenceCode == 'LKJJJ')
          .toList();
      expect(jjlSwings.length, 1);
      expect(
        jjlSwings.first.damage,
        closeTo(cfg.sword.strongAttack.damage * 2.0, 1e-5),
      );
      expect(lkjjjSwings.length, 3);
      expect(lkjjjSwings.every((s) => s.is360Spin), isTrue);
    });

    test('Hammer and Spear combos trigger their signature stun, range, knockback, and multi-hit effects', () {
      final cfg = GameConfig.defaults();
      final startedSwings = <ActiveSwingSpec>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: startedSwings.add,
      );

      // Hammer: KKL -> Skullcrusher (2.1x damage + 2.0s stun)
      ctrl.requestWeaponSwitch(WeaponType.hammer);
      ctrl.requestAttack(AttackKind.medium);
      advanceToComboEligibleHit(ctrl);
      ctrl.requestAttack(AttackKind.medium);
      advanceToComboEligibleHit(ctrl);
      ctrl.requestAttack(AttackKind.strong);
      advanceToComboEligibleHit(ctrl);

      expect(startedSwings.last.comboMove?.name, 'Skullcrusher');
      expect(
        startedSwings.last.damage,
        closeTo(cfg.hammer.strongAttack.damage * 2.1, 1e-5),
      );
      expect(startedSwings.last.stunDurationSeconds, closeTo(2.0, 1e-5));

      // Switch to Spear mid-combo: sequence resets cleanly, then JKL -> Dragon Fang!
      ctrl.requestWeaponSwitch(WeaponType.spear);
      ctrl.requestAttack(AttackKind.light); // 1: J (Spear)
      advanceToComboEligibleHit(ctrl);
      ctrl.requestAttack(AttackKind.medium); // 2: K (Spear)
      advanceToComboEligibleHit(ctrl);
      ctrl.requestAttack(AttackKind.strong); // 3: L (Spear) -> Dragon Fang
      advanceToComboEligibleHit(ctrl);

      expect(startedSwings.last.weapon, WeaponType.spear);
      expect(startedSwings.last.comboMove?.name, 'Dragon Fang');
      expect(
        startedSwings.last.damage,
        closeTo(cfg.spear.strongAttack.damage * 2.0, 1e-5),
      );
      expect(startedSwings.last.knockbackDistance, closeTo(120.0, 1e-5));
      expect(
        startedSwings.last.range,
        closeTo(cfg.spear.range * 1.6, 1e-5),
      );
    });
  });

  group('Unified Turn-Boost Movement Controller', () {
    test('Combat footwork: instant start at runSpeed, instant direction snap, forgiving 45° ramp to threshold, and instant zero-slide stop', () {
      final cfg = GameConfig.defaults();
      final move = HeroMovementController(config: cfg);
      final threshold = cfg.hero.runSpeed * cfg.movement.sprintThresholdMultiplier;

      // 1. Single WASD press immediately launches at regular runSpeed (no laggy ramp from 0!)
      move.syncHeldMask(WasdBits.d, movementLocked: false);
      move.update(0.02, movementLocked: false);
      expect(move.isInMomentumMode, isFalse);
      expect(move.state, MovementState.ramping);
      expect(move.facing, Direction8.east);
      expect(move.currentSpeed, greaterThanOrEqualTo(cfg.hero.runSpeed));
      expect(move.currentSpeed, lessThan(threshold));

      // 2. Forgiving 45° turn (E -> NE) during ramp preserves & continues ramp progress!
      for (var i = 0; i < 25; i++) {
        move.update(0.02, movementLocked: false);
      }
      final progressBefore45 = move.sprintRampProgress;
      expect(progressBefore45, greaterThan(0.3));
      move.syncHeldMask(WasdBits.w | WasdBits.d, movementLocked: false);
      move.update(0.02, movementLocked: false);
      expect(move.facing, Direction8.northEast); // instant direction snap!
      expect(move.sprintRampProgress, greaterThan(progressBefore45));

      // 3. Sharp 90° turn (NE -> SE) resets ramp progress back to 1.0x combat speed
      move.syncHeldMask(WasdBits.s | WasdBits.d, movementLocked: false);
      move.update(0.02, movementLocked: false);
      expect(move.facing, Direction8.southEast);
      expect(move.sprintRampProgress, lessThan(0.05));

      // 4. Releasing all keys in combat/ramp mode stops INSTANTLY (zero slide!)
      move.syncHeldMask(0, movementLocked: false);
      move.update(0.02, movementLocked: false);
      expect(move.state, MovementState.idle);
      expect(move.currentSpeed, closeTo(0.0, 1e-5));
      expect(move.sprintRampProgress, 0.0);

      // 5. Holding forward for sprintRampSeconds (1.5s) enters Momentum Physics mode at threshold (~400 px/s)
      move.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 80; i++) {
        move.update(0.02, movementLocked: false);
      }
      expect(move.isInMomentumMode, isTrue);
      expect(move.state, MovementState.cruising);
      expect(move.currentSpeed, closeTo(threshold, 1.0));
    });

    test('Momentum physics: R_min = max(heroRadius, v^2/(mu*g)) widening with speed, circular cheating boost, and straight drag stopping at threshold', () {
      final cfg = GameConfig.defaults();
      final move = HeroMovementController(config: cfg);
      final threshold = cfg.hero.runSpeed * cfg.movement.sprintThresholdMultiplier;

      // 1. Ramp into Momentum Physics mode (~1.5s)
      move.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 80; i++) {
        move.update(0.02, movementLocked: false);
      }
      expect(move.isInMomentumMode, isTrue);
      expect(move.currentSpeed, closeTo(threshold, 1.0));

      final grip =
          cfg.movement.frictionCoefficient *
          HeroMovementController.gravityPxPerSec2;
      final expectedRMinThreshold = math.max(
        cfg.hero.hitboxRadius,
        (threshold * threshold) / grip,
      );
      expect(move.currentMinTurnRadiusPx, closeTo(expectedRMinThreshold, 1.0));
      final thresholdTurnRate = move.currentTurnRateDegreesPerSecond;

      // Verify heroRadius acts as minimum pivot radius floor when large (e.g. 240 px > 181 px)
      final bigRadiusMove = HeroMovementController(
        config: cfg.copyWith(hero: cfg.hero.copyWith(hitboxRadius: 240.0)),
      );
      bigRadiusMove.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 80; i++) {
        bigRadiusMove.update(0.02, movementLocked: false);
      }
      expect(bigRadiusMove.currentMinTurnRadiusPx, closeTo(240.0, 0.5));

      // 2. Run in a continuous circle (CW) in Momentum mode -> accelerates via mu * cheatCoeff * g,
      //    and R_min dynamically widens while turn rate shrinks!
      var sawBoosting = false;
      const circleMasks = [
        WasdBits.w | WasdBits.d,
        WasdBits.d,
        WasdBits.s | WasdBits.d,
        WasdBits.s,
        WasdBits.s | WasdBits.a,
        WasdBits.a,
        WasdBits.w | WasdBits.a,
        WasdBits.w,
      ];
      for (var step = 0; step < 300; step++) {
        // Always steer 90° CW ahead of current heading so hero traces a continuous circle!
        final targetDir = Direction8.fromAngle(
          move.facingAngleRadians + math.pi * 0.5,
        );
        final mask = switch (targetDir) {
          Direction8.northEast => circleMasks[0],
          Direction8.east => circleMasks[1],
          Direction8.southEast => circleMasks[2],
          Direction8.south => circleMasks[3],
          Direction8.southWest => circleMasks[4],
          Direction8.west => circleMasks[5],
          Direction8.northWest => circleMasks[6],
          Direction8.north => circleMasks[7],
        };
        move.syncHeldMask(mask, movementLocked: false);
        move.update(0.02, movementLocked: false);
        if (move.state == MovementState.boosting) sawBoosting = true;
      }
      expect(sawBoosting, isTrue);
      expect(move.continuousTurnDegrees, greaterThan(90.0));
      final highSpeed = move.currentSpeed;
      expect(highSpeed, greaterThan(threshold * 1.4));
      expect(
        move.currentMinTurnRadiusPx,
        closeTo((highSpeed * highSpeed) / grip, 1.0),
      );
      expect(move.currentMinTurnRadiusPx, greaterThan(expectedRMinThreshold * 1.8));
      expect(move.currentTurnRateDegreesPerSecond, lessThan(thresholdTurnRate * 0.75));

      // 3. Keep holding one straight direction -> linear excess drag slows hero back down
      //    to thresholdSpeed (400 px/s), STAYING in Momentum cruising mode!
      final straightDir = move.facing;
      final straightMask = switch (straightDir) {
        Direction8.northEast => circleMasks[0],
        Direction8.east => circleMasks[1],
        Direction8.southEast => circleMasks[2],
        Direction8.south => circleMasks[3],
        Direction8.southWest => circleMasks[4],
        Direction8.west => circleMasks[5],
        Direction8.northWest => circleMasks[6],
        Direction8.north => circleMasks[7],
      };
      move.syncHeldMask(straightMask, movementLocked: false);
      for (var i = 0; i < 20; i++) {
        move.update(0.02, movementLocked: false);
      }
      final speedAfterAlign = move.currentSpeed;
      for (var i = 0; i < 200; i++) {
        move.update(0.02, movementLocked: false);
      }
      expect(move.currentSpeed, lessThan(speedAfterAlign - 10.0));
      expect(move.currentSpeed, greaterThanOrEqualTo(threshold - 1e-3));
      expect(move.isInMomentumMode, isTrue);
      expect(move.state, MovementState.cruising);
    });

    test('Anti-spam 45° ramp: spamming W + A/D accelerates slowly, while 45° committed turns & circles hit and sustain max acceleration', () {
      final cfg = GameConfig.defaults();
      final threshold = cfg.hero.runSpeed * cfg.movement.sprintThresholdMultiplier;

      // 1. Spammer: enters Momentum mode North, then rapidly alternates 1-frame A and D taps
      final spamMove = HeroMovementController(config: cfg);
      spamMove.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 105; i++) {
        spamMove.update(0.015, movementLocked: false);
      }
      expect(spamMove.isInMomentumMode, isTrue);
      for (var i = 0; i < 120; i++) {
        final mask = i.isEven
            ? (WasdBits.w | WasdBits.a)
            : (WasdBits.w | WasdBits.d);
        spamMove.syncHeldMask(mask, movementLocked: false);
        spamMove.update(0.015, movementLocked: false);
      }
      final spamGain = spamMove.currentSpeed - threshold;

      // 2. Committed weaver / circle: enters Momentum mode, holds W+A to NW then W+D to NE
      final carveMove = HeroMovementController(config: cfg);
      carveMove.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 105; i++) {
        carveMove.update(0.015, movementLocked: false);
      }
      expect(carveMove.isInMomentumMode, isTrue);
      var targetMask = WasdBits.w | WasdBits.a;
      for (var i = 0; i < 120; i++) {
        carveMove.syncHeldMask(targetMask, movementLocked: false);
        carveMove.update(0.015, movementLocked: false);
        final targetDir = WasdBits.toDirection8(targetMask)!;
        final rem = normalizeAngleRadians(
          targetDir.angleRadians - carveMove.facingAngleRadians,
        ).abs();
        if (rem < 0.03) {
          targetMask = (targetMask == (WasdBits.w | WasdBits.a))
              ? (WasdBits.w | WasdBits.d)
              : (WasdBits.w | WasdBits.a);
        }
      }
      final carveGain = carveMove.currentSpeed - threshold;

      // 3. Rotating > 45° (continuous circle) sustains the exact same max acceleration rate!
      final zeroDragCfg = cfg.copyWith(
        movement: cfg.movement.copyWith(linearExcessDragPerSecond: 0.0),
      );
      final circleMove = HeroMovementController(config: zeroDragCfg);
      circleMove.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 80; i++) {
        circleMove.update(0.02, movementLocked: false);
      }
      expect(circleMove.isInMomentumMode, isTrue);
      while (circleMove.continuousTurnDegrees < 55.0) {
        final targetDir = Direction8.fromAngle(
          circleMove.facingAngleRadians + math.pi * 0.5,
        );
        circleMove.syncHeldMask(
          WasdBits.fromBools(
            w: targetDir == Direction8.north || targetDir == Direction8.northEast || targetDir == Direction8.northWest,
            s: targetDir == Direction8.south || targetDir == Direction8.southEast || targetDir == Direction8.southWest,
            a: targetDir == Direction8.west || targetDir == Direction8.northWest || targetDir == Direction8.southWest,
            d: targetDir == Direction8.east || targetDir == Direction8.northEast || targetDir == Direction8.southEast,
          ),
          movementLocked: false,
        );
        circleMove.update(0.02, movementLocked: false);
      }
      final speedAt60 = circleMove.currentSpeed;
      final dir60 = Direction8.fromAngle(
        circleMove.facingAngleRadians + math.pi * 0.5,
      );
      circleMove.syncHeldMask(
        WasdBits.fromBools(
          w: dir60 == Direction8.north || dir60 == Direction8.northEast || dir60 == Direction8.northWest,
          s: dir60 == Direction8.south || dir60 == Direction8.southEast || dir60 == Direction8.southWest,
          a: dir60 == Direction8.west || dir60 == Direction8.northWest || dir60 == Direction8.southWest,
          d: dir60 == Direction8.east || dir60 == Direction8.northEast || dir60 == Direction8.southEast,
        ),
        movementLocked: false,
      );
      circleMove.update(0.02, movementLocked: false);
      final gainPast45 = circleMove.currentSpeed - speedAt60;
      final expectedMaxFrameGain =
          circleMove.maxCircleCheatAccelerationPxPerSec2 * 0.02;
      expect(gainPast45, closeTo(expectedMaxFrameGain, 0.5));

      expect(carveGain, greaterThan(35.0));
      expect(carveGain, greaterThan(spamGain * 4.0));
    });

    test('High-speed friction braking (opposite cone 135°..180° & key release) brakes down to threshold then snaps cleanly into instant Combat mode', () {
      final cfg = GameConfig.defaults();
      final move = HeroMovementController(config: cfg);

      void buildHighSpeedNorth(HeroMovementController m) {
        m.reset(facingAngleRadians: Direction8.north.angleRadians);
        m.syncHeldMask(WasdBits.w, movementLocked: false);
        for (var i = 0; i < 80; i++) {
          m.update(0.02, movementLocked: false);
        }
        // Carve to build high speed well above threshold (> 550 px/s), then stop carving when pointing North!
        for (var i = 0; i < 400; i++) {
          final targetDir = Direction8.fromAngle(
            m.facingAngleRadians + math.pi * 0.5,
          );
          m.syncHeldMask(
            WasdBits.fromBools(
              w: targetDir == Direction8.north || targetDir == Direction8.northEast || targetDir == Direction8.northWest,
              s: targetDir == Direction8.south || targetDir == Direction8.southEast || targetDir == Direction8.southWest,
              a: targetDir == Direction8.west || targetDir == Direction8.northWest || targetDir == Direction8.southWest,
              d: targetDir == Direction8.east || targetDir == Direction8.northEast || targetDir == Direction8.southEast,
            ),
            movementLocked: false,
          );
          m.update(0.02, movementLocked: false);
          if (i >= 180 &&
              normalizeAngleRadians(
                m.facingAngleRadians - Direction8.north.angleRadians,
              ).abs() <
                  0.15) {
            break;
          }
        }
        // Align heading squarely to North
        m.syncHeldMask(WasdBits.w, movementLocked: false);
        for (var i = 0; i < 20; i++) {
          m.update(0.02, movementLocked: false);
        }
      }

      // 1. Opposite direction (S and S+D) from high speed -> friction-brakes down to threshold,
      //    then snaps cleanly into instant Combat mode moving South!
      for (final rearMask in [WasdBits.s, WasdBits.s | WasdBits.d]) {
        buildHighSpeedNorth(move);
        final speedBeforeBrake = move.currentSpeed;
        expect(speedBeforeBrake, greaterThan(move.momentumThresholdSpeed + 80.0));

        move.syncHeldMask(rearMask, movementLocked: false);
        move.update(0.02, movementLocked: false);
        expect(move.state, MovementState.braking);
        expect(move.currentSpeed, lessThan(speedBeforeBrake - 15.0));

        // Brake until it crosses threshold -> snaps into instant Combat mode in rear direction!
        for (var i = 0; i < 40 && move.isInMomentumMode; i++) {
          move.update(0.02, movementLocked: false);
        }
        expect(move.isInMomentumMode, isFalse);
        expect(move.currentVelocity.y, greaterThan(180.0));
        expect(move.currentSpeed, closeTo(cfg.hero.runSpeed, 1.0));
      }

      // 2. Releasing all keys from high speed -> friction-brakes down to threshold,
      //    then snaps cleanly to instant full stop (idle, 0 speed)!
      buildHighSpeedNorth(move);
      expect(move.currentSpeed, greaterThan(move.momentumThresholdSpeed + 80.0));
      move.syncHeldMask(0, movementLocked: false);
      move.update(0.02, movementLocked: false);
      expect(move.state, MovementState.braking);
      for (var i = 0; i < 40 && move.isInMomentumMode; i++) {
        move.update(0.02, movementLocked: false);
      }
      expect(move.isInMomentumMode, isFalse);
      expect(move.state, MovementState.idle);
      expect(move.currentSpeed, closeTo(0.0, 1e-5));
    });

    test('Extreme physics config values (zero friction ice, high grip + cheat, big radius) work and round-trip YAML cleanly', () {
      // 1. Friction = 0 (frictionless ice): once in Momentum mode, infinite R_min -> cannot rotate off East
      final iceCfg = GameConfig.defaults().copyWith(
        movement: GameConfig.defaults().movement.copyWith(
          frictionCoefficient: 0.0,
          linearExcessDragPerSecond: 0.0,
          sprintRampSeconds: 0.0,
        ),
      );
      final parsedIce = GameConfig.fromYamlString(iceCfg.toYamlString());
      expect(parsedIce.movement.frictionCoefficient, 0.0);
      expect(parsedIce.movement.linearExcessDragPerSecond, 0.0);
      expect(parsedIce.movement.sprintRampSeconds, 0.0);

      final iceMove = HeroMovementController(config: parsedIce);
      iceMove.syncHeldMask(WasdBits.d, movementLocked: false);
      for (var i = 0; i < 15; i++) {
        iceMove.update(0.02, movementLocked: false);
      }
      expect(iceMove.isInMomentumMode, isTrue);
      expect(iceMove.currentMinTurnRadiusPx, double.infinity);
      final eastAngle = iceMove.facingAngleRadians;
      iceMove.syncHeldMask(WasdBits.w | WasdBits.d, movementLocked: false);
      for (var i = 0; i < 15; i++) {
        iceMove.update(0.02, movementLocked: false);
      }
      expect(iceMove.facingAngleRadians, closeTo(eastAngle, 1e-6));

      // 2. Extreme high grip + high cheat + sprint ramp/threshold + large hero radius round-trips YAML cleanly
      final extremeCfg = GameConfig.defaults().copyWith(
        hero: GameConfig.defaults().hero.copyWith(hitboxRadius: 85.0),
        movement: GameConfig.defaults().movement.copyWith(
          sprintThresholdMultiplier: 1.5,
          sprintRampSeconds: 2.0,
          heroMass: 25.0,
          heroForce: 9000.0,
          frictionCoefficient: 8.0,
          cheatAccelerationCoefficient: 3.0,
          turnCommitFullDegrees: 0.0,
          maxSpeedRunMultiplier: 15.0,
          oppositeBrakeMultiplier: 4.0,
          noInputBrakeMultiplier: 3.5,
        ),
      );
      final parsedExtreme = GameConfig.fromYamlString(extremeCfg.toYamlString());
      expect(parsedExtreme.hero.hitboxRadius, 85.0);
      expect(parsedExtreme.movement.sprintThresholdMultiplier, 1.5);
      expect(parsedExtreme.movement.sprintRampSeconds, 2.0);
      expect(parsedExtreme.movement.heroMass, 25.0);
      expect(parsedExtreme.movement.heroForce, 9000.0);
      expect(parsedExtreme.movement.frictionCoefficient, 8.0);
      expect(parsedExtreme.movement.cheatAccelerationCoefficient, 3.0);
      expect(parsedExtreme.movement.turnCommitFullDegrees, 0.0);
      expect(parsedExtreme.movement.maxSpeedRunMultiplier, 15.0);
      expect(parsedExtreme.movement.oppositeBrakeMultiplier, 4.0);
      expect(parsedExtreme.movement.noInputBrakeMultiplier, 3.5);
    });
  });

  group('Combat audio SFX triggers and forward-swing duration sync', () {
    HeroComponent buildTestHero({
      required GameConfig Function() configGetter,
      required _RecordingAudioEngine audio,
      required List<CombatTarget> targets,
      required HeroCombatController combat,
    }) {
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.training,
        arenaWidth: 1600,
        arenaHeight: 1200,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      return HeroComponent(
        startPos: Vector2(400, 400),
        sprites: sprites,
        audio: audio,
        combat: combat,
        movement: HeroMovementController(config: configGetter()),
        configGetter: configGetter,
        arenaGetter: () => arena,
        targetsGetter: () => targets,
        onHeroDied: () {},
      );
    }

    test('Swing SFX fires exactly on entering forwardSwing and Hit SFX fires once per swing when hitting targets', () {
      final cfg = GameConfig.defaults();
      final audio = _RecordingAudioEngine();
      final combat = HeroCombatController(config: cfg);
      // Two targets in front of the hero (facing east by default)
      final targets = <CombatTarget>[
        _MockCombatTarget(position: Vector2(470, 400)),
        _MockCombatTarget(position: Vector2(485, 415)),
      ];
      final hero = buildTestHero(
        configGetter: () => cfg,
        audio: audio,
        targets: targets,
        combat: combat,
      );

      combat.requestAttack(AttackKind.light);
      expect(combat.phase, AttackPhase.backSwing);
      // Back swing must NOT trigger swing or hit SFX yet
      hero.stepHero(cfg.sword.lightAttack.backSwing * 0.5, heldWasd: null);
      expect(audio.swingDurations, isEmpty);
      expect(audio.hitCount, 0);

      // Cross into forwardSwing -> swing.mp3 plays for exact forwardSwing duration
      hero.stepHero(cfg.sword.lightAttack.backSwing * 0.6, heldWasd: null);
      expect(combat.phase, AttackPhase.forwardSwing);
      expect(audio.swingDurations.length, 1);
      expect(
        audio.swingDurations.single,
        closeTo(cfg.sword.lightAttack.forwardSwing, 1e-6),
      );
      expect(audio.hitCount, 0);

      // Cross into Hit -> both targets struck, hit.mp3 plays ONCE for this swing
      hero.stepHero(cfg.sword.lightAttack.forwardSwing + 0.01, heldWasd: null);
      expect(combat.phase, AttackPhase.hit);
      expect(audio.hitCount, 1);
      expect((targets[0] as _MockCombatTarget).totalDamage, greaterThan(0));
      expect((targets[1] as _MockCombatTarget).totalDamage, greaterThan(0));

      // Additional ticks inside Hit do NOT replay hit.mp3
      hero.stepHero(0.04, heldWasd: null);
      expect(audio.hitCount, 1);
    });

    test('Missing all enemies plays Swing SFX during forwardSwing and plays NO Hit SFX', () {
      final cfg = GameConfig.defaults();
      final audio = _RecordingAudioEngine();
      final combat = HeroCombatController(config: cfg);
      // Target far out of range
      final targets = <CombatTarget>[
        _MockCombatTarget(position: Vector2(1100, 400)),
      ];
      final hero = buildTestHero(
        configGetter: () => cfg,
        audio: audio,
        targets: targets,
        combat: combat,
      );

      combat.requestAttack(AttackKind.light);
      // Step through entire swing cleanly
      for (var i = 0; i < 40; i++) {
        hero.stepHero(0.02, heldWasd: null);
      }
      expect(combat.phase, AttackPhase.idle);
      expect(audio.swingDurations.length, 1);
      expect(
        audio.swingDurations.single,
        closeTo(cfg.sword.lightAttack.forwardSwing, 1e-6),
      );
      expect(audio.hitCount, 0);
    });

    test('Changing forwardSwing duration and chaining combos passes exact updated duration to Swing SFX', () {
      var cfg = GameConfig.defaults().copyWith(
        combo: GameConfig.defaults().combo.copyWith(skipReturnOnCombo: false),
      );
      final audio = _RecordingAudioEngine();
      final combat = HeroCombatController(config: cfg);
      final targets = <CombatTarget>[
        _MockCombatTarget(position: Vector2(470, 400)),
      ];
      final hero = buildTestHero(
        configGetter: () => cfg,
        audio: audio,
        targets: targets,
        combat: combat,
      );

      // 1. Slow configured forwardSwing (0.55s)
      cfg = cfg.copyWith(
        sword: cfg.sword.copyWith(
          lightAttack: cfg.sword.lightAttack.copyWith(forwardSwing: 0.55),
        ),
      );
      combat.updateConfig(cfg);

      combat.requestAttack(AttackKind.light);
      hero.stepHero(cfg.sword.lightAttack.backSwing + 0.01, heldWasd: null);
      expect(combat.phase, AttackPhase.forwardSwing);
      expect(audio.swingDurations.last, closeTo(0.55, 1e-6));

      // Advance into Hit and combo into Attack #2 (combo speed scales forwardSwing!)
      hero.stepHero(0.56, heldWasd: null);
      expect(combat.phase, AttackPhase.hit);
      expect(audio.hitCount, 1);

      combat.requestAttack(AttackKind.light);
      expect(combat.comboCount, 1);
      final comboMult = 1.0 + cfg.combo.speedRate;

      // Finish Return + Back Swing of Attack #2 -> forwardSwing plays at combo-scaled duration
      hero.stepHero(combat.phaseDuration + 0.005, heldWasd: null);
      expect(combat.phase, AttackPhase.backSwing);
      hero.stepHero(combat.currentBackDuration + 0.005, heldWasd: null);
      expect(combat.phase, AttackPhase.forwardSwing);
      expect(audio.swingDurations.length, 2);
      expect(audio.swingDurations.last, closeTo(0.55 / comboMult, 1e-6));

      // Let Attack #2 finish back to idle, then change forwardSwing to ultra-fast 0.05s
      for (var i = 0; i < 60; i++) {
        hero.stepHero(0.02, heldWasd: null);
      }
      expect(combat.phase, AttackPhase.idle);

      cfg = cfg.copyWith(
        sword: cfg.sword.copyWith(
          lightAttack: cfg.sword.lightAttack.copyWith(forwardSwing: 0.05),
        ),
      );
      combat.updateConfig(cfg);

      combat.requestAttack(AttackKind.light);
      hero.stepHero(cfg.sword.lightAttack.backSwing + 0.005, heldWasd: null);
      expect(combat.phase, AttackPhase.forwardSwing);
      expect(audio.swingDurations.length, 3);
      expect(audio.swingDurations.last, closeTo(0.05, 1e-6));
    });
  });

  testWidgets('HUD and TrainingConfigPanel layout cleanly without overflow', (
    tester,
  ) async {
    final cfg = GameConfig.defaults();
    final yaml = cfg.toYamlString();
    final game = CombatPrototypeGame(
      initialConfig: cfg,
      initialYamlSource: yaml,
    );

    for (final viewSize in [const Size(1280, 720), const Size(820, 560)]) {
      tester.view.physicalSize = viewSize;
      tester.view.devicePixelRatio = 1.0;

      // 1) Practice room HUD with config closed -> Weapon Combos panel visible!
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GameHudOverlay(
              game: game,
              isConfigOpen: false,
              onToggleConfig: () {},
              onRestoreGameFocus: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('[J] Light'), findsOneWidget);
      expect(find.text('[K] Medium'), findsOneWidget);
      expect(find.text('[L] Strong'), findsOneWidget);
      expect(find.text('Execution Slash'), findsOneWidget);
      expect(find.text('Whirlwind Flurry'), findsOneWidget);

      // 2) Practice room HUD with config open -> Quick Tune & YAML tabs cleanly laid out
      var open = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                GameHudOverlay(
                  game: game,
                  isConfigOpen: open,
                  onToggleConfig: () => open = !open,
                  onRestoreGameFocus: () {},
                ),
                TrainingConfigPanel(
                  config: cfg,
                  defaultYamlSource: yaml,
                  onConfigUpdated: (_) {},
                  onTextFocusChanged: (_) {},
                  onClose: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to YAML tab and back
      await tester.tap(find.text('YAML Config File'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quick Tune (Live)'));
      await tester.pumpAndSettle();
    }
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  test('Camera viewfinder position setter and +/- 5% zoom controls work accurately', () {
    final cfg = GameConfig.defaults();
    final game = CombatPrototypeGame(
      initialConfig: cfg,
      initialYamlSource: cfg.toYamlString(),
    );
    game.camera.viewfinder.position = Vector2(750, 420);
    expect(game.camera.viewfinder.position.x, closeTo(750, 1e-6));
    expect(game.camera.viewfinder.position.y, closeTo(420, 1e-6));

    expect(game.cameraZoom, closeTo(1.0, 1e-6));
    game.zoomIn();
    expect(game.cameraZoom, closeTo(1.05, 1e-6));
    expect(game.camera.viewfinder.zoom, closeTo(1.05, 1e-6));
    game.zoomIn();
    expect(game.cameraZoom, closeTo(1.10, 1e-6));
    game.zoomOut();
    expect(game.cameraZoom, closeTo(1.05, 1e-6));
    game.zoomOut();
    expect(game.cameraZoom, closeTo(1.00, 1e-6));
    game.zoomOut();
    expect(game.cameraZoom, closeTo(0.95, 1e-6));
    expect(game.camera.viewfinder.zoom, closeTo(0.95, 1e-6));
  });

  test('EnemyProjectile and melee EnemyMonster render cleanly across all attack phases without throwing', () async {
    final rec = ui.PictureRecorder();
    final imgCanvas = ui.Canvas(rec);
    imgCanvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 1008, 100),
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );
    final dummyImg = await rec.endRecording().toImage(1008, 100);

    final bank = SpriteBank(Images());
    bank.pulseSheet = dummyImg;
    bank.ogreIdleSheet = dummyImg;
    bank.ogreWalkSheet = dummyImg;
    bank.ogreAttackSheet = dummyImg;
    bank.witchSheet = dummyImg;
    bank.hitSparkSheet = dummyImg;
    bank.explosionSheet = dummyImg;

    final cfg = GameConfig.defaults();
    final arena = RoomArena(
      roomType: RoomType.battle,
      arenaWidth: 2200,
      arenaHeight: 1500,
      sprites: bank,
      obstacles: const [],
      visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
    );

    // 1. EnemyProjectile render regression check (previously threw on self-referencing static Paints)
    final proj = EnemyProjectile(
      origin: Vector2(400, 300),
      direction: Vector2(1, 0),
      speed: 300,
      damage: 15,
      radius: 11,
      sprites: bank,
      arena: arena,
      heroPosGetter: () => Vector2(600, 300),
      heroRadiusGetter: () => 20,
      onHitHero: (_) {},
    );
    final renderRec = ui.PictureRecorder();
    final canvas = ui.Canvas(renderRec);
    proj.update(0.05);
    expect(() => proj.render(canvas), returnsNormally);

    // 2. Melee EnemyMonster windup -> striking -> cooldown cycle renders cleanly & deals damage
    var heroDamageTaken = 0.0;
    final melee = EnemyMonster(
      archetype: MonsterArchetype.melee,
      spawnPos: Vector2(420, 300),
      sprites: bank,
      arena: arena,
      visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      configGetter: () => cfg,
      cameraWidthGetter: () => 1280,
      heroPosGetter: () => Vector2(460, 300),
      heroRadiusGetter: () => 20,
      siblingsGetter: () => const [],
      onDamageHero: (d) => heroDamageTaken += d,
      onKilled: (_) {},
      hpMultiplier: 1.0,
      damageMultiplier: 1.0,
      speedMultiplier: 1.0,
      tierNumber: 1,
    );

    // Step through chasing -> windup -> striking -> cooldown and render every step
    for (var i = 0; i < 40; i++) {
      melee.update(0.05);
      expect(() => melee.render(canvas), returnsNormally);
    }
    expect(heroDamageTaken, greaterThan(0.0));
    renderRec.endRecording().dispose();
    dummyImg.dispose();
  });

  group('TrainingConfigPanel Unified Movement Sliders', () {
    testWidgets('TrainingConfigPanel renders unified movement sliders & checkboxes cleanly without overflow', (
      tester,
    ) async {
      var cfg = GameConfig.defaults();
      final defaultYaml = cfg.toYamlString();

      Future<void> pumpPanel(Size viewSize) async {
        tester.view.physicalSize = viewSize;
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return TrainingConfigPanel(
                    config: cfg,
                    defaultYamlSource: defaultYaml,
                    onConfigUpdated: (updated) => setState(() => cfg = updated),
                    onTextFocusChanged: (_) {},
                    onClose: () {},
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      for (final viewSize in [const Size(1280, 720), const Size(820, 560)]) {
        cfg = GameConfig.defaults();
        await pumpPanel(viewSize);

        expect(
          find.text('Physics Movement (Mass / Force / Friction / Circle Cheat)'),
          findsOneWidget,
        );
        expect(find.text('Hero Mass (m)'), findsOneWidget);
        expect(find.text('Hero Force (F -> a = F / m)'), findsOneWidget);
        expect(
          find.text('Hero Radius (Min Pivot Radius & Hitbox)'),
          findsOneWidget,
        );

        // Scroll to and toggle Keep high momentum during attacks checkbox (default true -> false)
        final keepMomFinder = find.text('Keep high momentum during attacks');
        await tester.scrollUntilVisible(
          keepMomFinder,
          120,
          scrollable: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.ensureVisible(keepMomFinder);
        await tester.pumpAndSettle();
        expect(cfg.hero.keepMomentumDuringAttacks, isTrue);
        await tester.tap(keepMomFinder);
        await tester.pumpAndSettle();
        expect(cfg.hero.keepMomentumDuringAttacks, isFalse);
      }

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    });
  });

  group('Battle Room Monster Drops (30% chance, 75% Heal / 25% Energy)', () {
    test('Defaults to 30% drop chance, 75% heal / 25% energy split, 50% HP heal, 25% energy restore and round-trips YAML cleanly', () {
      final def = GameConfig.defaults();
      expect(def.battleRoom.monsterDropChance, closeTo(0.30, 1e-6));
      expect(def.battleRoom.healDropSharePercent, closeTo(75.0, 1e-6));
      expect(def.battleRoom.energyDropSharePercent, closeTo(25.0, 1e-6));
      expect(def.battleRoom.healthPackHealPercent, closeTo(50.0, 1e-6));
      expect(def.battleRoom.energyPackRestorePercent, closeTo(25.0, 1e-6));

      final modified = def.copyWith(
        battleRoom: def.battleRoom.copyWith(
          monsterDropChance: 0.45,
          healDropSharePercent: 60.0,
          healthPackHealPercent: 55.0,
          energyPackRestorePercent: 35.0,
        ),
      );
      final parsed = GameConfig.fromYamlString(modified.toYamlString());
      expect(parsed.battleRoom.monsterDropChance, closeTo(0.45, 1e-6));
      expect(parsed.battleRoom.healDropSharePercent, closeTo(60.0, 1e-6));
      expect(parsed.battleRoom.energyDropSharePercent, closeTo(40.0, 1e-6));
      expect(parsed.battleRoom.healthPackHealPercent, closeTo(55.0, 1e-6));
      expect(parsed.battleRoom.energyPackRestorePercent, closeTo(35.0, 1e-6));
    });

    test('Drops only in Battle Room at 30% threshold, splits 75% heal (50% max HP) / 25% energy (25% max EN), skips full bars, and renders cleanly', () {
      final cfg = GameConfig.defaults();
      final game = CombatPrototypeGame(
        initialConfig: cfg,
        initialYamlSource: cfg.toYamlString(),
      );
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.battle,
        arenaWidth: 2200,
        arenaHeight: 1500,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      final hero = HeroComponent(
        startPos: Vector2(500, 500),
        sprites: sprites,
        combat: HeroCombatController(config: cfg),
        movement: HeroMovementController(config: cfg),
        configGetter: () => cfg,
        arenaGetter: () => arena,
        targetsGetter: () => const [],
        onHeroDied: () {},
      );
      game.hero = hero;

      // 1. Does NOT drop in Training Room even on roll 0.0
      game.currentRoom = RoomType.training;
      expect(
        game.maybeDropHealthPackAt(Vector2(540, 500), rollOverride: 0.0),
        isNull,
      );
      expect(game.activeHealthPacks, isEmpty);

      // 2. In Battle Room: roll >= 0.30 does NOT drop; roll < 0.30 drops!
      game.currentRoom = RoomType.battle;
      expect(
        game.maybeDropHealthPackAt(Vector2(540, 500), rollOverride: 0.30),
        isNull,
      );
      expect(
        game.maybeDropHealthPackAt(Vector2(540, 500), rollOverride: 0.75),
        isNull,
      );
      expect(game.activeHealthPacks, isEmpty);

      // 3. typeRoll < 0.75 -> Health drop (heals 50% of 250 = +125 HP)
      final healPack = game.maybeDropHealthPackAt(
        Vector2(500, 500),
        rollOverride: 0.29,
        typeRollOverride: 0.74,
      );
      expect(healPack, isNotNull);
      expect(healPack!.kind, DropPickupKind.health);
      expect(game.activeHealthPacks.length, 1);

      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);
      expect(() => healPack.render(canvas), returnsNormally);

      // Hero at full HP (250/250) does NOT waste the health pack
      healPack.update(0.05);
      expect(healPack.isCollected, isFalse);
      expect(hero.hp, closeTo(250.0, 1e-6));

      // Hero takes 150 damage (100/250 HP) -> picking up pack heals 50% of 250 = +125 HP -> 225/250!
      hero.takeDamage(150.0);
      expect(hero.hp, closeTo(100.0, 1e-6));
      healPack.update(0.05);
      expect(healPack.isCollected, isTrue);
      expect(hero.hp, closeTo(225.0, 1e-6));
      expect(game.activeHealthPacks, isEmpty);

      // Second health pack clamps cleanly at maxHp (250/250)
      final healPack2 = game.maybeDropHealthPackAt(
        Vector2(500, 500),
        rollOverride: 0.05,
        typeRollOverride: 0.10,
      );
      expect(healPack2, isNotNull);
      healPack2!.update(0.05);
      expect(healPack2.isCollected, isTrue);
      expect(hero.hp, closeTo(250.0, 1e-6));

      // 4. typeRoll >= 0.75 -> Energy drop (restores 25% of 100 = +25 EN)
      final energyPack = game.maybeDropHealthPackAt(
        Vector2(500, 500),
        rollOverride: 0.15,
        typeRollOverride: 0.75,
      );
      expect(energyPack, isNotNull);
      expect(energyPack!.kind, DropPickupKind.energy);
      expect(() => energyPack.render(canvas), returnsNormally);

      // Hero at full energy (100/100) does NOT waste the energy drop
      hero.energy = 100.0;
      energyPack.update(0.05);
      expect(energyPack.isCollected, isFalse);
      expect(hero.energy, closeTo(100.0, 1e-6));

      // Hero spends energy (40/100) -> picking up energy pack restores +25 EN -> 65/100!
      hero.energy = 40.0;
      energyPack.update(0.05);
      expect(energyPack.isCollected, isTrue);
      expect(hero.energy, closeTo(65.0, 1e-6));
      expect(game.activeHealthPacks, isEmpty);

      // Energy drop clamps cleanly at maxEnergy (100/100)
      hero.energy = 90.0;
      final energyPack2 = game.maybeDropHealthPackAt(
        Vector2(500, 500),
        rollOverride: 0.10,
        typeRollOverride: 0.99,
      );
      expect(energyPack2, isNotNull);
      energyPack2!.update(0.05);
      expect(energyPack2.isCollected, isTrue);
      expect(hero.energy, closeTo(100.0, 1e-6));

      rec.endRecording().dispose();
    });
  });

  group('Early Combo Input Buffering (dial combos early or in Hit window)', () {
    test('Rapidly dialing JJL during Attack #1 executes all 3 hits with combo speedup and 2.0x Execution Slash', () {
      final cfg = GameConfig.defaults();
      expect(cfg.combo.allowEarlyComboBuffer, isTrue);

      final startedSwings = <ActiveSwingSpec>[];
      final hitLogs = <HitLogEntry>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: startedSwings.add,
        onHitLog: hitLogs.add,
      );

      // Dial J, J, L rapidly while still in Attack #1 Back Swing!
      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.phase, AttackPhase.backSwing);
      ctrl.update(0.02);
      ctrl.requestAttack(AttackKind.light);
      ctrl.update(0.02);
      ctrl.requestAttack(AttackKind.strong);

      // Attack #1 was NOT cancelled; J and L are buffered and previewed on HUD!
      expect(ctrl.phase, AttackPhase.backSwing);
      expect(ctrl.bufferedAttackKinds, [AttackKind.light, AttackKind.strong]);
      expect(ctrl.displayComboSequence, [
        AttackKind.light,
        AttackKind.light,
        AttackKind.strong,
      ]);

      // Step simulation with small frames until idle (no more keypresses!)
      for (var i = 0; i < 200 && ctrl.phase != AttackPhase.idle; i++) {
        ctrl.update(0.015);
      }

      expect(ctrl.phase, AttackPhase.idle);
      expect(ctrl.bufferedAttackKinds, isEmpty);
      expect(startedSwings.length, 3);
      expect(startedSwings[0].kind, AttackKind.light);
      expect(startedSwings[0].attackNumberInCombo, 1);
      expect(startedSwings[1].kind, AttackKind.light);
      expect(startedSwings[1].attackNumberInCombo, 2);
      expect(startedSwings[2].kind, AttackKind.strong);
      expect(startedSwings[2].attackNumberInCombo, 3);
      expect(startedSwings[2].comboMove?.sequenceCode, 'JJL');
      expect(
        startedSwings[2].damage,
        closeTo(cfg.sword.strongAttack.damage * 2.0, 1e-6),
      );
      expect(
        hitLogs.any((l) => l.category == HitLogCategory.tooEarly),
        isFalse,
      );
    });

    test('Cannot early-buffer a second combo: spamming JJJJJJ on a JJ combo or JJLLKJJJ early is blocked', () {
      // 1. Custom simple 2-hit JJ combo: spamming JJJJJJJJ early must NEVER chain into increased speed!
      final base = GameConfig.defaults();
      final jjCombo = WeaponComboMove(
        name: 'Double Slash',
        sequence: const [AttackKind.light, AttackKind.light],
        description: 'Quick 2-hit slash',
        damageMultiplier: 1.5,
      );
      for (final cancelEarly in [true, false]) {
        final jjCfg = base.copyWith(
          combo: base.combo.copyWith(cancelHitOnEarlyPress: cancelEarly),
          sword: base.sword.copyWith(combos: [jjCombo]),
        );
        final swings = <ActiveSwingSpec>[];
        final ctrl = HeroCombatController(
          config: jjCfg,
          onEnterHitPhase: (_) => true,
          onUpdateHitPhase: (_) => true,
          onSwingStarted: swings.add,
        );

        // Rapidly mash J 8 times during Attack #1
        for (var i = 0; i < 8; i++) {
          ctrl.requestAttack(AttackKind.light);
          ctrl.update(0.01);
        }

        // Advance until idle
        for (var i = 0; i < 200 && ctrl.phase != AttackPhase.idle; i++) {
          ctrl.update(0.015);
        }

        // Executes the dialed JJ combo once (2 hits) and stops — never chains into a 2nd combo!
        expect(swings.length, 2);
        expect(swings.last.attackNumberInCombo, 2);
        expect(swings.last.comboMove?.sequenceCode, 'JJ');
      }

      // 2. On Sword, rapidly dialing JJLLKJJJ early must NOT chain JJL into LKJJJ with accumulated speed!
      final swordSwings = <ActiveSwingSpec>[];
      final ctrl = HeroCombatController(
        config: base,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: swordSwings.add,
      );
      const seq = [
        AttackKind.light,
        AttackKind.light,
        AttackKind.strong,
        AttackKind.strong,
        AttackKind.medium,
        AttackKind.light,
        AttackKind.light,
        AttackKind.light,
      ];
      for (final k in seq) {
        ctrl.requestAttack(k);
        ctrl.update(0.01);
      }
      for (var i = 0; i < 400 && ctrl.phase != AttackPhase.idle; i++) {
        ctrl.update(0.015);
      }
      expect(ctrl.phase, AttackPhase.idle);
      // Executes only the first dialed combo (JJL Execution Slash, 3 swings) and stops!
      expect(swordSwings.length, 3);
      expect(swordSwings.last.attackNumberInCombo, 3);
      expect(swordSwings.last.comboMove?.sequenceCode, 'JJL');
    });

    test('After completing an early-dialed combo (JJL), only Hit-window presses can continue with increased speed', () {
      final cfg = GameConfig.defaults();
      final startedSwings = <ActiveSwingSpec>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: startedSwings.add,
      );

      // 1. Dial JJL early during Attack #1 -> executes all 3 hits up to Execution Slash (JJL)
      ctrl.requestAttack(AttackKind.light);
      ctrl.requestAttack(AttackKind.light);
      ctrl.requestAttack(AttackKind.strong);

      // Advance until the 3rd swing (JJL Execution Slash) is in its Back Swing
      for (var i = 0; i < 200 && startedSwings.length < 3; i++) {
        ctrl.update(0.01);
      }
      expect(startedSwings.length, 3);
      expect(startedSwings.last.comboMove?.sequenceCode, 'JJL');
      expect(ctrl.phase, AttackPhase.backSwing);

      // Helper: advance current swing to Hit phase, press `kind` inside Hit, then advance to next swing
      void pressInHitWindow(AttackKind kind) {
        for (var i = 0; i < 200 && ctrl.phase != AttackPhase.hit; i++) {
          ctrl.update(0.005);
        }
        expect(ctrl.phase, AttackPhase.hit);
        expect(ctrl.currentAttackDealtDamage, isTrue);
        final prevCount = startedSwings.length;
        ctrl.requestAttack(kind);
        expect(ctrl.comboCount, greaterThan(0));
        expect(ctrl.speedMultiplier, greaterThan(1.0));
        for (var i = 0; i < 200 && startedSwings.length == prevCount; i++) {
          ctrl.update(0.005);
        }
        expect(startedSwings.length, prevCount + 1);
      }

      // 2. Continue from JJL's Hit window into L, then verify early-buffering K during L is REJECTED
      // on a fresh controller, while timing L, K, J, J, J inside each Hit window completes LKJJJ!
      pressInHitWindow(AttackKind.strong); // #4: L
      expect(startedSwings.last.attackNumberInCombo, 4);

      pressInHitWindow(AttackKind.medium); // #5: K
      expect(startedSwings.last.attackNumberInCombo, 5);

      pressInHitWindow(AttackKind.light); // #6: J
      pressInHitWindow(AttackKind.light); // #7: J
      pressInHitWindow(AttackKind.light); // #8: J -> LKJJJ (3x Whirlwind Flurry)!
      expect(startedSwings.last.attackNumberInCombo, 8);
      expect(startedSwings.last.comboMove?.sequenceCode, 'LKJJJ');

      // Finish the 3x spin burst cleanly
      for (var i = 0; i < 200 && ctrl.phase != AttackPhase.idle; i++) {
        ctrl.update(0.01);
      }
      expect(startedSwings.length, 10);
      expect(startedSwings.last.repeatIndex, 3);

      // 3. Verify that after chaining into L via JJL's Hit window, pressing K EARLY (during L's Back Swing)
      // does NOT early-buffer K — it drops the combo!
      ctrl.resetAll();
      startedSwings.clear();
      ctrl.requestAttack(AttackKind.light);
      ctrl.requestAttack(AttackKind.light);
      ctrl.requestAttack(AttackKind.strong);
      for (var i = 0; i < 200 && startedSwings.length < 3; i++) {
        ctrl.update(0.01);
      }
      pressInHitWindow(AttackKind.strong); // #4: L starts in Back Swing with comboCount = 3
      expect(ctrl.phase, AttackPhase.backSwing);
      expect(ctrl.comboCount, 3);

      // Press K early during L's Back Swing -> NOT allowed to early-buffer a 2nd combo!
      ctrl.requestAttack(AttackKind.medium);
      expect(ctrl.bufferedAttackKinds, isEmpty);
      expect(ctrl.comboCount, 0);
      expect(ctrl.speedMultiplier, 1.0);
    });

    test('LKJJJ drops entire combo on a missed hit so next input starts fresh at 1.0x speed', () {
      final cfg = GameConfig.defaults();
      final startedSwings = <ActiveSwingSpec>[];
      final hitLogs = <HitLogEntry>[];
      var hitFlag = true;
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (swing) {
          // Hit #1 (L) connects, Hit #2 (K) misses!
          hitFlag = swing.swingId != 2;
          return hitFlag;
        },
        onUpdateHitPhase: (_) => hitFlag,
        onSwingStarted: startedSwings.add,
        onHitLog: hitLogs.add,
      );

      // Dial full LKJJJ early
      ctrl.requestAttack(AttackKind.strong); // L
      ctrl.requestAttack(AttackKind.medium); // K
      ctrl.requestAttack(AttackKind.light); // J
      ctrl.requestAttack(AttackKind.light); // J
      ctrl.requestAttack(AttackKind.light); // J
      expect(ctrl.bufferedAttackKinds.length, 4);

      for (var i = 0; i < 250 && ctrl.phase != AttackPhase.idle; i++) {
        ctrl.update(0.015);
      }

      // Hit #1 connected -> Hit #2 started at combo #2 -> Hit #2 missed -> remaining J,J,J dropped!
      expect(ctrl.phase, AttackPhase.idle);
      expect(startedSwings.length, 2);
      expect(startedSwings[0].attackNumberInCombo, 1);
      expect(startedSwings[1].attackNumberInCombo, 2);
      expect(ctrl.comboCount, 0);
      expect(ctrl.speedMultiplier, 1.0);
      expect(ctrl.bufferedAttackKinds, isEmpty);
      expect(hitLogs.last.category, HitLogCategory.miss);

      // Any subsequent attack starts fresh from combo #1 with 1.0x speed
      ctrl.requestAttack(AttackKind.light);
      expect(ctrl.comboCount, 0);
      expect(ctrl.speedMultiplier, 1.0);
      expect(startedSwings.last.attackNumberInCombo, 1);
    });

    test('Dropping combo with invalid key (JJK on JJL) executes JJ as a combo and stops without executing K', () {
      final base = GameConfig.defaults();

      // 1. Rapidly inputting JJK during Attack #1 executes JJ as a 2-hit combo and stops (both cancelHitOnEarlyPress modes)
      for (final cancelEarly in [true, false]) {
        final cfg = base.copyWith(
          combo: base.combo.copyWith(cancelHitOnEarlyPress: cancelEarly),
        );
        final swings = <ActiveSwingSpec>[];
        final ctrl = HeroCombatController(
          config: cfg,
          onEnterHitPhase: (_) => true,
          onUpdateHitPhase: (_) => true,
          onSwingStarted: swings.add,
        );

        ctrl.requestAttack(AttackKind.light); // J
        ctrl.update(0.02);
        ctrl.requestAttack(AttackKind.light); // J (valid prefix of JJL)
        expect(ctrl.bufferedAttackKinds, [AttackKind.light]);
        ctrl.requestAttack(AttackKind.medium); // K (NOT part of JJL, pressed before Hit!)

        // Attack #1 was NOT cancelled and buffered J is preserved; K is NOT buffered!
        expect(ctrl.phase, AttackPhase.backSwing);
        expect(ctrl.currentAttackKind, AttackKind.light);
        expect(ctrl.bufferedAttackKinds, [AttackKind.light]);

        // Even pressing L right after K (JJKL) cannot revive JJL!
        ctrl.requestAttack(AttackKind.strong);
        expect(ctrl.bufferedAttackKinds, [AttackKind.light]);

        for (var i = 0; i < 200 && ctrl.phase != AttackPhase.idle; i++) {
          ctrl.update(0.015);
        }

        expect(ctrl.phase, AttackPhase.idle);
        expect(swings.length, 2);
        expect(swings[0].kind, AttackKind.light);
        expect(swings[0].attackNumberInCombo, 1);
        expect(swings[1].kind, AttackKind.light);
        expect(swings[1].attackNumberInCombo, 2); // executed as a combo!
        expect(swings.any((s) => s.kind == AttackKind.medium), isFalse);
        expect(swings.any((s) => s.comboMove != null), isFalse);
      }

      // 2. Pressing K during Attack #1 Return or during Attack #2 Back Swing ALSO finishes JJ as a combo and stops!
      final noSkipBase = base.copyWith(
        combo: base.combo.copyWith(skipReturnOnCombo: false),
      );
      for (final pressDuringReturn in [true, false]) {
        final swings = <ActiveSwingSpec>[];
        final ctrl = HeroCombatController(
          config: noSkipBase,
          onEnterHitPhase: (_) => true,
          onUpdateHitPhase: (_) => true,
          onSwingStarted: swings.add,
        );
        ctrl.requestAttack(AttackKind.light);
        ctrl.requestAttack(AttackKind.light);

        if (pressDuringReturn) {
          for (var i = 0; i < 100 && ctrl.phase != AttackPhase.returnPhase; i++) {
            ctrl.update(0.01);
          }
          expect(ctrl.phase, AttackPhase.returnPhase);
        } else {
          for (var i = 0; i < 150 && swings.length < 2; i++) {
            ctrl.update(0.01);
          }
          expect(swings.length, 2);
          expect(ctrl.phase, AttackPhase.backSwing);
        }

        ctrl.requestAttack(AttackKind.medium); // K pressed early before Hit!
        for (var i = 0; i < 200 && ctrl.phase != AttackPhase.idle; i++) {
          ctrl.update(0.015);
        }

        expect(ctrl.phase, AttackPhase.idle);
        expect(swings.length, 2);
        expect(swings[0].kind, AttackKind.light);
        expect(swings[1].kind, AttackKind.light);
        expect(swings[1].attackNumberInCombo, 2);
      }

      // 3. If Attack #1 of JJK misses all enemies, miss rule still drops the buffered J
      final missSwings = <ActiveSwingSpec>[];
      final missCtrl = HeroCombatController(
        config: base,
        onEnterHitPhase: (_) => false,
        onUpdateHitPhase: (_) => false,
        onSwingStarted: missSwings.add,
      );
      missCtrl.requestAttack(AttackKind.light);
      missCtrl.requestAttack(AttackKind.light);
      missCtrl.requestAttack(AttackKind.medium);
      for (var i = 0; i < 150 && missCtrl.phase != AttackPhase.idle; i++) {
        missCtrl.update(0.015);
      }
      expect(missSwings.length, 1);
      expect(missCtrl.comboCount, 0);
    });

    test('Invalid keys LKJK and LKL on Sword execute valid prefixes (LKJ / LK) as combos and stop', () {
      final cfg = GameConfig.defaults();

      // 1. LKJK executes L -> K -> J as a 3-hit combo and stops without executing the 2nd K
      final lkjkSwings = <ActiveSwingSpec>[];
      final ctrl = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: lkjkSwings.add,
      );
      ctrl.requestAttack(AttackKind.strong); // L
      ctrl.update(0.02);
      ctrl.requestAttack(AttackKind.medium); // K
      ctrl.requestAttack(AttackKind.light); // J
      expect(ctrl.bufferedAttackKinds, [AttackKind.medium, AttackKind.light]);
      ctrl.requestAttack(AttackKind.medium); // invalid K -> dropped, LKJ preserved!
      expect(ctrl.bufferedAttackKinds, [AttackKind.medium, AttackKind.light]);

      for (var i = 0; i < 250 && ctrl.phase != AttackPhase.idle; i++) {
        ctrl.update(0.015);
      }
      expect(ctrl.phase, AttackPhase.idle);
      expect(lkjkSwings.map((s) => s.kind).toList(), [
        AttackKind.strong,
        AttackKind.medium,
        AttackKind.light,
      ]);
      expect(lkjkSwings.map((s) => s.attackNumberInCombo).toList(), [1, 2, 3]);
      expect(lkjkSwings.any((s) => s.comboMove != null), isFalse);

      // 2. LKL executes L -> K as a 2-hit combo and stops without executing the 2nd L
      final lklSwings = <ActiveSwingSpec>[];
      final ctrl2 = HeroCombatController(
        config: cfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
        onSwingStarted: lklSwings.add,
      );
      ctrl2.requestAttack(AttackKind.strong); // L
      ctrl2.update(0.02);
      ctrl2.requestAttack(AttackKind.medium); // K
      ctrl2.requestAttack(AttackKind.strong); // invalid L -> dropped, LK preserved!

      for (var i = 0; i < 200 && ctrl2.phase != AttackPhase.idle; i++) {
        ctrl2.update(0.015);
      }
      expect(ctrl2.phase, AttackPhase.idle);
      expect(lklSwings.map((s) => s.kind).toList(), [
        AttackKind.strong,
        AttackKind.medium,
      ]);
      expect(lklSwings.map((s) => s.attackNumberInCombo).toList(), [1, 2]);

      // 3. Standalone K (no Sword combo starts with K) does NOT early-buffer, and combos when pressed in Hit window
      ctrl.resetAll();
      ctrl.requestAttack(AttackKind.medium); // K
      ctrl.update(0.02);
      ctrl.requestAttack(AttackKind.strong); // early L -> not buffered
      expect(ctrl.bufferedAttackKinds, isEmpty);
      expect(ctrl.comboCount, 0);

      ctrl.resetAll();
      ctrl.requestAttack(AttackKind.medium); // K
      while (ctrl.phase != AttackPhase.hit) {
        ctrl.update(0.01);
      }
      expect(ctrl.currentAttackDealtDamage, isTrue);
      ctrl.requestAttack(AttackKind.light); // J pressed in Hit window!
      expect(ctrl.comboCount, 1);
      expect(ctrl.speedMultiplier, greaterThan(1.0));
    });

    test('skipReturnOnCombo defaults to true (skips Return) and plays full Return when disabled, with YAML round-trip', () {
      final defaultCfg = GameConfig.defaults();
      expect(defaultCfg.combo.skipReturnOnCombo, isTrue);

      final noSkipCfg = defaultCfg.copyWith(
        combo: defaultCfg.combo.copyWith(skipReturnOnCombo: false),
      );
      final roundTripped = GameConfig.fromYamlString(noSkipCfg.toYamlString());
      expect(roundTripped.combo.skipReturnOnCombo, isFalse);
      expect(roundTripped.combo.allowEarlyComboBuffer, isTrue);

      // 1. Disabled (skipReturnOnCombo: false): plays Return before starting Attack #2
      final ctrlNormal = HeroCombatController(
        config: noSkipCfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
      );
      ctrlNormal.requestAttack(AttackKind.light);
      ctrlNormal.requestAttack(AttackKind.light); // early-buffered J
      var sawReturnBetweenSwings = false;
      var swingsSeen = 0;
      ctrlNormal.onSwingStarted = (_) => swingsSeen++;
      for (var i = 0; i < 120 && swingsSeen < 1; i++) {
        ctrlNormal.update(0.01);
        if (ctrlNormal.phase == AttackPhase.returnPhase) {
          sawReturnBetweenSwings = true;
        }
      }
      expect(swingsSeen, 1);
      expect(sawReturnBetweenSwings, isTrue);

      // 2. Default (skipReturnOnCombo: true): skips Return completely on BOTH early-buffered AND timed Hit combos!
      final ctrlSkip = HeroCombatController(
        config: defaultCfg,
        onEnterHitPhase: (_) => true,
        onUpdateHitPhase: (_) => true,
      );
      // 2a. Timed Hit-window combo skips Return immediately into Back Swing!
      ctrlSkip.requestAttack(AttackKind.light);
      while (ctrlSkip.phase != AttackPhase.hit) {
        ctrlSkip.update(0.01);
      }
      ctrlSkip.requestAttack(AttackKind.medium);
      expect(ctrlSkip.comboCount, 1);
      expect(ctrlSkip.phase, AttackPhase.backSwing);
      expect(ctrlSkip.currentAttackKind, AttackKind.medium);

      // 2b. Early-buffered combo also skips Return between swings!
      ctrlSkip.resetAll();
      final skipPhases = <AttackPhase>[];
      var skipSwings = 0;
      ctrlSkip.onSwingStarted = (_) => skipSwings++;
      ctrlSkip.requestAttack(AttackKind.light);
      ctrlSkip.requestAttack(AttackKind.light);
      for (var i = 0; i < 120 && skipSwings < 2; i++) {
        ctrlSkip.update(0.01);
        skipPhases.add(ctrlSkip.phase);
      }
      expect(skipSwings, 2);
      expect(skipPhases.contains(AttackPhase.returnPhase), isFalse);
    });
  });

  group('Walk during attacks & combos (hero.walkDuringAttacks)', () {
    test('Defaults to false, round-trips YAML, and locks movement during attacks when disabled', () {
      final def = GameConfig.defaults();
      expect(def.hero.walkDuringAttacks, isFalse);

      final enabled = def.copyWith(
        hero: def.hero.copyWith(walkDuringAttacks: true),
      );
      final parsed = GameConfig.fromYamlString(enabled.toYamlString());
      expect(parsed.hero.walkDuringAttacks, isTrue);

      // When both walkDuringAttacks and keepMomentumDuringAttacks are false, holding WASD during a stationary attack produces zero displacement
      final lockedCfg = def.copyWith(
        hero: def.hero.copyWith(keepMomentumDuringAttacks: false),
      );
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.training,
        arenaWidth: 1400,
        arenaHeight: 900,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      final move = HeroMovementController(config: lockedCfg);
      final combat = HeroCombatController(config: lockedCfg);
      final hero = HeroComponent(
        startPos: Vector2(500, 500),
        sprites: sprites,
        combat: combat,
        movement: move,
        configGetter: () => lockedCfg,
        arenaGetter: () => arena,
        targetsGetter: () => const [],
        onHeroDied: () {},
      );

      // Start non-dashing attack, then hold D while attacking
      combat.requestAttack(AttackKind.light, dashAttack: false);
      expect(combat.canWalkNormally, isFalse);
      move.syncHeldMask(WasdBits.d, movementLocked: true);

      final startPos = hero.position.clone();
      hero.stepHero(0.10, heldWasd: Direction8.east);
      expect(hero.position.x, closeTo(startPos.x, 1e-6));
      expect(hero.position.y, closeTo(startPos.y, 1e-6));
    });

    test('When walkDuringAttacks is true, hero moves capped at runSpeed during attacks; keepMomentumDuringAttacks preserves excess traversal speed', () {
      var cfg = GameConfig.defaults().copyWith(
        hero: GameConfig.defaults().hero.copyWith(
          runSpeed: 300.0,
          walkDuringAttacks: true,
          keepMomentumDuringAttacks: false,
        ),
        movement: GameConfig.defaults().movement.copyWith(
          frictionCoefficient: 2.2,
          cheatAccelerationCoefficient: 0.45,
        ),
      );
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.training,
        arenaWidth: 2600,
        arenaHeight: 1600,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      final move = HeroMovementController(config: cfg);
      final combat = HeroCombatController(config: cfg);
      final hero = HeroComponent(
        startPos: Vector2(500, 500),
        sprites: sprites,
        combat: combat,
        movement: move,
        configGetter: () => cfg,
        arenaGetter: () => arena,
        targetsGetter: () => const [],
        onHeroDied: () {},
      );
      final comboSwings = <ActiveSwingSpec>[];
      final origSwingStarted = combat.onSwingStarted;
      combat.onEnterHitPhase = (_) => true;
      combat.onUpdateHitPhase = (_) => true;
      combat.onSwingStarted = (s) {
        origSwingStarted?.call(s);
        comboSwings.add(s);
      };

      // 1. Ramp into Momentum mode and build high traversal speed (> 450 px/s) by weaving, then start a JJL combo with keepMomentumDuringAttacks: false
      move.syncHeldMask(WasdBits.d, movementLocked: false);
      for (var i = 0; i < 80; i++) {
        hero.stepHero(0.02, heldWasd: Direction8.east);
      }
      for (var cycle = 0; cycle < 3; cycle++) {
        move.syncHeldMask(WasdBits.w | WasdBits.d, movementLocked: false);
        for (var i = 0; i < 10; i++) {
          hero.stepHero(0.02, heldWasd: Direction8.northEast);
        }
        move.syncHeldMask(WasdBits.s | WasdBits.d, movementLocked: false);
        for (var i = 0; i < 10; i++) {
          hero.stepHero(0.02, heldWasd: Direction8.southEast);
        }
      }
      expect(move.currentSpeed, greaterThan(450.0));

      // Attacking drops excess speed cleanly down to runSpeed (300) and moves smoothly during JJL!
      combat.requestAttack(AttackKind.light, dashAttack: false);
      combat.requestAttack(AttackKind.light, dashAttack: false);
      combat.requestAttack(AttackKind.strong, dashAttack: false);
      expect(move.currentSpeed, lessThanOrEqualTo(300.0 + 1e-3));

      move.syncHeldMask(WasdBits.d, movementLocked: true);
      final comboStartX = hero.position.x;
      var elapsed = 0.0;
      while (!combat.canWalkNormally && elapsed < 3.0) {
        hero.stepHero(0.01, heldWasd: Direction8.east);
        if (!combat.canWalkNormally) {
          expect(move.currentSpeed, lessThanOrEqualTo(300.0 + 1e-3));
        }
        elapsed += 0.01;
      }
      expect(combat.canWalkNormally, isTrue);
      expect(comboSwings.length, 3);
      expect(comboSwings.last.comboMove?.sequenceCode, 'JJL');
      expect(hero.position.x - comboStartX, greaterThan(150.0));

      // 2. With keepMomentumDuringAttacks: true, high traversal speed (> 450 px/s) is PRESERVED during an attack!
      cfg = cfg.copyWith(
        hero: cfg.hero.copyWith(
          walkDuringAttacks: false,
          keepMomentumDuringAttacks: true,
        ),
      );
      move.updateConfig(cfg);
      combat.updateConfig(cfg);
      hero.position.setValues(500, 500);
      move.reset();
      move.syncHeldMask(WasdBits.d, movementLocked: false);
      for (var i = 0; i < 80; i++) {
        hero.stepHero(0.02, heldWasd: Direction8.east);
      }
      for (var cycle = 0; cycle < 3; cycle++) {
        move.syncHeldMask(WasdBits.w | WasdBits.d, movementLocked: false);
        for (var i = 0; i < 10; i++) {
          hero.stepHero(0.02, heldWasd: Direction8.northEast);
        }
        move.syncHeldMask(WasdBits.s | WasdBits.d, movementLocked: false);
        for (var i = 0; i < 10; i++) {
          hero.stepHero(0.02, heldWasd: Direction8.southEast);
        }
      }
      final preAttackSpeed = move.currentSpeed;
      expect(preAttackSpeed, greaterThan(450.0));

      combat.requestAttack(AttackKind.strong, dashAttack: false);
      expect(move.currentSpeed, closeTo(preAttackSpeed, 1e-2));
      final xBeforeDriveBy = hero.position.x;
      for (var i = 0; i < 10; i++) {
        hero.stepHero(0.01, heldWasd: Direction8.east);
      }
      expect(hero.position.x - xBeforeDriveBy, greaterThan(35.0));
    });

    testWidgets('TrainingConfigPanel Move during attacks & combos checkbox toggles config cleanly', (
      tester,
    ) async {
      var cfg = GameConfig.defaults();
      final defaultYaml = cfg.toYamlString();
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return TrainingConfigPanel(
                  config: cfg,
                  defaultYamlSource: defaultYaml,
                  onConfigUpdated: (updated) => setState(() => cfg = updated),
                  onTextFocusChanged: (_) {},
                  onClose: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final labelFinder = find.text('Move during attacks & combos');
      await tester.scrollUntilVisible(
        labelFinder,
        120,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(labelFinder);
      await tester.pumpAndSettle();
      expect(labelFinder, findsOneWidget);
      expect(cfg.hero.walkDuringAttacks, isFalse);

      await tester.tap(labelFinder);
      await tester.pumpAndSettle();
      expect(cfg.hero.walkDuringAttacks, isTrue);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    });
  });

  group('Dash attacks toggle (hero.allowDashAttacks)', () {
    test('Defaults to false, round-trips YAML, and disables attack-dash while keeping aim direction', () {
      final def = GameConfig.defaults();
      expect(def.hero.allowDashAttacks, isFalse);

      final enabled = def.copyWith(
        hero: def.hero.copyWith(allowDashAttacks: true),
      );
      final parsedEnabled = GameConfig.fromYamlString(enabled.toYamlString());
      expect(parsedEnabled.hero.allowDashAttacks, isTrue);

      final disabled = def.copyWith(
        hero: def.hero.copyWith(
          allowDashAttacks: false,
          keepMomentumDuringAttacks: false,
        ),
      );
      final parsed = GameConfig.fromYamlString(disabled.toYamlString());
      expect(parsed.hero.allowDashAttacks, isFalse);

      // 1. resolveAttackHeading() returns isDashing: false while preserving aim!
      final moveCheck = HeroMovementController(config: disabled);
      moveCheck.facing = Direction8.south;
      moveCheck.syncHeldMask(WasdBits.w, movementLocked: false);
      final headingCheck = moveCheck.resolveAttackHeading();
      expect(headingCheck.isDashing, isFalse);
      expect(headingCheck.direction, Direction8.north);

      // 2. HeroCombatController + HeroComponent: W + J produces ZERO dash displacement when allowDashAttacks is false
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.training,
        arenaWidth: 1400,
        arenaHeight: 900,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      final move = HeroMovementController(config: disabled);
      final combat = HeroCombatController(config: disabled);
      final hero = HeroComponent(
        startPos: Vector2(500, 500),
        sprites: sprites,
        combat: combat,
        movement: move,
        configGetter: () => disabled,
        arenaGetter: () => arena,
        targetsGetter: () => const [],
        onHeroDied: () {},
      );

      move.syncHeldMask(WasdBits.w, movementLocked: false);
      final heading = move.resolveAttackHeading();
      combat.requestAttack(
        AttackKind.light,
        heldWasd: heading.direction,
        aimAngleRadians: heading.aimAngleRadians,
        dashAttack: true,
      );
      expect(combat.activeSwing?.isDashing, isFalse);
      expect(combat.activeSwing?.dashDistance, 0.0);
      expect(combat.currentDashVelocity.length, 0.0);
      expect(combat.facing, Direction8.north);

      final startPos = hero.position.clone();
      for (var i = 0; i < 40; i++) {
        hero.stepHero(0.01, heldWasd: Direction8.north);
      }
      expect(hero.position.x, closeTo(startPos.x, 1e-6));
      expect(hero.position.y, closeTo(startPos.y, 1e-6));
    });

    testWidgets('TrainingConfigPanel Dash attacks (WASD + J/K/L) checkbox toggles config cleanly', (
      tester,
    ) async {
      var cfg = GameConfig.defaults();
      final defaultYaml = cfg.toYamlString();
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return TrainingConfigPanel(
                  config: cfg,
                  defaultYamlSource: defaultYaml,
                  onConfigUpdated: (updated) => setState(() => cfg = updated),
                  onTextFocusChanged: (_) {},
                  onClose: () {},
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final labelFinder = find.text('Dash attacks (WASD + J/K/L)');
      await tester.scrollUntilVisible(
        labelFinder,
        120,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.ensureVisible(labelFinder);
      await tester.pumpAndSettle();
      expect(labelFinder, findsOneWidget);
      expect(cfg.hero.allowDashAttacks, isFalse);

      await tester.tap(labelFinder);
      await tester.pumpAndSettle();
      expect(cfg.hero.allowDashAttacks, isTrue);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    });

    test('Moving during a combo (early-dialed or Hit-window timed) never changes the combo attack direction', () {
      var cfg = GameConfig.defaults().copyWith(
        hero: GameConfig.defaults().hero.copyWith(
          runSpeed: 240.0,
          walkDuringAttacks: true,
          allowDashAttacks: false,
        ),
        combo: GameConfig.defaults().combo.copyWith(skipReturnOnCombo: false),
      );
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.training,
        arenaWidth: 1600,
        arenaHeight: 1000,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      final move = HeroMovementController(config: cfg);
      final combat = HeroCombatController(config: cfg);
      combat.resolveLiveHeading = move.resolveAttackHeading;
      final hero = HeroComponent(
        startPos: Vector2(600, 500),
        sprites: sprites,
        combat: combat,
        movement: move,
        configGetter: () => cfg,
        arenaGetter: () => arena,
        targetsGetter: () => const [],
        onHeroDied: () {},
      );
      final swings = <ActiveSwingSpec>[];
      final origSwingStarted = combat.onSwingStarted;
      combat.onEnterHitPhase = (_) => true;
      combat.onUpdateHitPhase = (_) => true;
      combat.onSwingStarted = (s) {
        origSwingStarted?.call(s);
        swings.add(s);
      };

      // 1. Early-dialed JJL started facing East while walking North (W) and then West (A) during the combo!
      move.facing = Direction8.east;
      combat.facing = Direction8.east;
      combat.requestAttack(
        AttackKind.light,
        aimAngleRadians: Direction8.east.angleRadians,
        dashAttack: false,
      );
      combat.requestAttack(AttackKind.light);
      combat.requestAttack(AttackKind.strong); // JJL Execution Slash

      // Move North during hit #1, then West during hits #2 & #3
      move.syncHeldMask(WasdBits.w, movementLocked: true);
      final startPos = hero.position.clone();
      var step = 0;
      while (!combat.canWalkNormally && step < 400) {
        if (swings.length >= 2) {
          move.syncHeldMask(WasdBits.a, movementLocked: true);
        }
        hero.stepHero(0.01, heldWasd: swings.length >= 2 ? Direction8.west : Direction8.north);
        step++;
      }

      // Hero actually moved North AND West during the combo...
      expect(hero.position.y, lessThan(startPos.y - 40.0));
      expect(hero.position.x, lessThan(startPos.x - 40.0));
      // ...yet EVERY swing of JJL stayed strictly facing East!
      expect(swings.length, 3);
      expect(swings.last.comboMove?.sequenceCode, 'JJL');
      for (final s in swings) {
        expect(s.direction, Direction8.east);
        expect(s.facingAngleRadians, closeTo(Direction8.east.angleRadians, 1e-6));
      }

      // 2. Timed Hit-window combo while holding West/South during each Hit press ALSO stays locked East!
      swings.clear();
      move.syncHeldMask(0, movementLocked: false);
      move.facing = Direction8.east;
      combat.facing = Direction8.east;

      combat.requestAttack(
        AttackKind.light,
        aimAngleRadians: Direction8.east.angleRadians,
        dashAttack: false,
      );
      move.syncHeldMask(WasdBits.a, movementLocked: true); // walk West while attacking East!

      void triggerTimedHit(AttackKind kind, int wasdMask) {
        move.syncHeldMask(wasdMask, movementLocked: true);
        for (var i = 0; i < 200 && combat.phase != AttackPhase.hit; i++) {
          hero.stepHero(0.005, heldWasd: move.heldDirection);
        }
        expect(combat.phase, AttackPhase.hit);
        final heading = move.resolveAttackHeading();
        combat.requestAttack(
          kind,
          heldWasd: heading.isDashing ? heading.direction : null,
          aimAngleRadians: heading.aimAngleRadians,
          dashAttack: heading.isDashing,
        );
        final prevLen = swings.length;
        for (var i = 0; i < 200 && swings.length == prevLen; i++) {
          hero.stepHero(0.005, heldWasd: move.heldDirection);
        }
      }

      triggerTimedHit(AttackKind.medium, WasdBits.a); // #2 K while moving West
      triggerTimedHit(AttackKind.strong, WasdBits.s); // #3 L while moving South
      expect(swings.length, 3);
      for (final s in swings) {
        expect(s.direction, Direction8.east);
        expect(s.facingAngleRadians, closeTo(Direction8.east.angleRadians, 1e-6));
      }

      // Finish combo to idle -> a fresh Attack #1 CAN aim in the new movement direction (South)!
      for (var i = 0; i < 200 && !combat.canWalkNormally; i++) {
        hero.stepHero(0.01, heldWasd: Direction8.south);
      }
      expect(combat.canWalkNormally, isTrue);
      final freshHeading = move.resolveAttackHeading();
      combat.requestAttack(
        AttackKind.light,
        aimAngleRadians: freshHeading.aimAngleRadians,
        dashAttack: freshHeading.isDashing,
      );
      expect(swings.last.direction, Direction8.south);
    });
  });

  group('Attack performance optimizations', () {
    test('FloatingTextComponent and SpecialAttackVfx render cleanly across full lifecycle without saveLayer', () {
      final rec = ui.PictureRecorder();
      final canvas = ui.Canvas(rec);

      final textVfx = FloatingTextComponent(
        worldPos: Vector2(100, 100),
        text: '-52',
        color: const Color(0xFFFDE047),
        duration: 0.50,
      );
      for (var i = 0; i < 12; i++) {
        textVfx.update(0.04);
        expect(() => textVfx.render(canvas), returnsNormally);
      }

      for (final style in ShockwaveStyle.values) {
        final vfx = SpecialAttackVfx(
          origin: Vector2(200, 200),
          radius: 120,
          style: style,
          angleRadians: 0.4,
          duration: 0.30,
        );
        for (var i = 0; i < 8; i++) {
          vfx.update(0.035);
          expect(() => vfx.render(canvas), returnsNormally);
        }
      }

      rec.endRecording().dispose();
    });

    test('During an active swing, swingProgressNotifier updates continuously while hudNotifier skips redundant intra-phase rebuilds', () {
      final cfg = GameConfig.defaults();
      final game = CombatPrototypeGame(
        initialConfig: cfg,
        initialYamlSource: cfg.toYamlString(),
      );
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.training,
        arenaWidth: 1280,
        arenaHeight: 820,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      game.combat = HeroCombatController(config: cfg);
      game.movement = HeroMovementController(config: cfg);
      game.hero = HeroComponent(
        startPos: Vector2(400, 400),
        sprites: sprites,
        combat: game.combat,
        movement: game.movement,
        configGetter: () => game.config,
        arenaGetter: () => arena,
        targetsGetter: () => const [],
        onHeroDied: () {},
      );
      game.onGameResize(Vector2(1280, 720));
      game.isReady = true;

      var hudRebuilds = 0;
      var progressUpdates = 0;
      game.hudNotifier.addListener(() => hudRebuilds++);
      game.swingProgressNotifier.addListener(() => progressUpdates++);

      // Start an attack and step through 20 frames across backSwing & forwardSwing
      game.combat.requestAttack(AttackKind.strong);
      for (var i = 0; i < 20; i++) {
        game.update(0.01);
      }

      // Playhead updated smoothly on nearly every frame, while full HUD only rebuilt on actual phase transitions!
      expect(progressUpdates, greaterThanOrEqualTo(15));
      expect(hudRebuilds, lessThanOrEqualTo(3));
    });
  });

  group('Energy System & UIOP Character Abilities', () {
    CombatPrototypeGame buildAbilityTestGame({
      GameConfig? config,
      List<CombatTarget> targets = const [],
      List<ArenaObstacle> obstacles = const [],
    }) {
      final cfg = config ?? GameConfig.defaults();
      final game = CombatPrototypeGame(
        initialConfig: cfg,
        initialYamlSource: cfg.toYamlString(),
      );
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.training,
        arenaWidth: 2400,
        arenaHeight: 1600,
        sprites: sprites,
        obstacles: obstacles,
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      game.sprites = sprites;
      game.combat = HeroCombatController(config: cfg);
      game.movement = HeroMovementController(config: cfg);
      game.hero = HeroComponent(
        startPos: Vector2(400, 400),
        sprites: sprites,
        combat: game.combat,
        movement: game.movement,
        configGetter: () => game.config,
        arenaGetter: () => arena,
        targetsGetter: () => targets,
        onHeroDied: () {},
      );
      game.isReady = true;
      return game;
    }

    test('Energy starts at 100, regenerates +1.5/s, restores +5 on kill, and blocks unaffordable casts', () {
      final game = buildAbilityTestGame();
      expect(game.hero.maxEnergy, 100.0);
      expect(game.hero.energy, 100.0);

      // Spend 40 energy (Fire Shield) -> 60
      expect(game.useFireShield(), isTrue);
      expect(game.hero.energy, closeTo(60.0, 1e-6));

      // Passive regen: 3 seconds -> +4.5 energy -> 64.5
      for (var i = 0; i < 60; i++) {
        game.hero.stepHero(0.05, heldWasd: null);
      }
      expect(game.hero.energy, closeTo(64.5, 1e-3));

      // Restore 5 energy on kill -> 69.5
      game.hero.restoreEnergy(game.config.abilities.energyOnKill);
      expect(game.hero.energy, closeTo(69.5, 1e-3));

      // Clamped at 100 max energy
      game.hero.restoreEnergy(50.0);
      expect(game.hero.energy, 100.0);

      // Drain energy below Fire Chain cost (10) -> Fire Chain fails
      game.hero.energy = 5.0;
      expect(game.useFireChain(), isFalse);
      expect(game.hero.energy, closeTo(5.0, 1e-6));
    });

    test('P (Fire Shield): costs 40 energy, lasts 20s, deals 5 DPS in sword radius, absorbs 200 dmg, and refreshes on re-press', () {
      final targetIn = _MockCombatTarget(position: Vector2(480, 400), bodyRadius: 20.0);
      final targetOut = _MockCombatTarget(position: Vector2(650, 400), bodyRadius: 20.0);
      final game = buildAbilityTestGame(targets: [targetIn, targetOut]);

      // Cast P via hotkey
      const pDown = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyP,
        logicalKey: LogicalKeyboardKey.keyP,
        timeStamp: Duration(milliseconds: 100),
      );
      game.onKeyEvent(pDown, {LogicalKeyboardKey.keyP});
      expect(game.hero.energy, closeTo(60.0, 1e-6));
      expect(game.hero.isFireShieldActive, isTrue);
      expect(game.hero.fireShieldRemaining, closeTo(200.0, 1e-6));
      expect(game.hero.fireShieldDurationRemaining, closeTo(20.0, 1e-6));

      // Step 2.0 seconds -> 10 fire damage dealt to targetIn, 0 to targetOut
      for (var i = 0; i < 40; i++) {
        game.hero.stepHero(0.05, heldWasd: null);
      }
      expect(targetIn.continuousDamage, closeTo(10.0, 0.5));
      expect(targetOut.continuousDamage, 0.0);
      expect(game.hero.fireShieldDurationRemaining, closeTo(18.0, 0.05));

      // Take 120 damage -> absorbed by shield, hero HP stays 250
      game.hero.takeDamage(120.0);
      expect(game.hero.hp, closeTo(250.0, 1e-6));
      expect(game.hero.fireShieldRemaining, closeTo(80.0, 1e-6));
      expect(game.hero.isFireShieldActive, isTrue);

      // Re-press P -> costs 40 energy, refreshes duration to 20s and restores barrier to 200
      final energyBeforeRefresh = game.hero.energy;
      game.onKeyEvent(pDown, {LogicalKeyboardKey.keyP});
      expect(game.hero.energy, closeTo(energyBeforeRefresh - 40.0, 1e-3));
      expect(game.hero.fireShieldRemaining, closeTo(200.0, 1e-6));
      expect(game.hero.fireShieldDurationRemaining, closeTo(20.0, 1e-6));

      // Clear invuln timer then deal 240 damage -> breaks shield (200 absorbed), 40 overflows to HP
      game.hero.stepHero(0.5, heldWasd: null);
      game.hero.takeDamage(240.0);
      expect(game.hero.isFireShieldActive, isFalse);
      expect(game.hero.fireShieldRemaining, 0.0);
      expect(game.hero.hp, closeTo(210.0, 1e-6));

      // Verify duration expiration after 20s deactivates shield
      game.hero.energy = 100.0;
      game.useFireShield();
      expect(game.hero.isFireShieldActive, isTrue);
      for (var i = 0; i < 405; i++) {
        game.hero.stepHero(0.05, heldWasd: null);
      }
      expect(game.hero.isFireShieldActive, isFalse);
    });

    test('U (Fire Chakram): 5 energy throw, 5% max HP/s (10% when ensnared), free hover & return, and cannot re-throw until back', () {
      final cfg = GameConfig.defaults();
      final target = _MockCombatTarget(
        position: Vector2(540, 400),
        bodyRadius: 20.0,
        mockMaxHp: 1000.0,
      );
      final game = buildAbilityTestGame(config: cfg, targets: [target]);
      game.movement.facing = Direction8.east;
      game.combat.facing = Direction8.east;

      const uDown = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyU,
        logicalKey: LogicalKeyboardKey.keyU,
        timeStamp: Duration(milliseconds: 100),
      );

      // 1st press: throw chakram #1 (costs 5 energy)
      game.onKeyEvent(uDown, {LogicalKeyboardKey.keyU});
      expect(game.hero.energy, closeTo(95.0, 1e-6));
      expect(game.activeChakrams.length, 1);
      final c1 = game.activeChakrams.first;
      expect(c1.phase, ChakramPhase.outbound);
      expect(c1.speed, closeTo(cfg.hero.runSpeed * 2.0, 1e-5));
      expect(c1.radius, closeTo(cfg.hero.hitboxRadius * 2.0, 1e-5));
      expect(c1.maxDistance, closeTo(1280.0, 1e-5));

      // Fly ~0.2s east -> reaches target around x = 400 + (2 * runSpeed) * 0.2
      for (var i = 0; i < 4; i++) {
        c1.update(0.05);
      }
      expect(c1.position.x, closeTo(400.0 + (cfg.hero.runSpeed * 2.0) * 0.2, 1.0));
      expect(target.continuousDamage, greaterThan(0.0));

      // 2nd press while outbound: stops in place for 5s, costs 0 energy!
      game.onKeyEvent(uDown, {LogicalKeyboardKey.keyU});
      expect(game.hero.energy, closeTo(95.0, 1e-6));
      expect(c1.phase, ChakramPhase.hovering);
      expect(c1.hoverRemaining, closeTo(5.0, 1e-5));

      // Hover for 1.0s over un-ensnared 1000 HP target -> deals 5% max HP/s = 50 damage
      final hoverPos = c1.position.clone();
      final dmgBeforeHover = target.continuousDamage;
      for (var i = 0; i < 20; i++) {
        c1.update(0.05);
      }
      expect(c1.position.distanceTo(hoverPos), closeTo(0.0, 1e-6));
      expect(target.continuousDamage - dmgBeforeHover, closeTo(50.0, 0.5));
      expect(c1.hoverRemaining, closeTo(4.0, 0.05));

      // Ensnare the target (3rd ability) -> hover another 1.0s -> deals 10% max HP/s = 100 damage!
      target.isChained = true;
      final dmgBeforeEnsnaredHover = target.continuousDamage;
      for (var i = 0; i < 20; i++) {
        c1.update(0.05);
      }
      expect(
        target.continuousDamage - dmgBeforeEnsnaredHover,
        closeTo(100.0, 0.5),
      );

      // 3rd press while hovering: returns immediately to hero, costs 0 energy!
      game.onKeyEvent(uDown, {LogicalKeyboardKey.keyU});
      expect(game.hero.energy, closeTo(95.0, 1e-6));
      expect(c1.phase, ChakramPhase.returning);

      // While c1 is returning, pressing U again MUST NOT throw a 2nd chakram or spend energy!
      expect(game.useFireChakram(), isFalse);
      game.onKeyEvent(uDown, {LogicalKeyboardKey.keyU});
      expect(game.hero.energy, closeTo(95.0, 1e-6));
      expect(game.activeChakrams.length, 1);

      // Step until c1 returns to the hero -> activeChakrams clears
      for (var i = 0; i < 20 && game.activeChakrams.isNotEmpty; i++) {
        c1.update(0.05);
      }
      expect(game.activeChakrams, isEmpty);

      // Now that c1 is back, pressing U throws a new chakram (costs 5 energy)!
      game.onKeyEvent(uDown, {LogicalKeyboardKey.keyU});
      expect(game.hero.energy, closeTo(90.0, 1e-6));
      expect(game.activeChakrams.length, 1);
      final c2 = game.activeChakrams.first;
      expect(c2.phase, ChakramPhase.outbound);

      // Let c2 travel full 1 screen length -> auto-returns
      for (var i = 0; i < 45; i++) {
        c2.update(0.05);
      }
      expect(c2.phase, ChakramPhase.returning);
    });

    test('O (Fire Ensnare) + I (Fire Spirit): roots enemies, slows attack speed 50%, deals 100 DPS, casts around BOTH hero & spirit, and I teleports free', () {
      final cfg = GameConfig.defaults();
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.battle,
        arenaWidth: 2400,
        arenaHeight: 1600,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );

      // Create two real EnemyMonsters: one near hero (x=470), one far ahead where Fire Spirit travels (x=760)
      var heroHits = 0;
      late EnemyMonster nearMonster;
      late EnemyMonster farMonster;
      final monsters = <EnemyMonster>[];

      final game = CombatPrototypeGame(
        initialConfig: cfg,
        initialYamlSource: cfg.toYamlString(),
      );
      game.sprites = sprites;
      game.combat = HeroCombatController(config: cfg);
      game.movement = HeroMovementController(config: cfg);
      game.hero = HeroComponent(
        startPos: Vector2(400, 400),
        sprites: sprites,
        combat: game.combat,
        movement: game.movement,
        configGetter: () => game.config,
        arenaGetter: () => arena,
        targetsGetter: () => monsters,
        onHeroDied: () {},
      );
      game.isReady = true;

      nearMonster = EnemyMonster(
        archetype: MonsterArchetype.melee,
        spawnPos: Vector2(490, 400), // distance 90 <= sword.range (105) + bodyRadius (24)
        sprites: sprites,
        arena: arena,
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
        configGetter: () => cfg,
        cameraWidthGetter: () => 1280.0,
        heroPosGetter: () => game.hero.position,
        heroRadiusGetter: () => game.hero.hitboxRadius,
        siblingsGetter: () => monsters,
        onDamageHero: (_) => heroHits += 1,
        onKilled: (_) {},
        hpMultiplier: 5.0,
        damageMultiplier: 1.0,
        speedMultiplier: 1.0,
        tierNumber: 1,
      );
      farMonster = EnemyMonster(
        archetype: MonsterArchetype.melee,
        spawnPos: Vector2(760, 400), // far from hero, near spirit after 1.0s
        sprites: sprites,
        arena: arena,
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
        configGetter: () => cfg,
        cameraWidthGetter: () => 1280.0,
        heroPosGetter: () => game.hero.position,
        heroRadiusGetter: () => game.hero.hitboxRadius,
        siblingsGetter: () => monsters,
        onDamageHero: (_) => heroHits += 1,
        onKilled: (_) {},
        hpMultiplier: 5.0,
        damageMultiplier: 1.0,
        speedMultiplier: 1.0,
        tierNumber: 1,
      );
      monsters.addAll([nearMonster, farMonster]);

      // Override active targets via direct apply check + real spirit movement
      final spirit = FireSpiritComponent(
        origin: game.hero.position.clone(),
        directionAngle: 0.0,
        speed: cfg.hero.runSpeed,
        radius: cfg.hero.hitboxRadius * cfg.abilities.fireSpirit.radiusHeroMultiplier,
        maxDistance: 1280.0 * 0.5, // 640px
        damagePerSecond: 50.0,
        sprites: sprites,
        targetsGetter: () => monsters,
        onExpired: (_) {},
      );
      // Advance spirit 1.0s at runSpeed (300 px/s) -> reaches x=700 (60px from farMonster at x=760)
      for (var i = 0; i < 20; i++) {
        spirit.update(0.05);
      }
      expect(spirit.position.x, closeTo(400.0 + cfg.hero.runSpeed, 1.0));
      // Passed through nearMonster at x=490 -> dealt fire spirit damage!
      expect(nearMonster.hp, lessThan(nearMonster.maxHp));

      // Verify EnemyMonster Fire Chain behavior directly (root + 50% slower attack + 100 DPS for 2s)
      final posBeforeRoot = farMonster.position.clone();
      final hpBeforeChain = farMonster.hp;
      farMonster.applyFireChain(
        durationSeconds: 2.0,
        damagePerSecond: 100.0,
        attackSpeedMultiplier: 0.5,
        anchorPos: spirit.position,
      );
      expect(farMonster.isFireChained, isTrue);
      expect(farMonster.effectiveAttackSpeedMultiplier, closeTo(0.5, 1e-6));

      // Update 1.0s: farMonster cannot move toward hero and loses 100 HP
      for (var i = 0; i < 20; i++) {
        farMonster.update(0.05);
      }
      expect(farMonster.position.distanceTo(posBeforeRoot), closeTo(0.0, 1e-6));
      expect(hpBeforeChain - farMonster.hp, closeTo(100.0, 0.5));

      // Verify 50% slower attack speed on nearMonster within melee range:
      nearMonster.position.setValues(440, 400); // within melee attackRange (58)
      nearMonster.applyFireChain(
        durationSeconds: 2.0,
        damagePerSecond: 100.0,
        attackSpeedMultiplier: 0.5,
        anchorPos: game.hero.position,
      );
      // Normal windup is 0.42s; at 50% speed it takes 0.84s!
      // After 0.50s (past normal windup, before slowed windup), it must NOT have struck yet!
      for (var i = 0; i < 10; i++) {
        nearMonster.update(0.05);
      }
      expect(heroHits, 0);
      // After another 0.45s (total 0.95s > 0.84s), the slowed strike lands!
      for (var i = 0; i < 9; i++) {
        nearMonster.update(0.05);
      }
      expect(heroHits, 1);

      // Verify I press launches spirit (15 energy), O casts around both, 2nd I press teleports free (0 energy)
      final pTarget = _MockCombatTarget(position: Vector2(450, 400));
      final spiritTarget = _MockCombatTarget(position: Vector2(730, 400));
      final game2 = buildAbilityTestGame(targets: [pTarget, spiritTarget]);
      game2.movement.facing = Direction8.east;
      game2.combat.facing = Direction8.east;

      const iDown = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyI,
        logicalKey: LogicalKeyboardKey.keyI,
        timeStamp: Duration(milliseconds: 100),
      );
      const oDown = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyO,
        logicalKey: LogicalKeyboardKey.keyO,
        timeStamp: Duration(milliseconds: 200),
      );

      // 1st I: spawns Fire Spirit (5 energy)
      game2.onKeyEvent(iDown, {LogicalKeyboardKey.keyI});
      expect(game2.hero.energy, closeTo(95.0, 1e-6));
      expect(game2.activeFireSpirit, isNotNull);

      // Move spirit 1.0s to x = 400 + runSpeed (700, near spiritTarget at 730)
      for (var i = 0; i < 20; i++) {
        game2.activeFireSpirit!.update(0.05);
      }
      expect(game2.activeFireSpirit!.position.x, closeTo(400.0 + cfg.hero.runSpeed, 1.0));

      // Press O while spirit is active: costs 10 energy, chains BOTH player's target and spirit's target!
      game2.onKeyEvent(oDown, {LogicalKeyboardKey.keyO});
      expect(game2.hero.energy, closeTo(85.0, 1e-6));
      expect(pTarget.chainCount, 1);
      expect(pTarget.lastChainDuration, closeTo(2.0, 1e-6));
      expect(pTarget.lastChainDps, closeTo(10.0, 1e-6));
      expect(pTarget.lastChainAttackSpeedMult, closeTo(0.5, 1e-6));
      expect(spiritTarget.chainCount, 1);
      expect(spiritTarget.lastChainDuration, closeTo(2.0, 1e-6));
      expect(spiritTarget.lastChainDps, closeTo(10.0, 1e-6));
      expect(spiritTarget.lastChainAttackSpeedMult, closeTo(0.5, 1e-6));

      // 2nd I: teleports hero to spirit position for 0 energy and consumes spirit!
      final spiritPosBeforeTeleport = game2.activeFireSpirit!.position.clone();
      game2.onKeyEvent(iDown, {LogicalKeyboardKey.keyI});
      expect(game2.hero.energy, closeTo(85.0, 1e-6));
      expect(game2.activeFireSpirit, isNull);
      expect(game2.hero.position.distanceTo(spiritPosBeforeTeleport), closeTo(0.0, 1e-3));

      // Casting an ability mid-attack does NOT interrupt weapon combo state
      game2.combat.requestAttack(AttackKind.light);
      expect(game2.combat.isAttacking, isTrue);
      expect(game2.useFireShield(), isTrue);
      expect(game2.combat.isAttacking, isTrue);
    });

    test('YAML config round-trips all abilities and energy parameters', () {
      final original = GameConfig.defaults();
      final reparsed = GameConfig.fromYamlString(original.toYamlString());

      expect(reparsed.abilities.maxEnergy, 100.0);
      expect(reparsed.abilities.energyRegenPerSecond, 1.5);
      expect(reparsed.abilities.energyOnKill, 5.0);
      expect(reparsed.abilities.fireShield.energyCost, 40.0);
      expect(reparsed.abilities.fireShield.damagePerSecond, 5.0);
      expect(reparsed.abilities.fireShield.absorbDamage, 200.0);
      expect(reparsed.abilities.fireShield.durationSeconds, 20.0);
      expect(reparsed.abilities.fireChakram.energyCost, 5.0);
      expect(reparsed.abilities.fireChakram.damageMaxHpPercentPerSecond, 5.0);
      expect(
        reparsed.abilities.fireChakram.ensnaredDamageMaxHpPercentPerSecond,
        10.0,
      );
      expect(reparsed.abilities.fireChakram.speedRunMultiplier, 2.0);
      expect(reparsed.abilities.fireChakram.maxDistanceScreenFraction, 1.0);
      expect(reparsed.abilities.fireChakram.hoverDurationSeconds, 5.0);
      expect(reparsed.abilities.fireChakram.radiusHeroMultiplier, 2.0);
      expect(reparsed.abilities.fireChain.energyCost, 10.0);
      expect(reparsed.abilities.fireChain.damagePerSecond, 10.0);
      expect(reparsed.abilities.fireChain.durationSeconds, 2.0);
      expect(reparsed.abilities.fireChain.attackSpeedSlowPercent, 50.0);
      expect(reparsed.abilities.fireSpirit.energyCost, 5.0);
      expect(reparsed.abilities.fireSpirit.damagePerSecond, 10.0);
      expect(reparsed.abilities.fireSpirit.speedRunMultiplier, 1.0);
      expect(reparsed.abilities.fireSpirit.maxDistanceScreenFraction, 0.5);
    });

    testWidgets('HUD renders Energy bar and UIOP ability buttons cleanly without overflow', (
      tester,
    ) async {
      final cfg = GameConfig.defaults();
      final game = CombatPrototypeGame(
        initialConfig: cfg,
        initialYamlSource: cfg.toYamlString(),
      );
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GameHudOverlay(
              game: game,
              isConfigOpen: false,
              onToggleConfig: () {},
              onRestoreGameFocus: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ENERGY 100 / 100'), findsOneWidget);
      expect(find.text('[U] Fire Chakram'), findsOneWidget);
      expect(find.text('[I] Fire Spirit'), findsOneWidget);
      expect(find.text('[O] Fire Ensnare'), findsOneWidget);
      expect(find.text('[P] Fire Shield'), findsOneWidget);

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    });

    test('Training Room Energy Circle regenerates 50 energy/s when hero stands inside and 1/s outside', () {
      final cfg = GameConfig.defaults();
      expect(cfg.trainingRoom.energyCircleRegenPerSecond, 50.0);
      final reparsed = GameConfig.fromYamlString(cfg.toYamlString());
      expect(reparsed.trainingRoom.energyCircleRegenPerSecond, 50.0);
      expect(reparsed.trainingRoom.energyCircleRadius, cfg.trainingRoom.energyCircleRadius);

      final circle = EnergyCircleComponent(
        worldPos: Vector2(560, 560),
        radius: cfg.trainingRoom.energyCircleRadius,
        regenPerSecond: cfg.trainingRoom.energyCircleRegenPerSecond,
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      final game = buildAbilityTestGame(config: cfg);

      // Outside circle: hero regenerates 1.5 energy/sec (10.0 -> 11.5)
      game.hero.position.setValues(200, 200);
      game.hero.energy = 10.0;
      expect(circle.containsPosition(game.hero.position), isFalse);
      for (var i = 0; i < 20; i++) {
        game.hero.stepHero(
          0.05,
          heldWasd: null,
          energyRegenOverridePerSecond:
              circle.containsPosition(game.hero.position)
                  ? circle.regenPerSecond
                  : null,
        );
      }
      expect(game.hero.energy, closeTo(11.5, 1e-3));

      // Inside circle: hero regenerates 50 energy/sec (1.0s -> +50 energy -> 61.5)
      game.hero.position.setValues(560, 560);
      expect(circle.containsPosition(game.hero.position), isTrue);
      circle.isHeroInside = true;
      for (var i = 0; i < 20; i++) {
        circle.update(0.05);
        game.hero.stepHero(
          0.05,
          heldWasd: null,
          energyRegenOverridePerSecond:
              circle.containsPosition(game.hero.position)
                  ? circle.regenPerSecond
                  : null,
        );
      }
      expect(game.hero.energy, closeTo(61.5, 1e-3));

      // Verify clean canvas rendering both active & idle
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(-200, -200, 400, 400));
      circle.render(canvas);
      circle.isHeroInside = false;
      circle.update(0.05);
      circle.render(canvas);
      recorder.endRecording().dispose();
    });
  });

  group('F1/F2 Ability Sets & Sonic Redline Abilities', () {
    CombatPrototypeGame buildSonicTestGame({
      GameConfig? config,
      List<CombatTarget> targets = const [],
      RoomType room = RoomType.training,
    }) {
      final cfg = config ?? GameConfig.defaults();
      final game = CombatPrototypeGame(
        initialConfig: cfg,
        initialYamlSource: cfg.toYamlString(),
      );
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: room,
        arenaWidth: 3200,
        arenaHeight: 2000,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      game.sprites = sprites;
      game.combat = HeroCombatController(config: cfg);
      game.movement = HeroMovementController(config: cfg);
      game.hero = HeroComponent(
        startPos: Vector2(400, 400),
        sprites: sprites,
        combat: game.combat,
        movement: game.movement,
        configGetter: () => game.config,
        arenaGetter: () => arena,
        targetsGetter: () => targets,
        onHeroDied: () {},
      );
      game.currentRoom = room;
      game.isReady = true;
      return game;
    }

    test('F1/F2 switches sets in Training Room, is locked in Battle Pit, and F1 has no red energy', () {
      final game = buildSonicTestGame(room: RoomType.training);
      expect(game.hero.activeAbilitySet, AbilitySetType.fire);
      expect(game.hero.hasRedEnergy, isFalse);

      const f2Down = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.f2,
        logicalKey: LogicalKeyboardKey.f2,
        timeStamp: Duration(milliseconds: 100),
      );
      const f1Down = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.f1,
        logicalKey: LogicalKeyboardKey.f1,
        timeStamp: Duration(milliseconds: 200),
      );

      // Switch to F2 in Training Room
      game.onKeyEvent(f2Down, {LogicalKeyboardKey.f2});
      expect(game.hero.activeAbilitySet, AbilitySetType.sonic);
      expect(game.hero.hasRedEnergy, isTrue);
      expect(game.hero.redEnergy, 0.0);

      // Build some red energy, then enter Battle Pit -> F1 switch must be blocked!
      game.hero.addRedEnergy(40.0);
      game.currentRoom = RoomType.battle;
      expect(game.switchAbilitySet(AbilitySetType.fire), isFalse);
      expect(game.hero.activeAbilitySet, AbilitySetType.sonic);

      // Return to Training Room -> F1 switch succeeds and clears red energy
      game.currentRoom = RoomType.training;
      game.onKeyEvent(f1Down, {LogicalKeyboardKey.f1});
      expect(game.hero.activeAbilitySet, AbilitySetType.fire);
      expect(game.hero.hasRedEnergy, isFalse);
      expect(game.hero.redEnergy, 0.0);
    });

    test('Red energy decays at 0.1/s and overflows into normal energy when full', () {
      final game = buildSonicTestGame();
      game.switchAbilitySet(AbilitySetType.sonic);

      game.hero.addRedEnergy(10.0);
      expect(game.hero.redEnergy, closeTo(10.0, 1e-6));

      // Decay 10 seconds -> -0.48 red energy (0.048/s)
      for (var i = 0; i < 200; i++) {
        game.hero.stepHero(0.05, heldWasd: null);
      }
      expect(game.hero.redEnergy, closeTo(9.52, 1e-3));

      // Overflow conversion: at 98 red and 50 normal energy, adding +6 red -> 100 red and 54 normal!
      game.hero.redEnergy = 98.0;
      game.hero.energy = 50.0;
      game.hero.addRedEnergy(6.0);
      expect(game.hero.redEnergy, closeTo(100.0, 1e-6));
      expect(game.hero.energy, closeTo(54.0, 1e-6));
    });

    test('F2 U (Ultra Sonic Dash): 1.5x distance at 5x speed, +2 red, bump pushback, slow-turn hold run (2.5x run, 1 EN/s), and Kinetic Armor bump synergy', () {
      final cfg = GameConfig.defaults();
      final enemy1 = _MockCombatTarget(position: Vector2(510, 400), bodyRadius: 24.0);
      final enemy2 = _MockCombatTarget(position: Vector2(610, 400), bodyRadius: 24.0);
      final game = buildSonicTestGame(config: cfg, targets: [enemy1, enemy2]);
      game.switchAbilitySet(AbilitySetType.sonic);
      game.movement.facing = Direction8.east;
      game.combat.facing = Direction8.east;

      // Activate Kinetic Armor (O: 20 energy) so bumping enemies gives +1.5 extra red each!
      expect(game.useKineticArmor(), isTrue);
      expect(game.hero.energy, closeTo(80.0, 1e-6));

      // Cast U (5 energy, +3 red) and hold U
      final startX = game.hero.position.x;
      expect(game.useUltraSonicDash(holdU: true), isTrue);
      expect(game.hero.energy, closeTo(75.0, 1e-6));
      expect(game.hero.redEnergy, closeTo(3.0, 1e-6));
      expect(game.hero.isSonicDashing, isTrue);

      // Ultra sonic dash covers 1.5 * 165 = 247.5px at dashSpeedMultiplier * baseDashSpeed
      final dashTime =
          (cfg.hero.dashDistance *
              cfg.abilities.sonicSet.ultraSonicDash.dashDistanceMultiplier) /
          ((cfg.hero.dashDistance / cfg.hero.dashDuration) *
              cfg.abilities.sonicSet.ultraSonicDash.dashSpeedMultiplier);
      final dashSteps = (dashTime / 0.01).ceil() + 1;
      for (var i = 0; i < dashSteps; i++) {
        game.hero.stepHero(0.01, heldWasd: null, holdSonicU: true);
      }
      expect(game.hero.position.x - startX, greaterThanOrEqualTo(246.0));
      expect(game.hero.isSonicDashing, isFalse);
      expect(game.hero.isSonicRunning, isTrue);

      // Both enemies along the path were pushed back, and Kinetic Armor gave +1.5 red for EACH (+3 extra -> 6.0)!
      expect(enemy1.pushbackCount, 1);
      expect(enemy2.pushbackCount, 1);
      expect(game.hero.redEnergy, closeTo(6.0, 0.05));

      // Hold U for 1.0s while steering South -> configured rotation (270 deg/s),
      // moving at 3.33x runSpeed and consuming ~1.001 energy/s!
      final energyBeforeHold = game.hero.energy;
      final angleBeforeTurn = game.hero.sonicAngleRadians;
      double totalHoldDist = 0.0;
      for (var i = 0; i < 20; i++) {
        final prev = game.hero.position.clone();
        game.hero.stepHero(0.05, heldWasd: Direction8.south, holdSonicU: true);
        totalHoldDist += game.hero.position.distanceTo(prev);
      }
      expect(
        totalHoldDist,
        closeTo(
          cfg.hero.runSpeed *
              cfg.abilities.sonicSet.ultraSonicDash.holdRunSpeedMultiplier *
              1.0,
          4.0,
        ),
      );
      expect(
        energyBeforeHold - game.hero.energy,
        closeTo(cfg.abilities.sonicSet.ultraSonicDash.holdEnergyCostPerSecond, 0.05),
      );
      expect(angleBeforeTurn, closeTo(0.0, 1e-5));
      expect(game.hero.sonicAngleRadians, closeTo(math.pi * 0.5, 0.05));

      // Verify configured turn rate (0.2s at 270 deg/s turns ~54 deg, NOT instant 90 deg!)
      game.hero.stepHero(0.20, heldWasd: Direction8.east, holdSonicU: true);
      final turnedDeg =
          ((math.pi * 0.5) - game.hero.sonicAngleRadians) * (180.0 / math.pi);
      expect(turnedDeg, closeTo(54.0, 2.0));

      // Releasing U stops sonic run immediately
      game.hero.stepHero(0.05, heldWasd: null, holdSonicU: false);
      expect(game.hero.isSonicRunning, isFalse);
    });

    test('F2 I (Ultra Sonic Clap): 20 energy, +4 red, spear radius disorient (4s root, can still attack, +50% damage taken)', () {
      final cfg = GameConfig.defaults();
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.battle,
        arenaWidth: 2400,
        arenaHeight: 1600,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      var heroHits = 0;
      final monsters = <EnemyMonster>[];
      final game = CombatPrototypeGame(
        initialConfig: cfg,
        initialYamlSource: cfg.toYamlString(),
      );
      game.sprites = sprites;
      game.combat = HeroCombatController(config: cfg);
      game.movement = HeroMovementController(config: cfg);
      game.hero = HeroComponent(
        startPos: Vector2(400, 400),
        sprites: sprites,
        combat: game.combat,
        movement: game.movement,
        configGetter: () => game.config,
        arenaGetter: () => arena,
        targetsGetter: () => monsters,
        onHeroDied: () {},
      );
      game.currentRoom = RoomType.training;
      game.isReady = true;
      game.switchAbilitySet(AbilitySetType.sonic);

      // Monster in spear range (165) but outside melee attack range (58)
      final rootedMonster = EnemyMonster(
        archetype: MonsterArchetype.melee,
        spawnPos: Vector2(540, 400), // dist 140 <= spear.range 165
        sprites: sprites,
        arena: arena,
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
        configGetter: () => cfg,
        cameraWidthGetter: () => 1280.0,
        heroPosGetter: () => game.hero.position,
        heroRadiusGetter: () => game.hero.hitboxRadius,
        siblingsGetter: () => monsters,
        onDamageHero: (_) => heroHits += 1,
        onKilled: (_) {},
        hpMultiplier: 5.0,
        damageMultiplier: 1.0,
        speedMultiplier: 1.0,
        tierNumber: 1,
      );
      // Monster right next to hero (can attack while disoriented!)
      final closeMonster = EnemyMonster(
        archetype: MonsterArchetype.melee,
        spawnPos: Vector2(440, 400),
        sprites: sprites,
        arena: arena,
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
        configGetter: () => cfg,
        cameraWidthGetter: () => 1280.0,
        heroPosGetter: () => game.hero.position,
        heroRadiusGetter: () => game.hero.hitboxRadius,
        siblingsGetter: () => monsters,
        onDamageHero: (_) => heroHits += 1,
        onKilled: (_) {},
        hpMultiplier: 5.0,
        damageMultiplier: 1.0,
        speedMultiplier: 1.0,
        tierNumber: 1,
      );
      monsters.addAll([rootedMonster, closeMonster]);

      // Cast I (Ultra Sonic Clap: 10 energy, +4 red, +31% damage taken)
      expect(game.useUltraSonicClap(), isTrue);
      expect(game.hero.energy, closeTo(90.0, 1e-6));
      expect(game.hero.redEnergy, closeTo(4.0, 1e-6));
      expect(rootedMonster.isDisoriented, isTrue);
      expect(rootedMonster.disorientRemaining, closeTo(4.0, 1e-5));
      expect(rootedMonster.effectiveDamageTakenMultiplier, closeTo(1.31, 1e-6));

      // Hit disoriented monster for 40 base damage -> receives 52.4 (+31%)!
      final hpBefore = rootedMonster.hp;
      rootedMonster.receiveAttackHit(
        swingId: 1,
        damage: 40.0,
        stunSeconds: 0.0,
        knockbackVector: Vector2.zero(),
        isSpecial: false,
      );
      expect(hpBefore - rootedMonster.hp, closeTo(52.4, 1e-5));

      // Update 0.6s: rootedMonster cannot move, while closeMonster CAN still attack in range!
      final rootedPosBefore = rootedMonster.position.clone();
      for (var i = 0; i < 12; i++) {
        rootedMonster.update(0.05);
        closeMonster.update(0.05);
      }
      expect(rootedMonster.position.distanceTo(rootedPosBefore), closeTo(0.0, 1e-6));
      expect(heroHits, 1);
    });

    test('F2 O (Kinetic Armor) & P (Overcharge): DR = red*80%, +1 red on hit, P requires >=95 red, 2x move/attack speed for 30s, locks red at 100, overflow to energy, resets red to 0 on expiry', () {
      final cfg = GameConfig.defaults();
      final game = buildSonicTestGame(config: cfg);
      game.switchAbilitySet(AbilitySetType.sonic);

      // Kinetic Armor at 50 redline -> 47.5% damage reduction (50% * 95%)!
      game.hero.redEnergy = 50.0;
      expect(game.useKineticArmor(), isTrue);
      expect(game.hero.isKineticArmorActive, isTrue);
      expect(game.hero.kineticArmorDamageReductionFraction, closeTo(0.475, 1e-6));

      // Take 100 incoming damage -> reduced by 47.5% -> takes 52.5 HP, gains +1 red (51)
      game.hero.takeDamage(100.0);
      expect(game.hero.hp, closeTo(197.5, 1e-6));
      expect(game.hero.redEnergy, closeTo(51.0, 1e-6));

      // Overcharge blocked below 95 red energy
      game.hero.redEnergy = 94.0;
      game.hero.energy = 100.0;
      expect(game.useOvercharge(), isFalse);
      expect(game.hero.isOverchargeActive, isFalse);

      // At 95 red energy -> Overcharge succeeds (costs 30 energy -> 70), locks red at 100 for 30s!
      game.hero.redEnergy = 95.0;
      expect(game.useOvercharge(), isTrue);
      expect(game.hero.energy, closeTo(70.0, 1e-6));
      expect(game.hero.isOverchargeActive, isTrue);
      expect(game.hero.redEnergy, closeTo(100.0, 1e-6));
      expect(game.hero.overchargeDurationRemaining, closeTo(30.0, 1e-6));

      // Cannot re-cast Overcharge while active
      expect(game.useOvercharge(), isFalse);

      // Attack speed is +50% (1.5x) and move speed is +50% (1.5x)
      expect(game.combat.speedMultiplier, closeTo(1.5, 1e-6));
      expect(game.movement.externalMoveSpeedMultiplier, closeTo(1.5, 1e-6));
      game.combat.requestAttack(AttackKind.light);
      expect(
        game.combat.currentBackDuration,
        closeTo(cfg.sword.lightAttack.backSwing / 1.5, 1e-5),
      );

      // Kinetic Armor works at maximum 95% DR during Overcharge, and extra red converts to normal energy!
      game.hero.stepHero(0.5, heldWasd: null); // clear invuln
      expect(game.hero.kineticArmorDamageReductionFraction, closeTo(0.95, 1e-6));
      final hpBeforeHit = game.hero.hp;
      final enBeforeHit = game.hero.energy;
      game.hero.takeDamage(100.0); // 95% DR -> takes 5 HP, +1 red converts to +1 normal energy!
      expect(hpBeforeHit - game.hero.hp, closeTo(5.0, 1e-5));
      expect(game.hero.redEnergy, closeTo(100.0, 1e-6));
      expect(game.hero.energy, closeTo(enBeforeHit + 1.0, 1e-5));

      // Casting Clap (+4 red) during Overcharge converts all 4 red directly to normal energy!
      final enBeforeClap = game.hero.energy;
      expect(game.useUltraSonicClap(), isTrue); // -10 energy, +4 red -> +4 energy => net -6 energy
      expect(game.hero.energy, closeTo(enBeforeClap - 6.0, 1e-5));
      expect(game.hero.redEnergy, closeTo(100.0, 1e-6));

      // Expire remaining ~29.5s of Overcharge -> red energy drops to 0, speeds return to 1.0x!
      for (var i = 0; i < 600; i++) {
        game.hero.stepHero(0.05, heldWasd: null);
      }
      expect(game.hero.isOverchargeActive, isFalse);
      expect(game.hero.redEnergy, 0.0);
      expect(game.combat.speedMultiplier, closeTo(1.0, 1e-6));
      expect(game.movement.externalMoveSpeedMultiplier, closeTo(1.0, 1e-6));
    });

    test('YAML config round-trips all F2 Sonic Redline parameters', () {
      final original = GameConfig.defaults();
      final reparsed = GameConfig.fromYamlString(original.toYamlString());
      final s = reparsed.abilities.sonicSet;

      expect(s.maxRedEnergy, 100.0);
      expect(s.redEnergyDecayPerSecond, closeTo(0.048, 1e-6));
      expect(s.ultraSonicDash.energyCost, 5.0);
      expect(s.ultraSonicDash.redEnergyGain, 3.0);
      expect(s.ultraSonicDash.dashDistanceMultiplier, 1.5);
      expect(s.ultraSonicDash.dashSpeedMultiplier, closeTo(1.497, 1e-6));
      expect(s.ultraSonicDash.holdRunSpeedMultiplier, closeTo(3.33, 1e-6));
      expect(s.ultraSonicDash.holdEnergyCostPerSecond, closeTo(1.001, 1e-6));
      expect(s.ultraSonicDash.holdTurnRateDegreesPerSecond, 270.0);
      expect(s.ultraSonicClap.energyCost, 10.0);
      expect(s.ultraSonicClap.redEnergyGain, 4.0);
      expect(s.ultraSonicClap.durationSeconds, 4.0);
      expect(s.ultraSonicClap.damageTakenBonusPercent, 31.0);
      expect(s.kineticArmor.energyCost, 20.0);
      expect(s.kineticArmor.durationSeconds, 20.0);
      expect(s.kineticArmor.redEnergyOnHit, 1.0);
      expect(s.kineticArmor.redEnergyOnDashBump, 1.5);
      expect(s.kineticArmor.maxDamageReductionPercent, 95.0);
      expect(s.overcharge.energyCost, 30.0);
      expect(s.overcharge.minRedEnergyRequired, 95.0);
      expect(s.overcharge.durationSeconds, 30.0);
      expect(s.overcharge.moveSpeedBonusPercent, 50.0);
      expect(s.overcharge.attackSpeedBonusPercent, 50.0);
    });

    testWidgets('HUD hides Redline bar in F1 and displays Redline bar + Sonic UIOP bar in F2 without overflow', (
      tester,
    ) async {
      final game = buildSonicTestGame(room: RoomType.training);

      for (final viewSize in [const Size(1280, 720), const Size(820, 560)]) {
        tester.view.physicalSize = viewSize;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GameHudOverlay(
                game: game,
                isConfigOpen: false,
                onToggleConfig: () {},
                onRestoreGameFocus: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // F1 active initially: NO redline bar!
        expect(find.textContaining('REDLINE'), findsNothing);
        expect(find.text('[U] Fire Chakram'), findsOneWidget);
        expect(find.text('[I] Fire Spirit'), findsOneWidget);
        expect(find.text('[O] Fire Ensnare'), findsOneWidget);
        expect(find.text('[P] Fire Shield'), findsOneWidget);

        // Switch to F2 via HUD pill
        await tester.tap(find.text('F2'));
        await tester.pumpAndSettle();
        expect(game.hero.activeAbilitySet, AbilitySetType.sonic);
        expect(find.text('REDLINE 0 / 100'), findsOneWidget);
        expect(find.text('FILL RED'), findsOneWidget);
        expect(find.text('[U] Sonic Dash'), findsOneWidget);
        expect(find.text('[I] Sonic Clap'), findsOneWidget);
        expect(find.text('[O] Kinetic Armor'), findsOneWidget);
        expect(find.text('[P] Overcharge'), findsOneWidget);

        // Tap FILL RED helper -> fills redline to 100
        await tester.tap(find.text('FILL RED'));
        await tester.pumpAndSettle();
        expect(game.hero.redEnergy, closeTo(100.0, 1e-6));
        expect(find.text('REDLINE 100 / 100'), findsOneWidget);

        // Switch back to F1 for next viewport iteration
        await tester.tap(find.text('F1'));
        await tester.pumpAndSettle();
        expect(find.textContaining('REDLINE'), findsNothing);
      }

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    });
  });

  group('Race Track Room & Off-Track Green Grass Friction', () {
    test('Off-track green grass friction slows excess speed when enabled and has zero drag when disabled', () {
      final cfg = GameConfig.defaults().copyWith(
        movement: GameConfig.defaults().movement.copyWith(
          frictionCoefficient: 2.2,
          cheatAccelerationCoefficient: 0.45,
          offTrackFrictionEnabled: true,
        ),
      );
      final move = HeroMovementController(config: cfg);

      // Ramp into Momentum mode and build speed > 550 px/s on asphalt
      move.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 80; i++) {
        move.update(0.02, movementLocked: false);
      }
      for (var cycle = 0; cycle < 4; cycle++) {
        move.syncHeldMask(WasdBits.w | WasdBits.d, movementLocked: false);
        for (var i = 0; i < 12; i++) {
          move.update(0.02, movementLocked: false);
        }
        move.syncHeldMask(WasdBits.w | WasdBits.a, movementLocked: false);
        for (var i = 0; i < 12; i++) {
          move.update(0.02, movementLocked: false);
        }
      }
      expect(move.currentSpeed, greaterThan(550.0));

      // Moving off-track onto green grass with friction enabled bleeds speed below runSpeed!
      move.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 35; i++) {
        move.update(0.02, movementLocked: false, isOffTrack: true);
      }
      expect(move.currentSpeed, lessThan(cfg.hero.runSpeed * 0.85));

      // Disabling green grass friction allows ramping & weaving to full speed off-track!
      final noGrassCfg = cfg.copyWith(
        movement: cfg.movement.copyWith(offTrackFrictionEnabled: false),
      );
      final reparsedNoGrass = GameConfig.fromYamlString(noGrassCfg.toYamlString());
      expect(reparsedNoGrass.movement.offTrackFrictionEnabled, isFalse);

      move.updateConfig(noGrassCfg);
      move.syncHeldMask(WasdBits.w, movementLocked: false);
      for (var i = 0; i < 80; i++) {
        move.update(0.02, movementLocked: false, isOffTrack: true);
      }
      for (var cycle = 0; cycle < 3; cycle++) {
        move.syncHeldMask(WasdBits.w | WasdBits.d, movementLocked: false);
        for (var i = 0; i < 12; i++) {
          move.update(0.02, movementLocked: false, isOffTrack: true);
        }
        move.syncHeldMask(WasdBits.w | WasdBits.a, movementLocked: false);
        for (var i = 0; i < 12; i++) {
          move.update(0.02, movementLocked: false, isOffTrack: true);
        }
      }
      expect(move.currentSpeed, greaterThan(cfg.hero.runSpeed * 1.4));
    });

    test('RaceTrackComponent builds a non-circular closed circuit, detects on/off-track accurately, and renders cleanly', () {
      final cfg = GameConfig.defaults();
      final track = RaceTrackComponent(
        arenaWidth: cfg.raceTrack.width,
        arenaHeight: cfg.raceTrack.height,
        trackHalfWidth: cfg.raceTrack.trackHalfWidth,
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 4200, 2800),
      );

      // Start line is on the paved asphalt track; far arena center is off-track gravel
      expect(track.isOnTrack(track.startLinePosition), isTrue);
      expect(
        track.isOnTrack(Vector2(cfg.raceTrack.width * 0.5, cfg.raceTrack.height * 0.56)),
        isFalse,
      );

      // Verify circuit is NOT a perfect circle (significant radial variance from centroid)
      final pts = track.centerline;
      var cx = 0.0;
      var cy = 0.0;
      for (final p in pts) {
        cx += p.x;
        cy += p.y;
      }
      cx /= pts.length;
      cy /= pts.length;
      final centroid = Vector2(cx, cy);
      var minR = double.infinity;
      var maxR = 0.0;
      for (final p in pts) {
        final r = p.distanceTo(centroid);
        if (r < minR) minR = r;
        if (r > maxR) maxR = r;
      }
      expect(maxR / minR, greaterThan(1.45));

      // Render cleanly onto a PictureRecorder canvas
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, 4200, 2800));
      track.render(canvas);
      recorder.endRecording().dispose();

      // 20k Vertical track: 20,000 px long vertical straight facing North (-pi/2)
      final vTrack = RaceTrackComponent(
        arenaWidth: 2200.0,
        arenaHeight: cfg.raceTrack.verticalTrackLength + 800.0,
        trackHalfWidth: cfg.raceTrack.trackHalfWidth,
        visibleRectGetter: () => const ui.Rect.fromLTWH(500, 19800, 1280, 720),
        layout: RaceTrackLayout.vertical20k,
      );
      expect(vTrack.verticalTrackLength, closeTo(20000.0, 1e-3));
      expect(vTrack.startHeadingRadians, closeTo(-math.pi * 0.5, 1e-6));
      expect(vTrack.isOnTrack(vTrack.startLinePosition), isTrue);
      expect(vTrack.isOnTrack(Vector2(1100.0, 10000.0)), isTrue);
      expect(vTrack.isOnTrack(Vector2(1100.0 + 300.0, 10000.0)), isFalse);
      final vRec = ui.PictureRecorder();
      final vCanvas = ui.Canvas(vRec, const ui.Rect.fromLTWH(0, 0, 2200, 21000));
      vTrack.render(vCanvas);
      vRec.endRecording().dispose();

      // YAML round-trip preserves movement and raceTrack values
      final reparsed = GameConfig.fromYamlString(cfg.toYamlString());
      expect(reparsed.hero.runSpeed, closeTo(300.0, 1e-6));
      expect(reparsed.hero.hitboxRadius, closeTo(50.0, 1e-6));
      expect(reparsed.movement.heroMass, closeTo(100.0, 1e-6));
      expect(reparsed.movement.heroForce, closeTo(2000.0, 1e-6));
      expect(reparsed.movement.frictionCoefficient, closeTo(0.901, 1e-6));
      expect(reparsed.movement.cheatAccelerationCoefficient, closeTo(0.049, 1e-6));
      expect(reparsed.movement.linearExcessDragPerSecond, closeTo(0.053, 1e-6));
      expect(reparsed.movement.turnCommitFullDegrees, closeTo(45.0, 1e-6));
      expect(reparsed.movement.turnCommitRampExponent, closeTo(2.0, 1e-6));
      expect(reparsed.movement.oppositeBrakeMultiplier, closeTo(1.2, 1e-6));
      expect(reparsed.movement.noInputBrakeMultiplier, closeTo(1.0, 1e-6));
      expect(reparsed.movement.maxSpeedRunMultiplier, closeTo(20.0, 1e-6));
      expect(reparsed.movement.offTrackFrictionEnabled, isFalse);
      expect(reparsed.raceTrack.layout, RaceTrackLayout.circuit);
      expect(reparsed.raceTrack.verticalTrackLength, 20000.0);
      expect(reparsed.raceTrack.width, 4200.0);
      expect(reparsed.raceTrack.height, 2800.0);
      expect(reparsed.raceTrack.trackHalfWidth, 140.0);
    });

    testWidgets('Race Track HUD shows speedometer, turn rate, state, and Configure Mechanics button cleanly without overflow', (
      tester,
    ) async {
      final cfg = GameConfig.defaults();
      final game = CombatPrototypeGame(
        initialConfig: cfg,
        initialYamlSource: cfg.toYamlString(),
      );
      final sprites = SpriteBank(Images());
      final arena = RoomArena(
        roomType: RoomType.raceTrack,
        arenaWidth: cfg.raceTrack.width,
        arenaHeight: cfg.raceTrack.height,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
      );
      game.sprites = sprites;
      game.combat = HeroCombatController(config: cfg);
      game.movement = HeroMovementController(config: cfg);
      game.hero = HeroComponent(
        startPos: Vector2(1200, 2200),
        sprites: sprites,
        combat: game.combat,
        movement: game.movement,
        configGetter: () => game.config,
        arenaGetter: () => arena,
        targetsGetter: () => const [],
        onHeroDied: () {},
      );
      game.currentRoom = RoomType.raceTrack;
      game.isReady = true;
      game.hudNotifier.value = HudSnapshot(
        room: RoomType.raceTrack,
        heroHp: 250,
        heroMaxHp: 250,
        heroEnergy: 100,
        heroMaxEnergy: 100,
        activeAbilitySet: AbilitySetType.fire,
        heroRedEnergy: 0,
        heroMaxRedEnergy: 100,
        fireShieldRemaining: 0,
        fireShieldMax: 0,
        fireShieldDurationRemaining: 0,
        controllableChakramPhase: null,
        chakramHoverRemaining: 0,
        activeChakramCount: 0,
        fireSpiritActive: false,
        fireSpiritProgress: 0,
        isSonicMoving: false,
        kineticArmorDurationRemaining: 0,
        kineticArmorDamageReductionPercent: 0,
        overchargeDurationRemaining: 0,
        movementState: MovementState.boosting,
        currentSpeedPxPerSec: 660,
        peakSpeedPxPerSec: 990,
        speedRunMultiplier: 2.0,
        currentTurnRateDegPerSec: 187,
        currentMinTurnRadiusPx: 202,
        isOnRaceTrack: true,
        raceTrackLayout: RaceTrackLayout.vertical20k,
        cameraZoom: 1.0,
        activeWeapon: WeaponType.sword,
        pendingWeapon: null,
        phase: AttackPhase.idle,
        attackKind: AttackKind.light,
        phaseProgress: 0,
        totalSwingProgress: 0,
        backDuration: 0.12,
        forwardDuration: 0.10,
        hitDuration: 0.17,
        returnDuration: 0.14,
        comboCount: 0,
        speedMultiplier: 1.0,
        currentSwingDealtDamage: false,
        nextComboIsSpecial: false,
        comboSequence: const [],
        bufferedAttacks: const [],
        lastTriggeredComboMove: null,
        activeRepeatIndex: 1,
        activeRepeatTotal: 1,
        feedback: CombatFeedback.none,
        hitLogs: const [],
        dummyHp: 5000,
        dummyMaxHp: 5000,
        dummyDps: 0,
        dummyRegenProgress: 1.0,
        battleElapsedSeconds: 0,
        battleKills: 0,
        battleAliveMonsters: 0,
        battleSpawnCount: 0,
        nextSpawnInSeconds: 5.0,
        bannerMessage: null,
      );

      for (final viewSize in [const Size(1280, 720), const Size(820, 560)]) {
        tester.view.physicalSize = viewSize;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GameHudOverlay(
                game: game,
                isConfigOpen: false,
                onToggleConfig: () {},
                onRestoreGameFocus: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('RACE TRACK'), findsOneWidget);
        expect(find.text('660 px/s'), findsOneWidget);
        expect(find.text('2.00x'), findsOneWidget);
        expect(find.text('202 px'), findsOneWidget);
        expect(find.text('187°/s'), findsOneWidget);
        expect(find.text('CIRCLE+'), findsWidgets);
        expect(find.text('ASPHALT'), findsOneWidget);
        expect(find.text('20k ↑'), findsOneWidget);
        expect(find.text('Circuit'), findsOneWidget);
        expect(find.text('Configure Mechanics'), findsOneWidget);
      }

      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    });

    testWidgets(
      'TrainingConfigPanel exposes F1 & F2 mana cost, damage, and F2 Sonic Dash speed sliders',
      (tester) async {
        final cfg = GameConfig.defaults();
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TrainingConfigPanel(
                config: cfg,
                defaultYamlSource: cfg.toYamlString(),
                onConfigUpdated: (_) {},
                onTextFocusChanged: (_) {},
                onClose: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final listScrollable = find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        );

        for (final label in [
          'Momentum Threshold (x Run Speed -> Physics)',
          'Sprint Ramp Time (1.0x -> Threshold)',
          '[U] Fire Chakram Mana Cost',
          '[U] Fire Chakram Damage (% Max HP/s)',
          '[U] Fire Chakram Ensnared (% Max HP/s)',
          '[I] Fire Spirit Mana Cost',
          '[I] Fire Spirit Damage (DPS)',
          '[O] Fire Ensnare Mana Cost',
          '[O] Fire Ensnare Damage (DPS)',
          '[P] Fire Shield Mana Cost',
          '[P] Fire Shield Damage (DPS)',
          '[U] Sonic Dash Mana Cost',
          '[U] Sonic Dash Speed (Press U)',
          '[U] Sonic Dash Distance (Press U)',
          '[U] Sonic Dash Redline Gain',
          '[U] Hold Sonic Run Speed (Hold U)',
          '[U] Hold Sonic Run Turn Rate (Hold U)',
          '[I] Sonic Clap Mana Cost',
          '[I] Sonic Clap Redline Gain',
          '[O] Kinetic Armor Mana Cost',
          '[O] Kinetic Armor Redline / Hit',
          '[O] Kinetic Armor Redline / Dash Bump',
          '[P] Overcharge Mana Cost',
          'Battle Room Size (x Camera)',
          'Monsters Per Spawn (Start)',
          'Add Extra Monsters Every',
          'Extra Monsters Added / Step',
          'Max Active Monsters',
          'Monster Drop Chance',
          'Drop Split (Heal / Energy)',
          'Health Drop Heal (% Max HP)',
          'Energy Drop Restore (% Max Energy)',
          'Stone Max Travel Range (Screen Fraction)',
          'Stone Projectile Speed',
          'Ranged Retreat Trigger (% of Throw Range)',
        ]) {
          await tester.scrollUntilVisible(
            find.text(label),
            240.0,
            scrollable: listScrollable,
          );
          expect(find.text(label), findsOneWidget);
        }

        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
      },
    );
  });

  group('Battle Room size & escalating multi-monster waves', () {
    test(
      'Defaults to 2.0x camera size (1.5x smaller than 3.0x), 1 monster start, +1 every 120s, and round-trips YAML',
      () {
        final cfg = GameConfig.defaults();
        expect(cfg.battleRoom.cameraSizeMultiplier, closeTo(2.0, 1e-6));
        expect(cfg.battleRoom.baseMonstersPerSpawn, 1);
        expect(cfg.battleRoom.extraMonsterIntervalSeconds, closeTo(120.0, 1e-6));
        expect(cfg.battleRoom.extraMonstersPerInterval, 1);

        // Escalation schedule: 1 (0..2m), 2 (2..4m), 3 (4..6m), 4 (6..8m)
        expect(cfg.battleRoom.monstersPerSpawnAt(0.0), 1);
        expect(cfg.battleRoom.monstersPerSpawnAt(119.9), 1);
        expect(cfg.battleRoom.monstersPerSpawnAt(120.0), 2);
        expect(cfg.battleRoom.monstersPerSpawnAt(239.9), 2);
        expect(cfg.battleRoom.monstersPerSpawnAt(240.0), 3);
        expect(cfg.battleRoom.monstersPerSpawnAt(360.0), 4);

        // Custom configurable escalation & disabled (interval = 0)
        final custom = cfg.battleRoom.copyWith(
          cameraSizeMultiplier: 1.5,
          baseMonstersPerSpawn: 2,
          extraMonsterIntervalSeconds: 60.0,
          extraMonstersPerInterval: 2,
        );
        expect(custom.monstersPerSpawnAt(0.0), 2);
        expect(custom.monstersPerSpawnAt(60.0), 4);
        expect(custom.monstersPerSpawnAt(120.0), 6);
        final noEscalation = custom.copyWith(extraMonsterIntervalSeconds: 0.0);
        expect(noEscalation.monstersPerSpawnAt(600.0), 2);

        // YAML round-trip
        final modified = cfg.copyWith(battleRoom: custom);
        final reparsed = GameConfig.fromYamlString(modified.toYamlString());
        expect(reparsed.battleRoom.cameraSizeMultiplier, closeTo(1.5, 1e-6));
        expect(reparsed.battleRoom.baseMonstersPerSpawn, 2);
        expect(
          reparsed.battleRoom.extraMonsterIntervalSeconds,
          closeTo(60.0, 1e-6),
        );
        expect(reparsed.battleRoom.extraMonstersPerInterval, 2);
      },
    );

    test(
      'Battle Pit arena builds 1.5x smaller (2.0x viewport) and spawns 1 at 0m, 2 at 2m, 3 at 4m respecting maxActiveMonsters',
      () {
        final cfg = GameConfig.defaults().copyWith(
          battleRoom: GameConfig.defaults().battleRoom.copyWith(
            maxActiveMonsters: 5,
          ),
        );
        final game = CombatPrototypeGame(
          initialConfig: cfg,
          initialYamlSource: cfg.toYamlString(),
        );
        final sprites = SpriteBank(Images());
        game.sprites = sprites;
        game.combat = HeroCombatController(config: cfg);
        game.movement = HeroMovementController(config: cfg);
        game.hero = HeroComponent(
          startPos: Vector2(400, 400),
          sprites: sprites,
          combat: game.combat,
          movement: game.movement,
          configGetter: () => game.config,
          arenaGetter: () => game.activeArena!,
          targetsGetter: () => game.activeMonsters,
          onHeroDied: () {},
        );
        final battleSize = game.computeBattleArenaSize(Vector2(1280, 720));
        // 1280 * 2.0 = 2560, 720 * 2.0 = 1440 (1.5x smaller than 3840x2160)
        expect(battleSize.x, closeTo(2560.0, 1e-6));
        expect(battleSize.y, closeTo(1440.0, 1e-6));

        final arena = RoomArena(
          roomType: RoomType.battle,
          arenaWidth: battleSize.x,
          arenaHeight: battleSize.y,
          sprites: sprites,
          obstacles: const [],
          visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
        );
        game.setBattleArenaForTest(arena);
        game.isReady = true;

        // 0:00 -> spawns 1 monster
        expect(game.spawnBattleWave(elapsedSecondsOverride: 0.0), 1);
        expect(game.activeMonsters.length, 1);

        // 2:00 (120s) -> spawns 2 monsters (total 3)
        expect(game.spawnBattleWave(elapsedSecondsOverride: 120.0), 2);
        expect(game.activeMonsters.length, 3);

        // 4:00 (240s) -> wants 3 monsters, capped at maxActiveMonsters (5) -> spawns 2
        expect(game.spawnBattleWave(elapsedSecondsOverride: 240.0), 2);
        expect(game.activeMonsters.length, 5);
      },
    );

    test(
      'Melee Yellow Goblin tracks 8-direction facing, renders walk/attack/hit/death cleanly, fires onKilled immediately, and plays death animation',
      () async {
        final rec = ui.PictureRecorder();
        final imgCanvas = ui.Canvas(rec);
        imgCanvas.drawRect(
          const ui.Rect.fromLTWH(0, 0, 1536, 1024),
          ui.Paint()..color = const ui.Color(0xFFFACC15),
        );
        final sheetImg = await rec.endRecording().toImage(1536, 1024);

        final bank = SpriteBank(Images());
        for (final sheet in GoblinSheet.values) {
          bank.setGoblinImageForTest(sheet, sheetImg);
        }
        bank.hitSparkSheet = sheetImg;
        bank.explosionSheet = sheetImg;
        expect(bank.hasGoblinSprites, isTrue);

        final cfg = GameConfig.defaults();
        final arena = RoomArena(
          roomType: RoomType.battle,
          arenaWidth: 2200,
          arenaHeight: 1500,
          sprites: bank,
          obstacles: const [],
          visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
        );

        var heroPos = Vector2(500, 300); // North of goblin -> should face North
        var killCount = 0;
        final goblin = EnemyMonster(
          archetype: MonsterArchetype.melee,
          spawnPos: Vector2(500, 480),
          sprites: bank,
          arena: arena,
          visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
          configGetter: () => cfg,
          cameraWidthGetter: () => 1280.0,
          heroPosGetter: () => heroPos,
          heroRadiusGetter: () => 20.0,
          siblingsGetter: () => const [],
          onDamageHero: (_) {},
          onKilled: (_) => killCount += 1,
          hpMultiplier: 1.0,
          damageMultiplier: 1.0,
          speedMultiplier: 1.0,
          tierNumber: 1,
        );

        final drawRec = ui.PictureRecorder();
        final drawCanvas = ui.Canvas(drawRec);

        // Chasing North -> faces North & renders cleanly
        goblin.update(0.05);
        expect(goblin.facing, Direction8.north);
        expect(() => goblin.render(drawCanvas), returnsNormally);

        // Move hero South-East -> goblin updates facing to SouthEast, takes hit -> hit-react renders cleanly
        heroPos = Vector2(530, 510);
        goblin.receiveAttackHit(
          swingId: 1,
          damage: 25.0,
          stunSeconds: 0.0,
          knockbackVector: Vector2.zero(),
          isSpecial: false,
        );
        goblin.update(0.05);
        expect(goblin.facing, Direction8.southEast);
        expect(() => goblin.render(drawCanvas), returnsNormally);

        // Step through windup + striking attack animation
        for (var i = 0; i < 16; i++) {
          goblin.update(0.05);
          expect(() => goblin.render(drawCanvas), returnsNormally);
        }

        // Lethal hit -> onKilled fires immediately, isTargetAlive becomes false, death anim plays!
        goblin.receiveAttackHit(
          swingId: 2,
          damage: 500.0,
          stunSeconds: 0.0,
          knockbackVector: Vector2.zero(),
          isSpecial: true,
        );
        expect(killCount, 1);
        expect(goblin.isTargetAlive, isFalse);
        expect(goblin.isPlayingDeathAnimation, isTrue);

        // Step through death animation + corpse fade cleanly
        for (var i = 0; i < 16; i++) {
          goblin.update(0.05);
          expect(() => goblin.render(drawCanvas), returnsNormally);
        }
        // Finish full death + corpse hold (total 1.25s) -> animation finishes cleanly
        for (var i = 0; i < 15; i++) {
          goblin.update(0.05);
        }
        expect(goblin.isPlayingDeathAnimation, isFalse);

        drawRec.endRecording().dispose();
      },
    );

    test(
      'Ranged Goblin Rock-Thrower approaches to shorter throw range, sprints away when hero gets too close, throws fast shorter-range stones, and plays 8-direction death animation',
      () async {
        final cfg = GameConfig.defaults();
        expect(cfg.battleRoom.rangedMonster.attackRangeScreenFraction, closeTo(0.32, 1e-6));
        expect(cfg.battleRoom.rangedMonster.projectileSpeed, closeTo(560.0, 1e-6));
        expect(cfg.battleRoom.rangedMonster.projectileMaxRangeScreenFraction, closeTo(0.36, 1e-6));
        expect(cfg.battleRoom.rangedMonster.retreatTriggerFraction, closeTo(0.45, 1e-6));

        // YAML round-trip for new ranged stone-thrower params
        final reparsed = GameConfig.fromYamlString(cfg.toYamlString());
        expect(reparsed.battleRoom.rangedMonster.projectileSpeed, closeTo(560.0, 1e-6));
        expect(
          reparsed.battleRoom.rangedMonster.projectileMaxRangeScreenFraction,
          closeTo(0.36, 1e-6),
        );
        expect(
          reparsed.battleRoom.rangedMonster.retreatTriggerFraction,
          closeTo(0.45, 1e-6),
        );
        expect(
          reparsed.battleRoom.rangedMonster.retreatSpeedMultiplier,
          closeTo(1.25, 1e-6),
        );
        expect(
          reparsed.battleRoom.rangedMonster.retreatMaxSeconds,
          closeTo(1.20, 1e-6),
        );

        final rec = ui.PictureRecorder();
        final imgCanvas = ui.Canvas(rec);
        imgCanvas.drawRect(
          const ui.Rect.fromLTWH(0, 0, 1536, 1024),
          ui.Paint()..color = const ui.Color(0xFFFACC15),
        );
        final sheetImg = await rec.endRecording().toImage(1536, 1024);

        final bank = SpriteBank(Images());
        for (final sheet in GoblinThrowerSheet.values) {
          bank.setGoblinThrowerImageForTest(sheet, sheetImg);
        }
        bank.hitSparkSheet = sheetImg;
        bank.explosionSheet = sheetImg;
        expect(bank.hasGoblinThrowerSprites, isTrue);

        final arena = RoomArena(
          roomType: RoomType.battle,
          arenaWidth: 2200,
          arenaHeight: 1500,
          sprites: bank,
          obstacles: const [],
          visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
        );

        // 1. Stone projectile travels fast (560 px/s), renders spinning arc cleanly, and expires at maxRange!
        final stone = EnemyProjectile(
          origin: Vector2(500, 500),
          direction: Vector2(1, 0),
          speed: cfg.battleRoom.rangedMonster.projectileSpeed,
          damage: 15.0,
          radius: 10.0,
          maxRange: 1280.0 * cfg.battleRoom.rangedMonster.projectileMaxRangeScreenFraction,
          sprites: bank,
          arena: arena,
          heroPosGetter: () => Vector2(1500, 500),
          heroRadiusGetter: () => 20.0,
          onHitHero: (_) {},
        );
        final drawRec = ui.PictureRecorder();
        final drawCanvas = ui.Canvas(drawRec);
        stone.update(0.25); // 140px traveled
        expect(stone.isExpired, isFalse);
        expect(stone.traveledDistance, closeTo(140.0, 1.0));
        expect(() => stone.render(drawCanvas), returnsNormally);
        // Travel past maxRange (~460.8 px) -> expires cleanly!
        stone.update(0.70);
        expect(stone.isExpired, isTrue);

        // 2. Rock-Thrower starts far (600 px > 410 px throw range) -> walks closer to hero!
        var heroPos = Vector2(500, 500);
        var killCount = 0;
        final thrower = EnemyMonster(
          archetype: MonsterArchetype.ranged,
          spawnPos: Vector2(1100, 500),
          sprites: bank,
          arena: arena,
          visibleRectGetter: () => const ui.Rect.fromLTWH(0, 0, 1280, 720),
          configGetter: () => cfg,
          cameraWidthGetter: () => 1280.0,
          heroPosGetter: () => heroPos,
          heroRadiusGetter: () => 20.0,
          siblingsGetter: () => const [],
          onDamageHero: (_) {},
          onKilled: (_) => killCount += 1,
          hpMultiplier: 1.0,
          damageMultiplier: 1.0,
          speedMultiplier: 1.0,
          tierNumber: 1,
        );
        thrower.update(0.20);
        expect(thrower.position.x, lessThan(1100.0)); // walked closer!
        expect(thrower.isRetreating, isFalse);
        expect(() => thrower.render(drawCanvas), returnsNormally);

        // 3. Hero rushes right up next to thrower (100 px < ~184 px retreat threshold) -> sprints away!
        heroPos = Vector2(thrower.position.x - 100.0, thrower.position.y);
        final xBeforeRetreat = thrower.position.x;
        thrower.update(0.05);
        expect(thrower.isRetreating, isTrue);
        for (var i = 0; i < 10; i++) {
          thrower.update(0.05);
          expect(() => thrower.render(drawCanvas), returnsNormally);
        }
        expect(thrower.position.x, greaterThan(xBeforeRetreat + 50.0)); // sprinted East away!

        // Keep running until retreat timeout (1.2s) -> exits retreat & turns to throw!
        for (var i = 0; i < 20 && thrower.isRetreating; i++) {
          thrower.update(0.05);
        }
        expect(thrower.isRetreating, isFalse);

        // 4. Lethal hit triggers 8-direction rock-thrower death animation cleanly!
        thrower.receiveAttackHit(
          swingId: 1,
          damage: 500.0,
          stunSeconds: 0.0,
          knockbackVector: Vector2.zero(),
          isSpecial: true,
        );
        expect(killCount, 1);
        expect(thrower.isTargetAlive, isFalse);
        expect(thrower.isPlayingDeathAnimation, isTrue);
        for (var i = 0; i < 16; i++) {
          thrower.update(0.05);
          expect(() => thrower.render(drawCanvas), returnsNormally);
        }

        drawRec.endRecording().dispose();
      },
    );
  });
}
