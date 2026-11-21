import 'package:yaml/yaml.dart';

enum WeaponType {
  sword('Sword', '1', 'Wide arc • 3rd combo: 360° Whirlwind'),
  hammer('Hammer', '2', 'Heavy smash • 3rd combo: Ground Stun'),
  spear('Spear', '3', 'Long reach • 3rd combo: Piercing Pushback');

  const WeaponType(this.label, this.keyLabel, this.summary);
  final String label;
  final String keyLabel;
  final String summary;
}

enum AttackKind {
  fast('Fast (J)'),
  strong('Strong (K)');

  const AttackKind(this.label);
  final String label;
}

enum RoomType {
  training('Training Sanctuary'),
  battle('Battle Pit');

  const RoomType(this.label);
  final String label;
}

class AttackPhaseConfig {
  const AttackPhaseConfig({
    required this.backSwing,
    required this.forwardSwing,
    required this.hit,
    required this.returnPhase,
    required this.damage,
    required this.dashDistance,
  });

  final double backSwing;
  final double forwardSwing;
  final double hit;
  final double returnPhase;
  final double damage;
  final double dashDistance;

  double get totalDuration => backSwing + forwardSwing + hit + returnPhase;

  AttackPhaseConfig copyWith({
    double? backSwing,
    double? forwardSwing,
    double? hit,
    double? returnPhase,
    double? damage,
    double? dashDistance,
  }) {
    return AttackPhaseConfig(
      backSwing: _clampMin(backSwing ?? this.backSwing, 0.01),
      forwardSwing: _clampMin(forwardSwing ?? this.forwardSwing, 0.01),
      hit: _clampMin(hit ?? this.hit, 0.01),
      returnPhase: _clampMin(returnPhase ?? this.returnPhase, 0.01),
      damage: _clampMin(damage ?? this.damage, 0.0),
      dashDistance: _clampMin(dashDistance ?? this.dashDistance, 0.0),
    );
  }

  factory AttackPhaseConfig.fromMap(
    Map<dynamic, dynamic>? map,
    AttackPhaseConfig fallback,
  ) {
    if (map == null) return fallback;
    return AttackPhaseConfig(
      backSwing: _readDouble(map, 'backSwing', fallback.backSwing, min: 0.01),
      forwardSwing: _readDouble(
        map,
        'forwardSwing',
        fallback.forwardSwing,
        min: 0.01,
      ),
      hit: _readDouble(map, 'hit', fallback.hit, min: 0.01),
      returnPhase: _readDouble(
        map,
        'returnPhase',
        fallback.returnPhase,
        min: 0.01,
      ),
      damage: _readDouble(map, 'damage', fallback.damage, min: 0.0),
      dashDistance: _readDouble(
        map,
        'dashDistance',
        fallback.dashDistance,
        min: 0.0,
      ),
    );
  }

  String toYamlBlock(String indent) {
    return [
      '${indent}backSwing: ${_fmt(backSwing)}',
      '${indent}forwardSwing: ${_fmt(forwardSwing)}',
      '${indent}hit: ${_fmt(hit)}',
      '${indent}returnPhase: ${_fmt(returnPhase)}',
      '${indent}damage: ${_fmt(damage)}',
      '${indent}dashDistance: ${_fmt(dashDistance)}',
    ].join('\n');
  }
}

class WeaponConfig {
  const WeaponConfig({
    required this.type,
    required this.range,
    required this.angleDegrees,
    required this.fastAttack,
    required this.strongAttack,
    required this.specialDamageMultiplier,
    this.specialSpinRange = 120.0,
    this.specialStunDurationSeconds = 1.8,
    this.specialStunRangeMultiplier = 1.25,
    this.specialRangeMultiplier = 1.40,
    this.specialKnockbackDistance = 95.0,
  });

  final WeaponType type;
  final double range;
  final double angleDegrees;
  final AttackPhaseConfig fastAttack;
  final AttackPhaseConfig strongAttack;
  final double specialDamageMultiplier;

  // Sword 3rd-hit special
  final double specialSpinRange;

  // Hammer 3rd-hit special
  final double specialStunDurationSeconds;
  final double specialStunRangeMultiplier;

  // Spear 3rd-hit special
  final double specialRangeMultiplier;
  final double specialKnockbackDistance;

  AttackPhaseConfig attackFor(AttackKind kind) =>
      kind == AttackKind.fast ? fastAttack : strongAttack;

  WeaponConfig copyWith({
    double? range,
    double? angleDegrees,
    AttackPhaseConfig? fastAttack,
    AttackPhaseConfig? strongAttack,
    double? specialDamageMultiplier,
    double? specialSpinRange,
    double? specialStunDurationSeconds,
    double? specialStunRangeMultiplier,
    double? specialRangeMultiplier,
    double? specialKnockbackDistance,
  }) {
    return WeaponConfig(
      type: type,
      range: _clampMin(range ?? this.range, 15.0),
      angleDegrees: (angleDegrees ?? this.angleDegrees).clamp(5.0, 360.0),
      fastAttack: fastAttack ?? this.fastAttack,
      strongAttack: strongAttack ?? this.strongAttack,
      specialDamageMultiplier: _clampMin(
        specialDamageMultiplier ?? this.specialDamageMultiplier,
        0.1,
      ),
      specialSpinRange: _clampMin(
        specialSpinRange ?? this.specialSpinRange,
        20.0,
      ),
      specialStunDurationSeconds: _clampMin(
        specialStunDurationSeconds ?? this.specialStunDurationSeconds,
        0.0,
      ),
      specialStunRangeMultiplier: _clampMin(
        specialStunRangeMultiplier ?? this.specialStunRangeMultiplier,
        0.5,
      ),
      specialRangeMultiplier: _clampMin(
        specialRangeMultiplier ?? this.specialRangeMultiplier,
        0.5,
      ),
      specialKnockbackDistance: _clampMin(
        specialKnockbackDistance ?? this.specialKnockbackDistance,
        0.0,
      ),
    );
  }

  factory WeaponConfig.fromMap(
    WeaponType type,
    Map<dynamic, dynamic>? map,
    WeaponConfig fallback,
  ) {
    if (map == null) return fallback;
    return WeaponConfig(
      type: type,
      range: _readDouble(map, 'range', fallback.range, min: 15.0),
      angleDegrees: _readDouble(
        map,
        'angleDegrees',
        fallback.angleDegrees,
        min: 5.0,
        max: 360.0,
      ),
      specialDamageMultiplier: _readDouble(
        map,
        'specialDamageMultiplier',
        fallback.specialDamageMultiplier,
        min: 0.1,
      ),
      specialSpinRange: _readDouble(
        map,
        'specialSpinRange',
        fallback.specialSpinRange,
        min: 20.0,
      ),
      specialStunDurationSeconds: _readDouble(
        map,
        'specialStunDurationSeconds',
        fallback.specialStunDurationSeconds,
        min: 0.0,
      ),
      specialStunRangeMultiplier: _readDouble(
        map,
        'specialStunRangeMultiplier',
        fallback.specialStunRangeMultiplier,
        min: 0.5,
      ),
      specialRangeMultiplier: _readDouble(
        map,
        'specialRangeMultiplier',
        fallback.specialRangeMultiplier,
        min: 0.5,
      ),
      specialKnockbackDistance: _readDouble(
        map,
        'specialKnockbackDistance',
        fallback.specialKnockbackDistance,
        min: 0.0,
      ),
      fastAttack: AttackPhaseConfig.fromMap(
        _asMap(map['fastAttack']),
        fallback.fastAttack,
      ),
      strongAttack: AttackPhaseConfig.fromMap(
        _asMap(map['strongAttack']),
        fallback.strongAttack,
      ),
    );
  }

  String toYamlBlock(String indent) {
    final lines = <String>[
      '${indent}range: ${_fmt(range)}',
      '${indent}angleDegrees: ${_fmt(angleDegrees)}',
      if (type == WeaponType.sword)
        '${indent}specialSpinRange: ${_fmt(specialSpinRange)}',
      if (type == WeaponType.hammer) ...[
        '${indent}specialStunDurationSeconds: ${_fmt(specialStunDurationSeconds)}',
        '${indent}specialStunRangeMultiplier: ${_fmt(specialStunRangeMultiplier)}',
      ],
      if (type == WeaponType.spear) ...[
        '${indent}specialRangeMultiplier: ${_fmt(specialRangeMultiplier)}',
        '${indent}specialKnockbackDistance: ${_fmt(specialKnockbackDistance)}',
      ],
      '${indent}specialDamageMultiplier: ${_fmt(specialDamageMultiplier)}',
      '${indent}fastAttack:',
      fastAttack.toYamlBlock('$indent  '),
      '${indent}strongAttack:',
      strongAttack.toYamlBlock('$indent  '),
    ];
    return lines.join('\n');
  }
}

class HeroConfig {
  const HeroConfig({
    required this.maxHp,
    required this.walkSpeed,
    required this.runSpeed,
    required this.dashDistance,
    this.dashDuration = 0.20,
    this.doubleTapWindowSeconds = 0.30,
    this.chordGraceSeconds = 0.11,
    required this.hitboxRadius,
    required this.invulnerabilitySeconds,
  });

  final double maxHp;
  final double walkSpeed;
  final double runSpeed;
  final double dashDistance;
  final double dashDuration;
  final double doubleTapWindowSeconds;
  final double chordGraceSeconds;
  final double hitboxRadius;
  final double invulnerabilitySeconds;

  HeroConfig copyWith({
    double? maxHp,
    double? walkSpeed,
    double? runSpeed,
    double? dashDistance,
    double? dashDuration,
    double? doubleTapWindowSeconds,
    double? chordGraceSeconds,
    double? hitboxRadius,
    double? invulnerabilitySeconds,
  }) {
    return HeroConfig(
      maxHp: _clampMin(maxHp ?? this.maxHp, 1.0),
      walkSpeed: _clampMin(walkSpeed ?? this.walkSpeed, 20.0),
      runSpeed: _clampMin(runSpeed ?? this.runSpeed, 20.0),
      dashDistance: _clampMin(dashDistance ?? this.dashDistance, 0.0),
      dashDuration: (dashDuration ?? this.dashDuration).clamp(0.05, 1.0),
      doubleTapWindowSeconds:
          (doubleTapWindowSeconds ?? this.doubleTapWindowSeconds).clamp(
            0.08,
            0.80,
          ),
      chordGraceSeconds: (chordGraceSeconds ?? this.chordGraceSeconds).clamp(
        0.02,
        0.30,
      ),
      hitboxRadius: _clampMin(hitboxRadius ?? this.hitboxRadius, 6.0),
      invulnerabilitySeconds: _clampMin(
        invulnerabilitySeconds ?? this.invulnerabilitySeconds,
        0.0,
      ),
    );
  }

  factory HeroConfig.fromMap(Map<dynamic, dynamic>? map, HeroConfig fallback) {
    if (map == null) return fallback;
    final legacyMoveFallback = map.containsKey('moveSpeed')
        ? _readDouble(map, 'moveSpeed', fallback.walkSpeed, min: 20.0)
        : fallback.walkSpeed;
    return HeroConfig(
      maxHp: _readDouble(map, 'maxHp', fallback.maxHp, min: 1.0),
      walkSpeed: _readDouble(map, 'walkSpeed', legacyMoveFallback, min: 20.0),
      runSpeed: _readDouble(map, 'runSpeed', fallback.runSpeed, min: 20.0),
      dashDistance: _readDouble(
        map,
        'dashDistance',
        fallback.dashDistance,
        min: 0.0,
      ),
      dashDuration: _readDouble(
        map,
        'dashDuration',
        fallback.dashDuration,
        min: 0.05,
        max: 1.0,
      ),
      doubleTapWindowSeconds: _readDouble(
        map,
        'doubleTapWindowSeconds',
        fallback.doubleTapWindowSeconds,
        min: 0.08,
        max: 0.80,
      ),
      chordGraceSeconds: _readDouble(
        map,
        'chordGraceSeconds',
        fallback.chordGraceSeconds,
        min: 0.02,
        max: 0.30,
      ),
      hitboxRadius: _readDouble(
        map,
        'hitboxRadius',
        fallback.hitboxRadius,
        min: 6.0,
      ),
      invulnerabilitySeconds: _readDouble(
        map,
        'invulnerabilitySeconds',
        fallback.invulnerabilitySeconds,
        min: 0.0,
      ),
    );
  }
}

class ComboConfig {
  const ComboConfig({
    required this.speedIncreasePercent,
    required this.specialEveryNthHit,
    this.cancelHitOnEarlyPress = true,
  });

  final double speedIncreasePercent;
  final int specialEveryNthHit;
  final bool cancelHitOnEarlyPress;

  double get speedRate => speedIncreasePercent / 100.0;

  ComboConfig copyWith({
    double? speedIncreasePercent,
    int? specialEveryNthHit,
    bool? cancelHitOnEarlyPress,
  }) {
    return ComboConfig(
      speedIncreasePercent: (speedIncreasePercent ?? this.speedIncreasePercent)
          .clamp(0.0, 200.0),
      specialEveryNthHit: (specialEveryNthHit ?? this.specialEveryNthHit).clamp(
        2,
        20,
      ),
      cancelHitOnEarlyPress:
          cancelHitOnEarlyPress ?? this.cancelHitOnEarlyPress,
    );
  }

  factory ComboConfig.fromMap(
    Map<dynamic, dynamic>? map,
    ComboConfig fallback,
  ) {
    if (map == null) return fallback;
    return ComboConfig(
      speedIncreasePercent: _readDouble(
        map,
        'speedIncreasePercent',
        fallback.speedIncreasePercent,
        min: 0.0,
        max: 200.0,
      ),
      specialEveryNthHit: _readInt(
        map,
        'specialEveryNthHit',
        fallback.specialEveryNthHit,
        min: 2,
        max: 20,
      ),
      cancelHitOnEarlyPress: _readBool(
        map,
        'cancelHitOnEarlyPress',
        fallback.cancelHitOnEarlyPress,
      ),
    );
  }
}

class TrainingRoomConfig {
  const TrainingRoomConfig({
    required this.width,
    required this.height,
    required this.dummyHp,
    required this.dummyRegenDelaySeconds,
  });

  final double width;
  final double height;
  final double dummyHp;
  final double dummyRegenDelaySeconds;

  TrainingRoomConfig copyWith({
    double? width,
    double? height,
    double? dummyHp,
    double? dummyRegenDelaySeconds,
  }) {
    return TrainingRoomConfig(
      width: _clampMin(width ?? this.width, 600.0),
      height: _clampMin(height ?? this.height, 450.0),
      dummyHp: _clampMin(dummyHp ?? this.dummyHp, 10.0),
      dummyRegenDelaySeconds: _clampMin(
        dummyRegenDelaySeconds ?? this.dummyRegenDelaySeconds,
        0.2,
      ),
    );
  }

  factory TrainingRoomConfig.fromMap(
    Map<dynamic, dynamic>? map,
    TrainingRoomConfig fallback,
  ) {
    if (map == null) return fallback;
    return TrainingRoomConfig(
      width: _readDouble(map, 'width', fallback.width, min: 600.0),
      height: _readDouble(map, 'height', fallback.height, min: 450.0),
      dummyHp: _readDouble(map, 'dummyHp', fallback.dummyHp, min: 10.0),
      dummyRegenDelaySeconds: _readDouble(
        map,
        'dummyRegenDelaySeconds',
        fallback.dummyRegenDelaySeconds,
        min: 0.2,
      ),
    );
  }
}

class MeleeMonsterConfig {
  const MeleeMonsterConfig({
    required this.maxHp,
    required this.damage,
    required this.moveSpeed,
    required this.attackRange,
    required this.attackWindupSeconds,
    required this.attackCooldownSeconds,
  });

  final double maxHp;
  final double damage;
  final double moveSpeed;
  final double attackRange;
  final double attackWindupSeconds;
  final double attackCooldownSeconds;

  MeleeMonsterConfig copyWith({
    double? maxHp,
    double? damage,
    double? moveSpeed,
    double? attackRange,
    double? attackWindupSeconds,
    double? attackCooldownSeconds,
  }) {
    return MeleeMonsterConfig(
      maxHp: _clampMin(maxHp ?? this.maxHp, 1.0),
      damage: _clampMin(damage ?? this.damage, 0.0),
      moveSpeed: _clampMin(moveSpeed ?? this.moveSpeed, 10.0),
      attackRange: _clampMin(attackRange ?? this.attackRange, 20.0),
      attackWindupSeconds: _clampMin(
        attackWindupSeconds ?? this.attackWindupSeconds,
        0.05,
      ),
      attackCooldownSeconds: _clampMin(
        attackCooldownSeconds ?? this.attackCooldownSeconds,
        0.1,
      ),
    );
  }

  factory MeleeMonsterConfig.fromMap(
    Map<dynamic, dynamic>? map,
    MeleeMonsterConfig fallback,
  ) {
    if (map == null) return fallback;
    return MeleeMonsterConfig(
      maxHp: _readDouble(map, 'maxHp', fallback.maxHp, min: 1.0),
      damage: _readDouble(map, 'damage', fallback.damage, min: 0.0),
      moveSpeed: _readDouble(map, 'moveSpeed', fallback.moveSpeed, min: 10.0),
      attackRange: _readDouble(
        map,
        'attackRange',
        fallback.attackRange,
        min: 20.0,
      ),
      attackWindupSeconds: _readDouble(
        map,
        'attackWindupSeconds',
        fallback.attackWindupSeconds,
        min: 0.05,
      ),
      attackCooldownSeconds: _readDouble(
        map,
        'attackCooldownSeconds',
        fallback.attackCooldownSeconds,
        min: 0.1,
      ),
    );
  }
}

class RangedMonsterConfig {
  const RangedMonsterConfig({
    required this.maxHp,
    required this.damage,
    required this.moveSpeed,
    required this.attackRangeScreenFraction,
    required this.attackWindupSeconds,
    required this.attackCooldownSeconds,
    required this.projectileSpeed,
    required this.projectileRadius,
  });

  final double maxHp;
  final double damage;
  final double moveSpeed;
  final double attackRangeScreenFraction;
  final double attackWindupSeconds;
  final double attackCooldownSeconds;
  final double projectileSpeed;
  final double projectileRadius;

  RangedMonsterConfig copyWith({
    double? maxHp,
    double? damage,
    double? moveSpeed,
    double? attackRangeScreenFraction,
    double? attackWindupSeconds,
    double? attackCooldownSeconds,
    double? projectileSpeed,
    double? projectileRadius,
  }) {
    return RangedMonsterConfig(
      maxHp: _clampMin(maxHp ?? this.maxHp, 1.0),
      damage: _clampMin(damage ?? this.damage, 0.0),
      moveSpeed: _clampMin(moveSpeed ?? this.moveSpeed, 10.0),
      attackRangeScreenFraction:
          (attackRangeScreenFraction ?? this.attackRangeScreenFraction).clamp(
            0.15,
            1.5,
          ),
      attackWindupSeconds: _clampMin(
        attackWindupSeconds ?? this.attackWindupSeconds,
        0.05,
      ),
      attackCooldownSeconds: _clampMin(
        attackCooldownSeconds ?? this.attackCooldownSeconds,
        0.1,
      ),
      projectileSpeed: _clampMin(projectileSpeed ?? this.projectileSpeed, 40.0),
      projectileRadius: _clampMin(
        projectileRadius ?? this.projectileRadius,
        3.0,
      ),
    );
  }

  factory RangedMonsterConfig.fromMap(
    Map<dynamic, dynamic>? map,
    RangedMonsterConfig fallback,
  ) {
    if (map == null) return fallback;
    return RangedMonsterConfig(
      maxHp: _readDouble(map, 'maxHp', fallback.maxHp, min: 1.0),
      damage: _readDouble(map, 'damage', fallback.damage, min: 0.0),
      moveSpeed: _readDouble(map, 'moveSpeed', fallback.moveSpeed, min: 10.0),
      attackRangeScreenFraction: _readDouble(
        map,
        'attackRangeScreenFraction',
        fallback.attackRangeScreenFraction,
        min: 0.15,
        max: 1.5,
      ),
      attackWindupSeconds: _readDouble(
        map,
        'attackWindupSeconds',
        fallback.attackWindupSeconds,
        min: 0.05,
      ),
      attackCooldownSeconds: _readDouble(
        map,
        'attackCooldownSeconds',
        fallback.attackCooldownSeconds,
        min: 0.1,
      ),
      projectileSpeed: _readDouble(
        map,
        'projectileSpeed',
        fallback.projectileSpeed,
        min: 40.0,
      ),
      projectileRadius: _readDouble(
        map,
        'projectileRadius',
        fallback.projectileRadius,
        min: 3.0,
      ),
    );
  }
}

class BattleRoomConfig {
  const BattleRoomConfig({
    required this.cameraSizeMultiplier,
    required this.spawnIntervalSeconds,
    required this.maxActiveMonsters,
    required this.hpPercentPerSpawn,
    required this.damagePercentPerSpawn,
    required this.speedPercentPerSpawn,
    required this.meleeMonster,
    required this.rangedMonster,
  });

  final double cameraSizeMultiplier;
  final double spawnIntervalSeconds;
  final int maxActiveMonsters;
  final double hpPercentPerSpawn;
  final double damagePercentPerSpawn;
  final double speedPercentPerSpawn;
  final MeleeMonsterConfig meleeMonster;
  final RangedMonsterConfig rangedMonster;

  BattleRoomConfig copyWith({
    double? cameraSizeMultiplier,
    double? spawnIntervalSeconds,
    int? maxActiveMonsters,
    double? hpPercentPerSpawn,
    double? damagePercentPerSpawn,
    double? speedPercentPerSpawn,
    MeleeMonsterConfig? meleeMonster,
    RangedMonsterConfig? rangedMonster,
  }) {
    return BattleRoomConfig(
      cameraSizeMultiplier: (cameraSizeMultiplier ?? this.cameraSizeMultiplier)
          .clamp(1.2, 8.0),
      spawnIntervalSeconds: _clampMin(
        spawnIntervalSeconds ?? this.spawnIntervalSeconds,
        0.5,
      ),
      maxActiveMonsters: (maxActiveMonsters ?? this.maxActiveMonsters).clamp(
        1,
        150,
      ),
      hpPercentPerSpawn: _clampMin(
        hpPercentPerSpawn ?? this.hpPercentPerSpawn,
        0.0,
      ),
      damagePercentPerSpawn: _clampMin(
        damagePercentPerSpawn ?? this.damagePercentPerSpawn,
        0.0,
      ),
      speedPercentPerSpawn: _clampMin(
        speedPercentPerSpawn ?? this.speedPercentPerSpawn,
        0.0,
      ),
      meleeMonster: meleeMonster ?? this.meleeMonster,
      rangedMonster: rangedMonster ?? this.rangedMonster,
    );
  }

  factory BattleRoomConfig.fromMap(
    Map<dynamic, dynamic>? map,
    BattleRoomConfig fallback,
  ) {
    if (map == null) return fallback;
    final scalingMap = _asMap(map['scaling']);
    return BattleRoomConfig(
      cameraSizeMultiplier: _readDouble(
        map,
        'cameraSizeMultiplier',
        fallback.cameraSizeMultiplier,
        min: 1.2,
        max: 8.0,
      ),
      spawnIntervalSeconds: _readDouble(
        map,
        'spawnIntervalSeconds',
        fallback.spawnIntervalSeconds,
        min: 0.5,
      ),
      maxActiveMonsters: _readInt(
        map,
        'maxActiveMonsters',
        fallback.maxActiveMonsters,
        min: 1,
        max: 150,
      ),
      hpPercentPerSpawn: _readDouble(
        scalingMap,
        'hpPercentPerSpawn',
        fallback.hpPercentPerSpawn,
        min: 0.0,
      ),
      damagePercentPerSpawn: _readDouble(
        scalingMap,
        'damagePercentPerSpawn',
        fallback.damagePercentPerSpawn,
        min: 0.0,
      ),
      speedPercentPerSpawn: _readDouble(
        scalingMap,
        'speedPercentPerSpawn',
        fallback.speedPercentPerSpawn,
        min: 0.0,
      ),
      meleeMonster: MeleeMonsterConfig.fromMap(
        _asMap(map['meleeMonster']),
        fallback.meleeMonster,
      ),
      rangedMonster: RangedMonsterConfig.fromMap(
        _asMap(map['rangedMonster']),
        fallback.rangedMonster,
      ),
    );
  }
}

class GameConfig {
  const GameConfig({
    required this.hero,
    required this.combo,
    required this.sword,
    required this.hammer,
    required this.spear,
    required this.trainingRoom,
    required this.battleRoom,
  });

  final HeroConfig hero;
  final ComboConfig combo;
  final WeaponConfig sword;
  final WeaponConfig hammer;
  final WeaponConfig spear;
  final TrainingRoomConfig trainingRoom;
  final BattleRoomConfig battleRoom;

  WeaponConfig weaponFor(WeaponType type) {
    switch (type) {
      case WeaponType.sword:
        return sword;
      case WeaponType.hammer:
        return hammer;
      case WeaponType.spear:
        return spear;
    }
  }

  GameConfig withWeapon(WeaponConfig updated) {
    switch (updated.type) {
      case WeaponType.sword:
        return copyWith(sword: updated);
      case WeaponType.hammer:
        return copyWith(hammer: updated);
      case WeaponType.spear:
        return copyWith(spear: updated);
    }
  }

  GameConfig copyWith({
    HeroConfig? hero,
    ComboConfig? combo,
    WeaponConfig? sword,
    WeaponConfig? hammer,
    WeaponConfig? spear,
    TrainingRoomConfig? trainingRoom,
    BattleRoomConfig? battleRoom,
  }) {
    return GameConfig(
      hero: hero ?? this.hero,
      combo: combo ?? this.combo,
      sword: sword ?? this.sword,
      hammer: hammer ?? this.hammer,
      spear: spear ?? this.spear,
      trainingRoom: trainingRoom ?? this.trainingRoom,
      battleRoom: battleRoom ?? this.battleRoom,
    );
  }

  static GameConfig defaults() {
    return const GameConfig(
      hero: HeroConfig(
        maxHp: 250.0,
        walkSpeed: 190.0,
        runSpeed: 330.0,
        dashDistance: 165.0,
        dashDuration: 0.20,
        doubleTapWindowSeconds: 0.30,
        chordGraceSeconds: 0.11,
        hitboxRadius: 20.0,
        invulnerabilitySeconds: 0.35,
      ),
      combo: ComboConfig(speedIncreasePercent: 12.0, specialEveryNthHit: 3, cancelHitOnEarlyPress: true),
      sword: WeaponConfig(
        type: WeaponType.sword,
        range: 105.0,
        angleDegrees: 135.0,
        specialSpinRange: 120.0,
        specialDamageMultiplier: 1.35,
        fastAttack: AttackPhaseConfig(
          backSwing: 0.12,
          forwardSwing: 0.10,
          hit: 0.17,
          returnPhase: 0.14,
          damage: 26.0,
          dashDistance: 95.0,
        ),
        strongAttack: AttackPhaseConfig(
          backSwing: 0.18,
          forwardSwing: 0.15,
          hit: 0.255,
          returnPhase: 0.21,
          damage: 39.0,
          dashDistance: 215.0,
        ),
      ),
      hammer: WeaponConfig(
        type: WeaponType.hammer,
        range: 98.0,
        angleDegrees: 95.0,
        specialStunDurationSeconds: 1.8,
        specialStunRangeMultiplier: 1.25,
        specialDamageMultiplier: 1.4,
        fastAttack: AttackPhaseConfig(
          backSwing: 0.20,
          forwardSwing: 0.15,
          hit: 0.19,
          returnPhase: 0.22,
          damage: 38.0,
          dashDistance: 85.0,
        ),
        strongAttack: AttackPhaseConfig(
          backSwing: 0.30,
          forwardSwing: 0.225,
          hit: 0.285,
          returnPhase: 0.33,
          damage: 57.0,
          dashDistance: 195.0,
        ),
      ),
      spear: WeaponConfig(
        type: WeaponType.spear,
        range: 165.0,
        angleDegrees: 46.0,
        specialRangeMultiplier: 1.40,
        specialKnockbackDistance: 95.0,
        specialDamageMultiplier: 1.30,
        fastAttack: AttackPhaseConfig(
          backSwing: 0.11,
          forwardSwing: 0.09,
          hit: 0.16,
          returnPhase: 0.13,
          damage: 24.0,
          dashDistance: 110.0,
        ),
        strongAttack: AttackPhaseConfig(
          backSwing: 0.165,
          forwardSwing: 0.135,
          hit: 0.24,
          returnPhase: 0.195,
          damage: 36.0,
          dashDistance: 245.0,
        ),
      ),
      trainingRoom: TrainingRoomConfig(
        width: 1280.0,
        height: 820.0,
        dummyHp: 5000.0,
        dummyRegenDelaySeconds: 3.0,
      ),
      battleRoom: BattleRoomConfig(
        cameraSizeMultiplier: 3.0,
        spawnIntervalSeconds: 5.0,
        maxActiveMonsters: 35,
        hpPercentPerSpawn: 7.0,
        damagePercentPerSpawn: 5.0,
        speedPercentPerSpawn: 1.5,
        meleeMonster: MeleeMonsterConfig(
          maxHp: 95.0,
          damage: 18.0,
          moveSpeed: 135.0,
          attackRange: 58.0,
          attackWindupSeconds: 0.42,
          attackCooldownSeconds: 1.15,
        ),
        rangedMonster: RangedMonsterConfig(
          maxHp: 65.0,
          damage: 15.0,
          moveSpeed: 105.0,
          attackRangeScreenFraction: 0.50,
          attackWindupSeconds: 0.50,
          attackCooldownSeconds: 1.75,
          projectileSpeed: 310.0,
          projectileRadius: 11.0,
        ),
      ),
    );
  }

  factory GameConfig.fromYamlString(String yamlSource, {GameConfig? fallback}) {
    final base = fallback ?? GameConfig.defaults();
    final parsed = loadYaml(yamlSource);
    if (parsed is! YamlMap) {
      throw const FormatException('Root of YAML config must be a mapping.');
    }
    final weaponsMap = _asMap(parsed['weapons']);
    return GameConfig(
      hero: HeroConfig.fromMap(_asMap(parsed['hero']), base.hero),
      combo: ComboConfig.fromMap(_asMap(parsed['combo']), base.combo),
      sword: WeaponConfig.fromMap(
        WeaponType.sword,
        _asMap(weaponsMap?['sword']),
        base.sword,
      ),
      hammer: WeaponConfig.fromMap(
        WeaponType.hammer,
        _asMap(weaponsMap?['hammer']),
        base.hammer,
      ),
      spear: WeaponConfig.fromMap(
        WeaponType.spear,
        _asMap(weaponsMap?['spear']),
        base.spear,
      ),
      trainingRoom: TrainingRoomConfig.fromMap(
        _asMap(parsed['trainingRoom']),
        base.trainingRoom,
      ),
      battleRoom: BattleRoomConfig.fromMap(
        _asMap(parsed['battleRoom']),
        base.battleRoom,
      ),
    );
  }

  String toYamlString() {
    return '''# Diablo-Style 2D Combat Prototype Configuration
# Edit any values below and click "Apply YAML" to update live gameplay.

hero:
  maxHp: ${_fmt(hero.maxHp)}
  walkSpeed: ${_fmt(hero.walkSpeed)}
  runSpeed: ${_fmt(hero.runSpeed)}
  dashDistance: ${_fmt(hero.dashDistance)}
  dashDuration: ${_fmt(hero.dashDuration)}
  doubleTapWindowSeconds: ${_fmt(hero.doubleTapWindowSeconds)}
  chordGraceSeconds: ${_fmt(hero.chordGraceSeconds)}
  hitboxRadius: ${_fmt(hero.hitboxRadius)}
  invulnerabilitySeconds: ${_fmt(hero.invulnerabilitySeconds)}

combo:
  speedIncreasePercent: ${_fmt(combo.speedIncreasePercent)}
  specialEveryNthHit: ${combo.specialEveryNthHit}
  cancelHitOnEarlyPress: ${combo.cancelHitOnEarlyPress}

weapons:
  sword:
${sword.toYamlBlock('    ')}

  hammer:
${hammer.toYamlBlock('    ')}

  spear:
${spear.toYamlBlock('    ')}

trainingRoom:
  width: ${_fmt(trainingRoom.width)}
  height: ${_fmt(trainingRoom.height)}
  dummyHp: ${_fmt(trainingRoom.dummyHp)}
  dummyRegenDelaySeconds: ${_fmt(trainingRoom.dummyRegenDelaySeconds)}

battleRoom:
  cameraSizeMultiplier: ${_fmt(battleRoom.cameraSizeMultiplier)}
  spawnIntervalSeconds: ${_fmt(battleRoom.spawnIntervalSeconds)}
  maxActiveMonsters: ${battleRoom.maxActiveMonsters}
  scaling:
    hpPercentPerSpawn: ${_fmt(battleRoom.hpPercentPerSpawn)}
    damagePercentPerSpawn: ${_fmt(battleRoom.damagePercentPerSpawn)}
    speedPercentPerSpawn: ${_fmt(battleRoom.speedPercentPerSpawn)}
  meleeMonster:
    maxHp: ${_fmt(battleRoom.meleeMonster.maxHp)}
    damage: ${_fmt(battleRoom.meleeMonster.damage)}
    moveSpeed: ${_fmt(battleRoom.meleeMonster.moveSpeed)}
    attackRange: ${_fmt(battleRoom.meleeMonster.attackRange)}
    attackWindupSeconds: ${_fmt(battleRoom.meleeMonster.attackWindupSeconds)}
    attackCooldownSeconds: ${_fmt(battleRoom.meleeMonster.attackCooldownSeconds)}
  rangedMonster:
    maxHp: ${_fmt(battleRoom.rangedMonster.maxHp)}
    damage: ${_fmt(battleRoom.rangedMonster.damage)}
    moveSpeed: ${_fmt(battleRoom.rangedMonster.moveSpeed)}
    attackRangeScreenFraction: ${_fmt(battleRoom.rangedMonster.attackRangeScreenFraction)}
    attackWindupSeconds: ${_fmt(battleRoom.rangedMonster.attackWindupSeconds)}
    attackCooldownSeconds: ${_fmt(battleRoom.rangedMonster.attackCooldownSeconds)}
    projectileSpeed: ${_fmt(battleRoom.rangedMonster.projectileSpeed)}
    projectileRadius: ${_fmt(battleRoom.rangedMonster.projectileRadius)}
''';
  }
}

Map<dynamic, dynamic>? _asMap(dynamic value) {
  if (value is Map) return value;
  return null;
}

double _clampMin(double v, double min) =>
    v.isNaN || v.isInfinite ? min : (v < min ? min : v);

double _readDouble(
  Map<dynamic, dynamic>? map,
  String key,
  double fallback, {
  double? min,
  double? max,
}) {
  if (map == null || !map.containsKey(key)) return fallback;
  final raw = map[key];
  double? parsed;
  if (raw is num) {
    parsed = raw.toDouble();
  } else if (raw is String) {
    parsed = double.tryParse(raw.trim());
  }
  if (parsed == null || parsed.isNaN || parsed.isInfinite) {
    throw FormatException('Invalid numeric value for "$key": $raw');
  }
  if (min != null && parsed < min) parsed = min;
  if (max != null && parsed > max) parsed = max;
  return parsed;
}

int _readInt(
  Map<dynamic, dynamic>? map,
  String key,
  int fallback, {
  int? min,
  int? max,
}) {
  if (map == null || !map.containsKey(key)) return fallback;
  final raw = map[key];
  int? parsed;
  if (raw is int) {
    parsed = raw;
  } else if (raw is num) {
    parsed = raw.round();
  } else if (raw is String) {
    parsed = int.tryParse(raw.trim());
  }
  if (parsed == null) {
    throw FormatException('Invalid integer value for "$key": $raw');
  }
  if (min != null && parsed < min) parsed = min;
  if (max != null && parsed > max) parsed = max;
  return parsed;
}

bool _readBool(
  Map<dynamic, dynamic>? map,
  String key,
  bool fallback,
) {
  if (map == null || !map.containsKey(key)) return fallback;
  final raw = map[key];
  if (raw is bool) return raw;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == 'yes' || lower == '1') return true;
    if (lower == 'false' || lower == 'no' || lower == '0') return false;
  }
  return fallback;
}

String _fmt(double v) {
  final fixed = v.toStringAsFixed(3);
  if (!fixed.contains('.')) return fixed;
  var trimmed = fixed.replaceFirst(RegExp(r'0+$'), '');
  if (trimmed.endsWith('.')) trimmed = '${trimmed}0';
  return trimmed;
}
