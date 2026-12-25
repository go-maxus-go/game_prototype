import 'package:yaml/yaml.dart';

enum WeaponType {
  sword('Sword', '1', 'Wide arc • Combos: JJL, JKJL, LKJJJ'),
  hammer('Hammer', '2', 'Heavy smash • Combos: KKL, JKLK, LKJKL'),
  spear('Spear', '3', 'Long reach • Combos: JKL, KJJL, LJJJK');

  const WeaponType(this.label, this.keyLabel, this.summary);
  final String label;
  final String keyLabel;
  final String summary;
}

enum AttackKind {
  light('Light (J)', 'J', 'Light'),
  medium('Medium (K)', 'K', 'Medium'),
  strong('Strong (L)', 'L', 'Strong');

  const AttackKind(this.label, this.keyChar, this.shortName);
  final String label;
  final String keyChar;
  final String shortName;

  static AttackKind? fromKeyChar(String ch) {
    switch (ch.trim().toUpperCase()) {
      case 'J':
        return AttackKind.light;
      case 'K':
        return AttackKind.medium;
      case 'L':
        return AttackKind.strong;
      default:
        return null;
    }
  }
}

class WeaponComboMove {
  const WeaponComboMove({
    required this.name,
    required this.sequence,
    required this.description,
    this.damageMultiplier = 1.0,
    this.rangeMultiplier = 1.0,
    this.angleDegreesOverride,
    this.is360Spin = false,
    this.stunDurationSeconds = 0.0,
    this.knockbackDistance = 0.0,
    this.dashDistanceMultiplier = 1.0,
    this.repeatCount = 1,
    this.repeatSpeedMultiplier = 2.0,
  });

  final String name;
  final List<AttackKind> sequence;
  final String description;
  final double damageMultiplier;
  final double rangeMultiplier;
  final double? angleDegreesOverride;
  final bool is360Spin;
  final double stunDurationSeconds;
  final double knockbackDistance;
  final double dashDistanceMultiplier;
  final int repeatCount;
  final double repeatSpeedMultiplier;

  String get sequenceCode => sequence.map((k) => k.keyChar).join();

  static List<AttackKind> parseSequence(String raw) {
    final result = <AttackKind>[];
    for (var i = 0; i < raw.length; i++) {
      final kind = AttackKind.fromKeyChar(raw[i]);
      if (kind != null) {
        result.add(kind);
      }
    }
    return result;
  }

  factory WeaponComboMove.fromMap(Map<dynamic, dynamic> map) {
    final seqStr = (map['sequence'] ?? '').toString();
    final seq = parseSequence(seqStr);
    if (seq.length < 2) {
      throw FormatException(
        'Combo sequence "$seqStr" must contain at least 2 valid attack keys (J/K/L).',
      );
    }
    final rawAngle = map['angleDegreesOverride'];
    double? angleOverride;
    if (rawAngle != null) {
      angleOverride = _readDouble(
        map,
        'angleDegreesOverride',
        180.0,
        min: 10.0,
        max: 360.0,
      );
    }
    return WeaponComboMove(
      name: (map['name'] ?? seq.map((k) => k.keyChar).join()).toString(),
      sequence: List<AttackKind>.unmodifiable(seq),
      description: (map['description'] ?? 'Combo finisher').toString(),
      damageMultiplier: _readDouble(
        map,
        'damageMultiplier',
        1.0,
        min: 0.1,
        max: 10.0,
      ),
      rangeMultiplier: _readDouble(
        map,
        'rangeMultiplier',
        1.0,
        min: 0.5,
        max: 4.0,
      ),
      angleDegreesOverride: angleOverride,
      is360Spin: _readBool(map, 'is360Spin', false),
      stunDurationSeconds: _readDouble(
        map,
        'stunDurationSeconds',
        0.0,
        min: 0.0,
        max: 10.0,
      ),
      knockbackDistance: _readDouble(
        map,
        'knockbackDistance',
        0.0,
        min: 0.0,
        max: 500.0,
      ),
      dashDistanceMultiplier: _readDouble(
        map,
        'dashDistanceMultiplier',
        1.0,
        min: 0.5,
        max: 4.0,
      ),
      repeatCount: _readInt(map, 'repeatCount', 1, min: 1, max: 6),
      repeatSpeedMultiplier: _readDouble(
        map,
        'repeatSpeedMultiplier',
        2.0,
        min: 1.0,
        max: 5.0,
      ),
    );
  }

  String toYamlBlock(String indent) {
    final safeDesc = description.replaceAll('"', r'\"');
    final safeName = name.replaceAll('"', r'\"');
    final lines = <String>[
      '$indent- name: "$safeName"',
      '$indent  sequence: "$sequenceCode"',
      '$indent  description: "$safeDesc"',
      '$indent  damageMultiplier: ${_fmt(damageMultiplier)}',
      if ((rangeMultiplier - 1.0).abs() > 1e-4)
        '$indent  rangeMultiplier: ${_fmt(rangeMultiplier)}',
      if (angleDegreesOverride != null)
        '$indent  angleDegreesOverride: ${_fmt(angleDegreesOverride!)}',
      if (is360Spin) '$indent  is360Spin: true',
      if (stunDurationSeconds > 0)
        '$indent  stunDurationSeconds: ${_fmt(stunDurationSeconds)}',
      if (knockbackDistance > 0)
        '$indent  knockbackDistance: ${_fmt(knockbackDistance)}',
      if ((dashDistanceMultiplier - 1.0).abs() > 1e-4)
        '$indent  dashDistanceMultiplier: ${_fmt(dashDistanceMultiplier)}',
      if (repeatCount > 1) ...[
        '$indent  repeatCount: $repeatCount',
        '$indent  repeatSpeedMultiplier: ${_fmt(repeatSpeedMultiplier)}',
      ],
    ];
    return lines.join('\n');
  }
}

enum RoomType {
  training('Training Sanctuary'),
  battle('Battle Pit'),
  raceTrack('Race Track');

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
    required this.lightAttack,
    required this.mediumAttack,
    required this.strongAttack,
    required this.specialDamageMultiplier,
    this.combos = const [],
    this.specialSpinRange = 120.0,
    this.specialStunDurationSeconds = 1.8,
    this.specialStunRangeMultiplier = 1.25,
    this.specialRangeMultiplier = 1.40,
    this.specialKnockbackDistance = 95.0,
  });

  final WeaponType type;
  final double range;
  final double angleDegrees;
  final AttackPhaseConfig lightAttack;
  final AttackPhaseConfig mediumAttack;
  final AttackPhaseConfig strongAttack;
  final double specialDamageMultiplier;
  final List<WeaponComboMove> combos;

  // Sword 3rd-hit special
  final double specialSpinRange;

  // Hammer 3rd-hit special
  final double specialStunDurationSeconds;
  final double specialStunRangeMultiplier;

  // Spear 3rd-hit special
  final double specialRangeMultiplier;
  final double specialKnockbackDistance;

  AttackPhaseConfig attackFor(AttackKind kind) {
    switch (kind) {
      case AttackKind.light:
        return lightAttack;
      case AttackKind.medium:
        return mediumAttack;
      case AttackKind.strong:
        return strongAttack;
    }
  }

  WeaponConfig copyWith({
    double? range,
    double? angleDegrees,
    AttackPhaseConfig? lightAttack,
    AttackPhaseConfig? mediumAttack,
    AttackPhaseConfig? strongAttack,
    double? specialDamageMultiplier,
    List<WeaponComboMove>? combos,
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
      lightAttack: lightAttack ?? this.lightAttack,
      mediumAttack: mediumAttack ?? this.mediumAttack,
      strongAttack: strongAttack ?? this.strongAttack,
      specialDamageMultiplier: _clampMin(
        specialDamageMultiplier ?? this.specialDamageMultiplier,
        0.1,
      ),
      combos: combos ?? this.combos,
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
    List<WeaponComboMove> parsedCombos = fallback.combos;
    final rawCombos = map['combos'];
    if (rawCombos is List) {
      final list = <WeaponComboMove>[];
      for (final item in rawCombos) {
        final itemMap = _asMap(item);
        if (itemMap != null) {
          list.add(WeaponComboMove.fromMap(itemMap));
        }
      }
      if (list.isNotEmpty) {
        parsedCombos = List<WeaponComboMove>.unmodifiable(list);
      }
    }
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
      lightAttack: AttackPhaseConfig.fromMap(
        _asMap(map['lightAttack'] ?? map['fastAttack']),
        fallback.lightAttack,
      ),
      mediumAttack: AttackPhaseConfig.fromMap(
        _asMap(map['mediumAttack']),
        fallback.mediumAttack,
      ),
      strongAttack: AttackPhaseConfig.fromMap(
        _asMap(map['strongAttack']),
        fallback.strongAttack,
      ),
      combos: parsedCombos,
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
      '${indent}lightAttack:',
      lightAttack.toYamlBlock('$indent  '),
      '${indent}mediumAttack:',
      mediumAttack.toYamlBlock('$indent  '),
      '${indent}strongAttack:',
      strongAttack.toYamlBlock('$indent  '),
      if (combos.isNotEmpty) ...[
        '${indent}combos:',
        for (final c in combos) c.toYamlBlock('$indent  '),
      ],
    ];
    return lines.join('\n');
  }
}

class HeroConfig {
  const HeroConfig({
    required this.maxHp,
    required this.runSpeed,
    this.dashDistance = 165.0,
    this.dashDuration = 0.20,
    this.walkDuringAttacks = false,
    this.keepMomentumDuringAttacks = true,
    this.allowDashAttacks = false,
    required this.hitboxRadius,
    required this.invulnerabilitySeconds,
  });

  final double maxHp;
  final double runSpeed;
  final double dashDistance;
  final double dashDuration;
  final bool walkDuringAttacks;
  final bool keepMomentumDuringAttacks;
  final bool allowDashAttacks;
  final double hitboxRadius;
  final double invulnerabilitySeconds;

  HeroConfig copyWith({
    double? maxHp,
    double? runSpeed,
    double? dashDistance,
    double? dashDuration,
    bool? walkDuringAttacks,
    bool? keepMomentumDuringAttacks,
    bool? allowDashAttacks,
    double? hitboxRadius,
    double? invulnerabilitySeconds,
  }) {
    return HeroConfig(
      maxHp: _clampMin(maxHp ?? this.maxHp, 1.0),
      runSpeed: (runSpeed ?? this.runSpeed).clamp(20.0, 2000.0),
      dashDistance: _clampMin(dashDistance ?? this.dashDistance, 0.0),
      dashDuration: (dashDuration ?? this.dashDuration).clamp(0.05, 1.0),
      walkDuringAttacks: walkDuringAttacks ?? this.walkDuringAttacks,
      keepMomentumDuringAttacks:
          keepMomentumDuringAttacks ?? this.keepMomentumDuringAttacks,
      allowDashAttacks: allowDashAttacks ?? this.allowDashAttacks,
      hitboxRadius: _clampMin(hitboxRadius ?? this.hitboxRadius, 6.0),
      invulnerabilitySeconds: _clampMin(
        invulnerabilitySeconds ?? this.invulnerabilitySeconds,
        0.0,
      ),
    );
  }

  factory HeroConfig.fromMap(Map<dynamic, dynamic>? map, HeroConfig fallback) {
    if (map == null) return fallback;
    return HeroConfig(
      maxHp: _readDouble(map, 'maxHp', fallback.maxHp, min: 1.0),
      runSpeed: _readDouble(
        map,
        'runSpeed',
        fallback.runSpeed,
        min: 20.0,
        max: 2000.0,
      ),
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
      walkDuringAttacks: _readBool(
        map,
        'walkDuringAttacks',
        fallback.walkDuringAttacks,
      ),
      keepMomentumDuringAttacks: _readBool(
        map,
        'keepMomentumDuringAttacks',
        fallback.keepMomentumDuringAttacks,
      ),
      allowDashAttacks: _readBool(
        map,
        'allowDashAttacks',
        fallback.allowDashAttacks,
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
    this.allowEarlyComboBuffer = true,
    this.skipReturnOnCombo = true,
    this.cancelHitOnEarlyPress = false,
  });

  final double speedIncreasePercent;
  final int specialEveryNthHit;
  final bool allowEarlyComboBuffer;
  final bool skipReturnOnCombo;
  final bool cancelHitOnEarlyPress;

  double get speedRate => speedIncreasePercent / 100.0;

  ComboConfig copyWith({
    double? speedIncreasePercent,
    int? specialEveryNthHit,
    bool? allowEarlyComboBuffer,
    bool? skipReturnOnCombo,
    bool? cancelHitOnEarlyPress,
  }) {
    return ComboConfig(
      speedIncreasePercent: (speedIncreasePercent ?? this.speedIncreasePercent)
          .clamp(0.0, 200.0),
      specialEveryNthHit: (specialEveryNthHit ?? this.specialEveryNthHit).clamp(
        2,
        20,
      ),
      allowEarlyComboBuffer:
          allowEarlyComboBuffer ?? this.allowEarlyComboBuffer,
      skipReturnOnCombo: skipReturnOnCombo ?? this.skipReturnOnCombo,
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
      allowEarlyComboBuffer: _readBool(
        map,
        'allowEarlyComboBuffer',
        fallback.allowEarlyComboBuffer,
      ),
      skipReturnOnCombo: _readBool(
        map,
        'skipReturnOnCombo',
        fallback.skipReturnOnCombo,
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
    this.energyCircleRegenPerSecond = 50.0,
    this.energyCircleRadius = 64.0,
  });

  final double width;
  final double height;
  final double dummyHp;
  final double dummyRegenDelaySeconds;
  final double energyCircleRegenPerSecond;
  final double energyCircleRadius;

  TrainingRoomConfig copyWith({
    double? width,
    double? height,
    double? dummyHp,
    double? dummyRegenDelaySeconds,
    double? energyCircleRegenPerSecond,
    double? energyCircleRadius,
  }) {
    return TrainingRoomConfig(
      width: _clampMin(width ?? this.width, 600.0),
      height: _clampMin(height ?? this.height, 450.0),
      dummyHp: _clampMin(dummyHp ?? this.dummyHp, 10.0),
      dummyRegenDelaySeconds: _clampMin(
        dummyRegenDelaySeconds ?? this.dummyRegenDelaySeconds,
        0.2,
      ),
      energyCircleRegenPerSecond: _clampMin(
        energyCircleRegenPerSecond ?? this.energyCircleRegenPerSecond,
        0.0,
      ),
      energyCircleRadius: _clampMin(
        energyCircleRadius ?? this.energyCircleRadius,
        20.0,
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
      energyCircleRegenPerSecond: _readDouble(
        map,
        'energyCircleRegenPerSecond',
        fallback.energyCircleRegenPerSecond,
        min: 0.0,
      ),
      energyCircleRadius: _readDouble(
        map,
        'energyCircleRadius',
        fallback.energyCircleRadius,
        min: 20.0,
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
    this.projectileMaxRangeScreenFraction = 0.36,
    this.retreatTriggerFraction = 0.45,
    this.retreatSpeedMultiplier = 1.25,
    this.retreatMaxSeconds = 1.20,
  });

  final double maxHp;
  final double damage;
  final double moveSpeed;
  final double attackRangeScreenFraction;
  final double attackWindupSeconds;
  final double attackCooldownSeconds;
  final double projectileSpeed;
  final double projectileRadius;

  /// Maximum distance (as fraction of camera width) a thrown stone travels before dropping.
  final double projectileMaxRangeScreenFraction;

  /// Fraction of throw range below which the goblin sprints away to keep distance.
  final double retreatTriggerFraction;

  /// Speed multiplier while sprinting away from a close hero.
  final double retreatSpeedMultiplier;

  /// Max seconds of continuous retreat before turning to throw (prevents wall-sticking).
  final double retreatMaxSeconds;

  RangedMonsterConfig copyWith({
    double? maxHp,
    double? damage,
    double? moveSpeed,
    double? attackRangeScreenFraction,
    double? attackWindupSeconds,
    double? attackCooldownSeconds,
    double? projectileSpeed,
    double? projectileRadius,
    double? projectileMaxRangeScreenFraction,
    double? retreatTriggerFraction,
    double? retreatSpeedMultiplier,
    double? retreatMaxSeconds,
  }) {
    return RangedMonsterConfig(
      maxHp: _clampMin(maxHp ?? this.maxHp, 1.0),
      damage: _clampMin(damage ?? this.damage, 0.0),
      moveSpeed: _clampMin(moveSpeed ?? this.moveSpeed, 10.0),
      attackRangeScreenFraction:
          (attackRangeScreenFraction ?? this.attackRangeScreenFraction).clamp(
            0.12,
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
      projectileMaxRangeScreenFraction:
          (projectileMaxRangeScreenFraction ??
                  this.projectileMaxRangeScreenFraction)
              .clamp(0.15, 2.0),
      retreatTriggerFraction:
          (retreatTriggerFraction ?? this.retreatTriggerFraction).clamp(
            0.0,
            0.90,
          ),
      retreatSpeedMultiplier:
          (retreatSpeedMultiplier ?? this.retreatSpeedMultiplier).clamp(
            0.5,
            2.5,
          ),
      retreatMaxSeconds: (retreatMaxSeconds ?? this.retreatMaxSeconds).clamp(
        0.2,
        5.0,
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
        min: 0.12,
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
      projectileMaxRangeScreenFraction: _readDouble(
        map,
        'projectileMaxRangeScreenFraction',
        fallback.projectileMaxRangeScreenFraction,
        min: 0.15,
        max: 2.0,
      ),
      retreatTriggerFraction: _readDouble(
        map,
        'retreatTriggerFraction',
        fallback.retreatTriggerFraction,
        min: 0.0,
        max: 0.90,
      ),
      retreatSpeedMultiplier: _readDouble(
        map,
        'retreatSpeedMultiplier',
        fallback.retreatSpeedMultiplier,
        min: 0.5,
        max: 2.5,
      ),
      retreatMaxSeconds: _readDouble(
        map,
        'retreatMaxSeconds',
        fallback.retreatMaxSeconds,
        min: 0.2,
        max: 5.0,
      ),
    );
  }
}

class BattleRoomConfig {
  const BattleRoomConfig({
    required this.cameraSizeMultiplier,
    required this.spawnIntervalSeconds,
    this.baseMonstersPerSpawn = 1,
    this.extraMonsterIntervalSeconds = 120.0,
    this.extraMonstersPerInterval = 1,
    required this.maxActiveMonsters,
    this.monsterDropChance = 0.30,
    this.healDropSharePercent = 75.0,
    this.healthPackHealPercent = 50.0,
    this.energyPackRestorePercent = 25.0,
    required this.hpPercentPerSpawn,
    required this.damagePercentPerSpawn,
    required this.speedPercentPerSpawn,
    required this.meleeMonster,
    required this.rangedMonster,
  });

  final double cameraSizeMultiplier;
  final double spawnIntervalSeconds;
  final int baseMonstersPerSpawn;
  final double extraMonsterIntervalSeconds;
  final int extraMonstersPerInterval;
  final int maxActiveMonsters;

  /// Probability (0.0..1.0) that a defeated monster drops either a Health or Energy pack.
  final double monsterDropChance;

  /// Percentage (0..100) of monster drops that are Health packs; the remainder
  /// (100 - healDropSharePercent) are Energy packs. Default: 75% Heal / 25% Energy.
  final double healDropSharePercent;

  final double healthPackHealPercent;
  final double energyPackRestorePercent;

  double get energyDropSharePercent =>
      (100.0 - healDropSharePercent).clamp(0.0, 100.0);

  final double hpPercentPerSpawn;
  final double damagePercentPerSpawn;
  final double speedPercentPerSpawn;
  final MeleeMonsterConfig meleeMonster;
  final RangedMonsterConfig rangedMonster;

  /// Number of monsters spawned per spawn tick at [elapsedSeconds] into the
  /// Battle Pit run. Defaults to 1 monster for the first 2 minutes, 2 after
  /// 2 minutes, 3 after 4 minutes, etc.
  int monstersPerSpawnAt(double elapsedSeconds) {
    if (extraMonsterIntervalSeconds <= 0.0 ||
        extraMonstersPerInterval <= 0 ||
        elapsedSeconds < 0.0) {
      return baseMonstersPerSpawn;
    }
    final steps = (elapsedSeconds / extraMonsterIntervalSeconds).floor();
    return baseMonstersPerSpawn + steps * extraMonstersPerInterval;
  }

  BattleRoomConfig copyWith({
    double? cameraSizeMultiplier,
    double? spawnIntervalSeconds,
    int? baseMonstersPerSpawn,
    double? extraMonsterIntervalSeconds,
    int? extraMonstersPerInterval,
    int? maxActiveMonsters,
    double? monsterDropChance,
    double? healDropSharePercent,
    double? healthPackHealPercent,
    double? energyPackRestorePercent,
    double? hpPercentPerSpawn,
    double? damagePercentPerSpawn,
    double? speedPercentPerSpawn,
    MeleeMonsterConfig? meleeMonster,
    RangedMonsterConfig? rangedMonster,
  }) {
    return BattleRoomConfig(
      cameraSizeMultiplier: (cameraSizeMultiplier ?? this.cameraSizeMultiplier)
          .clamp(1.0, 8.0),
      spawnIntervalSeconds: _clampMin(
        spawnIntervalSeconds ?? this.spawnIntervalSeconds,
        0.5,
      ),
      baseMonstersPerSpawn:
          (baseMonstersPerSpawn ?? this.baseMonstersPerSpawn).clamp(1, 20),
      extraMonsterIntervalSeconds:
          (extraMonsterIntervalSeconds ?? this.extraMonsterIntervalSeconds)
              .clamp(0.0, 600.0),
      extraMonstersPerInterval:
          (extraMonstersPerInterval ?? this.extraMonstersPerInterval).clamp(
            0,
            10,
          ),
      maxActiveMonsters: (maxActiveMonsters ?? this.maxActiveMonsters).clamp(
        1,
        150,
      ),
      monsterDropChance: (monsterDropChance ?? this.monsterDropChance).clamp(
        0.0,
        1.0,
      ),
      healDropSharePercent:
          (healDropSharePercent ?? this.healDropSharePercent).clamp(0.0, 100.0),
      healthPackHealPercent:
          (healthPackHealPercent ?? this.healthPackHealPercent).clamp(
            1.0,
            100.0,
          ),
      energyPackRestorePercent:
          (energyPackRestorePercent ?? this.energyPackRestorePercent).clamp(
            1.0,
            100.0,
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
        min: 1.0,
        max: 8.0,
      ),
      spawnIntervalSeconds: _readDouble(
        map,
        'spawnIntervalSeconds',
        fallback.spawnIntervalSeconds,
        min: 0.5,
      ),
      baseMonstersPerSpawn: _readInt(
        map,
        'baseMonstersPerSpawn',
        fallback.baseMonstersPerSpawn,
        min: 1,
        max: 20,
      ),
      extraMonsterIntervalSeconds: _readDouble(
        map,
        'extraMonsterIntervalSeconds',
        fallback.extraMonsterIntervalSeconds,
        min: 0.0,
        max: 600.0,
      ),
      extraMonstersPerInterval: _readInt(
        map,
        'extraMonstersPerInterval',
        fallback.extraMonstersPerInterval,
        min: 0,
        max: 10,
      ),
      maxActiveMonsters: _readInt(
        map,
        'maxActiveMonsters',
        fallback.maxActiveMonsters,
        min: 1,
        max: 150,
      ),
      monsterDropChance: _readDouble(
        map,
        map.containsKey('monsterDropChance')
            ? 'monsterDropChance'
            : 'healthPackDropChance',
        fallback.monsterDropChance,
        min: 0.0,
        max: 1.0,
      ),
      healDropSharePercent: _readDouble(
        map,
        'healDropSharePercent',
        fallback.healDropSharePercent,
        min: 0.0,
        max: 100.0,
      ),
      healthPackHealPercent: _readDouble(
        map,
        'healthPackHealPercent',
        fallback.healthPackHealPercent,
        min: 1.0,
        max: 100.0,
      ),
      energyPackRestorePercent: _readDouble(
        map,
        'energyPackRestorePercent',
        fallback.energyPackRestorePercent,
        min: 1.0,
        max: 100.0,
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

enum AbilitySetType {
  fire('Fire', 'F1', 'Pyromancer set (Chakram, Spirit, Ensnare, Shield)'),
  sonic(
    'Sonic',
    'F2',
    'Redline speedster set (Sonic Dash, Clap, Kinetic Armor, Overcharge)',
  );

  const AbilitySetType(this.label, this.keyLabel, this.summary);
  final String label;
  final String keyLabel;
  final String summary;
}

enum AbilitySlot {
  fireChakram('Fire Chakram', 'U', 'Boomerang ring • Press U to hover/return'),
  fireSpirit('Fire Spirit', 'I', 'Send spirit • Press I to teleport'),
  fireEnsnare('Fire Ensnare', 'O', 'Roots + slows enemies in fire chains'),
  fireShield('Fire Shield', 'P', 'Fire aura + 300 barrier');

  const AbilitySlot(this.label, this.keyLabel, this.summary);
  final String label;
  final String keyLabel;
  final String summary;

  String labelForSet(AbilitySetType set) {
    if (set == AbilitySetType.fire) return label;
    switch (this) {
      case AbilitySlot.fireChakram:
        return 'Sonic Dash';
      case AbilitySlot.fireSpirit:
        return 'Sonic Clap';
      case AbilitySlot.fireEnsnare:
        return 'Kinetic Armor';
      case AbilitySlot.fireShield:
        return 'Overcharge';
    }
  }
}

class FireShieldConfig {
  const FireShieldConfig({
    this.energyCost = 40.0,
    this.damagePerSecond = 5.0,
    this.absorbDamage = 200.0,
    this.durationSeconds = 20.0,
    this.radiusSwordRangeMultiplier = 1.0,
  });

  final double energyCost;
  final double damagePerSecond;
  final double absorbDamage;
  final double durationSeconds;
  final double radiusSwordRangeMultiplier;

  FireShieldConfig copyWith({
    double? energyCost,
    double? damagePerSecond,
    double? absorbDamage,
    double? durationSeconds,
    double? radiusSwordRangeMultiplier,
  }) {
    return FireShieldConfig(
      energyCost: _clampMin(energyCost ?? this.energyCost, 0.0),
      damagePerSecond: _clampMin(damagePerSecond ?? this.damagePerSecond, 0.0),
      absorbDamage: _clampMin(absorbDamage ?? this.absorbDamage, 1.0),
      durationSeconds: _clampMin(durationSeconds ?? this.durationSeconds, 0.5),
      radiusSwordRangeMultiplier:
          (radiusSwordRangeMultiplier ?? this.radiusSwordRangeMultiplier)
              .clamp(0.3, 3.0),
    );
  }

  factory FireShieldConfig.fromMap(
    Map<dynamic, dynamic>? map,
    FireShieldConfig fallback,
  ) {
    if (map == null) return fallback;
    return FireShieldConfig(
      energyCost: _readDouble(map, 'energyCost', fallback.energyCost, min: 0.0),
      damagePerSecond: _readDouble(
        map,
        'damagePerSecond',
        fallback.damagePerSecond,
        min: 0.0,
      ),
      absorbDamage: _readDouble(
        map,
        'absorbDamage',
        fallback.absorbDamage,
        min: 1.0,
      ),
      durationSeconds: _readDouble(
        map,
        'durationSeconds',
        fallback.durationSeconds,
        min: 0.5,
      ),
      radiusSwordRangeMultiplier: _readDouble(
        map,
        'radiusSwordRangeMultiplier',
        fallback.radiusSwordRangeMultiplier,
        min: 0.3,
        max: 3.0,
      ),
    );
  }
}

class FireChakramConfig {
  const FireChakramConfig({
    this.energyCost = 5.0,
    this.damageMaxHpPercentPerSecond = 5.0,
    this.ensnaredDamageMaxHpPercentPerSecond = 10.0,
    this.speedRunMultiplier = 2.0,
    this.maxDistanceScreenFraction = 1.0,
    this.hoverDurationSeconds = 5.0,
    this.radiusHeroMultiplier = 2.0,
  });

  final double energyCost;
  final double damageMaxHpPercentPerSecond;
  final double ensnaredDamageMaxHpPercentPerSecond;
  final double speedRunMultiplier;
  final double maxDistanceScreenFraction;
  final double hoverDurationSeconds;
  final double radiusHeroMultiplier;

  FireChakramConfig copyWith({
    double? energyCost,
    double? damageMaxHpPercentPerSecond,
    double? ensnaredDamageMaxHpPercentPerSecond,
    double? speedRunMultiplier,
    double? maxDistanceScreenFraction,
    double? hoverDurationSeconds,
    double? radiusHeroMultiplier,
  }) {
    return FireChakramConfig(
      energyCost: _clampMin(energyCost ?? this.energyCost, 0.0),
      damageMaxHpPercentPerSecond:
          (damageMaxHpPercentPerSecond ?? this.damageMaxHpPercentPerSecond)
              .clamp(0.0, 100.0),
      ensnaredDamageMaxHpPercentPerSecond:
          (ensnaredDamageMaxHpPercentPerSecond ??
                  this.ensnaredDamageMaxHpPercentPerSecond)
              .clamp(0.0, 100.0),
      speedRunMultiplier: (speedRunMultiplier ?? this.speedRunMultiplier)
          .clamp(0.5, 5.0),
      maxDistanceScreenFraction:
          (maxDistanceScreenFraction ?? this.maxDistanceScreenFraction)
              .clamp(0.2, 3.0),
      hoverDurationSeconds:
          _clampMin(hoverDurationSeconds ?? this.hoverDurationSeconds, 0.5),
      radiusHeroMultiplier: (radiusHeroMultiplier ?? this.radiusHeroMultiplier)
          .clamp(0.5, 5.0),
    );
  }

  factory FireChakramConfig.fromMap(
    Map<dynamic, dynamic>? map,
    FireChakramConfig fallback,
  ) {
    if (map == null) return fallback;
    return FireChakramConfig(
      energyCost: _readDouble(map, 'energyCost', fallback.energyCost, min: 0.0),
      damageMaxHpPercentPerSecond: _readDouble(
        map,
        'damageMaxHpPercentPerSecond',
        fallback.damageMaxHpPercentPerSecond,
        min: 0.0,
        max: 100.0,
      ),
      ensnaredDamageMaxHpPercentPerSecond: _readDouble(
        map,
        'ensnaredDamageMaxHpPercentPerSecond',
        fallback.ensnaredDamageMaxHpPercentPerSecond,
        min: 0.0,
        max: 100.0,
      ),
      speedRunMultiplier: _readDouble(
        map,
        'speedRunMultiplier',
        fallback.speedRunMultiplier,
        min: 0.5,
        max: 5.0,
      ),
      maxDistanceScreenFraction: _readDouble(
        map,
        'maxDistanceScreenFraction',
        fallback.maxDistanceScreenFraction,
        min: 0.2,
        max: 3.0,
      ),
      hoverDurationSeconds: _readDouble(
        map,
        'hoverDurationSeconds',
        fallback.hoverDurationSeconds,
        min: 0.5,
      ),
      radiusHeroMultiplier: _readDouble(
        map,
        'radiusHeroMultiplier',
        fallback.radiusHeroMultiplier,
        min: 0.5,
        max: 5.0,
      ),
    );
  }
}

class FireChainConfig {
  const FireChainConfig({
    this.energyCost = 10.0,
    this.damagePerSecond = 10.0,
    this.durationSeconds = 2.0,
    this.attackSpeedSlowPercent = 50.0,
    this.radiusSwordRangeMultiplier = 1.0,
  });

  final double energyCost;
  final double damagePerSecond;
  final double durationSeconds;
  final double attackSpeedSlowPercent;
  final double radiusSwordRangeMultiplier;

  double get attackSpeedMultiplier =>
      (1.0 - (attackSpeedSlowPercent / 100.0)).clamp(0.1, 1.0);

  FireChainConfig copyWith({
    double? energyCost,
    double? damagePerSecond,
    double? durationSeconds,
    double? attackSpeedSlowPercent,
    double? radiusSwordRangeMultiplier,
  }) {
    return FireChainConfig(
      energyCost: _clampMin(energyCost ?? this.energyCost, 0.0),
      damagePerSecond: _clampMin(damagePerSecond ?? this.damagePerSecond, 0.0),
      durationSeconds: _clampMin(durationSeconds ?? this.durationSeconds, 0.2),
      attackSpeedSlowPercent:
          (attackSpeedSlowPercent ?? this.attackSpeedSlowPercent)
              .clamp(0.0, 90.0),
      radiusSwordRangeMultiplier:
          (radiusSwordRangeMultiplier ?? this.radiusSwordRangeMultiplier)
              .clamp(0.3, 3.0),
    );
  }

  factory FireChainConfig.fromMap(
    Map<dynamic, dynamic>? map,
    FireChainConfig fallback,
  ) {
    if (map == null) return fallback;
    return FireChainConfig(
      energyCost: _readDouble(map, 'energyCost', fallback.energyCost, min: 0.0),
      damagePerSecond: _readDouble(
        map,
        'damagePerSecond',
        fallback.damagePerSecond,
        min: 0.0,
      ),
      durationSeconds: _readDouble(
        map,
        'durationSeconds',
        fallback.durationSeconds,
        min: 0.2,
      ),
      attackSpeedSlowPercent: _readDouble(
        map,
        'attackSpeedSlowPercent',
        fallback.attackSpeedSlowPercent,
        min: 0.0,
        max: 90.0,
      ),
      radiusSwordRangeMultiplier: _readDouble(
        map,
        'radiusSwordRangeMultiplier',
        fallback.radiusSwordRangeMultiplier,
        min: 0.3,
        max: 3.0,
      ),
    );
  }
}

class FireSpiritConfig {
  const FireSpiritConfig({
    this.energyCost = 5.0,
    this.damagePerSecond = 10.0,
    this.speedRunMultiplier = 1.0,
    this.maxDistanceScreenFraction = 0.5,
    this.radiusHeroMultiplier = 1.35,
  });

  final double energyCost;
  final double damagePerSecond;
  final double speedRunMultiplier;
  final double maxDistanceScreenFraction;
  final double radiusHeroMultiplier;

  FireSpiritConfig copyWith({
    double? energyCost,
    double? damagePerSecond,
    double? speedRunMultiplier,
    double? maxDistanceScreenFraction,
    double? radiusHeroMultiplier,
  }) {
    return FireSpiritConfig(
      energyCost: _clampMin(energyCost ?? this.energyCost, 0.0),
      damagePerSecond: _clampMin(damagePerSecond ?? this.damagePerSecond, 0.0),
      speedRunMultiplier: (speedRunMultiplier ?? this.speedRunMultiplier)
          .clamp(0.3, 4.0),
      maxDistanceScreenFraction:
          (maxDistanceScreenFraction ?? this.maxDistanceScreenFraction)
              .clamp(0.15, 2.0),
      radiusHeroMultiplier: (radiusHeroMultiplier ?? this.radiusHeroMultiplier)
          .clamp(0.5, 4.0),
    );
  }

  factory FireSpiritConfig.fromMap(
    Map<dynamic, dynamic>? map,
    FireSpiritConfig fallback,
  ) {
    if (map == null) return fallback;
    return FireSpiritConfig(
      energyCost: _readDouble(map, 'energyCost', fallback.energyCost, min: 0.0),
      damagePerSecond: _readDouble(
        map,
        'damagePerSecond',
        fallback.damagePerSecond,
        min: 0.0,
      ),
      speedRunMultiplier: _readDouble(
        map,
        'speedRunMultiplier',
        fallback.speedRunMultiplier,
        min: 0.3,
        max: 4.0,
      ),
      maxDistanceScreenFraction: _readDouble(
        map,
        'maxDistanceScreenFraction',
        fallback.maxDistanceScreenFraction,
        min: 0.15,
        max: 2.0,
      ),
      radiusHeroMultiplier: _readDouble(
        map,
        'radiusHeroMultiplier',
        fallback.radiusHeroMultiplier,
        min: 0.5,
        max: 4.0,
      ),
    );
  }
}

class UltraSonicDashConfig {
  const UltraSonicDashConfig({
    this.energyCost = 5.0,
    this.redEnergyGain = 3.0,
    this.dashDistanceMultiplier = 1.5,
    this.dashSpeedMultiplier = 1.497,
    this.holdRunSpeedMultiplier = 3.33,
    this.holdEnergyCostPerSecond = 1.001,
    this.holdTurnRateDegreesPerSecond = 270.0,
    this.bumpKnockbackDistance = 140.0,
    this.bumpCooldownSeconds = 0.35,
  });

  final double energyCost;
  final double redEnergyGain;
  final double dashDistanceMultiplier;
  final double dashSpeedMultiplier;
  final double holdRunSpeedMultiplier;
  final double holdEnergyCostPerSecond;
  final double holdTurnRateDegreesPerSecond;
  final double bumpKnockbackDistance;
  final double bumpCooldownSeconds;

  UltraSonicDashConfig copyWith({
    double? energyCost,
    double? redEnergyGain,
    double? dashDistanceMultiplier,
    double? dashSpeedMultiplier,
    double? holdRunSpeedMultiplier,
    double? holdEnergyCostPerSecond,
    double? holdTurnRateDegreesPerSecond,
    double? bumpKnockbackDistance,
    double? bumpCooldownSeconds,
  }) {
    return UltraSonicDashConfig(
      energyCost: _clampMin(energyCost ?? this.energyCost, 0.0),
      redEnergyGain: _clampMin(redEnergyGain ?? this.redEnergyGain, 0.0),
      dashDistanceMultiplier:
          (dashDistanceMultiplier ?? this.dashDistanceMultiplier)
              .clamp(0.5, 5.0),
      dashSpeedMultiplier: (dashSpeedMultiplier ?? this.dashSpeedMultiplier)
          .clamp(0.5, 12.0),
      holdRunSpeedMultiplier:
          (holdRunSpeedMultiplier ?? this.holdRunSpeedMultiplier)
              .clamp(1.0, 6.0),
      holdEnergyCostPerSecond: _clampMin(
        holdEnergyCostPerSecond ?? this.holdEnergyCostPerSecond,
        0.0,
      ),
      holdTurnRateDegreesPerSecond:
          (holdTurnRateDegreesPerSecond ?? this.holdTurnRateDegreesPerSecond)
              .clamp(30.0, 360.0),
      bumpKnockbackDistance: _clampMin(
        bumpKnockbackDistance ?? this.bumpKnockbackDistance,
        0.0,
      ),
      bumpCooldownSeconds:
          (bumpCooldownSeconds ?? this.bumpCooldownSeconds).clamp(0.05, 2.0),
    );
  }

  factory UltraSonicDashConfig.fromMap(
    Map<dynamic, dynamic>? map,
    UltraSonicDashConfig fallback,
  ) {
    if (map == null) return fallback;
    return UltraSonicDashConfig(
      energyCost: _readDouble(map, 'energyCost', fallback.energyCost, min: 0.0),
      redEnergyGain: _readDouble(
        map,
        'redEnergyGain',
        fallback.redEnergyGain,
        min: 0.0,
      ),
      dashDistanceMultiplier: _readDouble(
        map,
        'dashDistanceMultiplier',
        fallback.dashDistanceMultiplier,
        min: 0.5,
        max: 5.0,
      ),
      dashSpeedMultiplier: _readDouble(
        map,
        'dashSpeedMultiplier',
        fallback.dashSpeedMultiplier,
        min: 0.5,
        max: 12.0,
      ),
      holdRunSpeedMultiplier: _readDouble(
        map,
        'holdRunSpeedMultiplier',
        fallback.holdRunSpeedMultiplier,
        min: 1.0,
        max: 6.0,
      ),
      holdEnergyCostPerSecond: _readDouble(
        map,
        'holdEnergyCostPerSecond',
        fallback.holdEnergyCostPerSecond,
        min: 0.0,
      ),
      holdTurnRateDegreesPerSecond: _readDouble(
        map,
        'holdTurnRateDegreesPerSecond',
        fallback.holdTurnRateDegreesPerSecond,
        min: 30.0,
        max: 360.0,
      ),
      bumpKnockbackDistance: _readDouble(
        map,
        'bumpKnockbackDistance',
        fallback.bumpKnockbackDistance,
        min: 0.0,
      ),
      bumpCooldownSeconds: _readDouble(
        map,
        'bumpCooldownSeconds',
        fallback.bumpCooldownSeconds,
        min: 0.05,
        max: 2.0,
      ),
    );
  }
}

class UltraSonicClapConfig {
  const UltraSonicClapConfig({
    this.energyCost = 10.0,
    this.redEnergyGain = 4.0,
    this.durationSeconds = 4.0,
    this.damageTakenBonusPercent = 31.0,
    this.radiusSpearRangeMultiplier = 1.0,
  });

  final double energyCost;
  final double redEnergyGain;
  final double durationSeconds;
  final double damageTakenBonusPercent;
  final double radiusSpearRangeMultiplier;

  double get damageTakenMultiplier => 1.0 + (damageTakenBonusPercent / 100.0);

  UltraSonicClapConfig copyWith({
    double? energyCost,
    double? redEnergyGain,
    double? durationSeconds,
    double? damageTakenBonusPercent,
    double? radiusSpearRangeMultiplier,
  }) {
    return UltraSonicClapConfig(
      energyCost: _clampMin(energyCost ?? this.energyCost, 0.0),
      redEnergyGain: _clampMin(redEnergyGain ?? this.redEnergyGain, 0.0),
      durationSeconds: _clampMin(durationSeconds ?? this.durationSeconds, 0.2),
      damageTakenBonusPercent:
          (damageTakenBonusPercent ?? this.damageTakenBonusPercent)
              .clamp(0.0, 300.0),
      radiusSpearRangeMultiplier:
          (radiusSpearRangeMultiplier ?? this.radiusSpearRangeMultiplier)
              .clamp(0.3, 3.0),
    );
  }

  factory UltraSonicClapConfig.fromMap(
    Map<dynamic, dynamic>? map,
    UltraSonicClapConfig fallback,
  ) {
    if (map == null) return fallback;
    return UltraSonicClapConfig(
      energyCost: _readDouble(map, 'energyCost', fallback.energyCost, min: 0.0),
      redEnergyGain: _readDouble(
        map,
        'redEnergyGain',
        fallback.redEnergyGain,
        min: 0.0,
      ),
      durationSeconds: _readDouble(
        map,
        'durationSeconds',
        fallback.durationSeconds,
        min: 0.2,
      ),
      damageTakenBonusPercent: _readDouble(
        map,
        'damageTakenBonusPercent',
        fallback.damageTakenBonusPercent,
        min: 0.0,
        max: 300.0,
      ),
      radiusSpearRangeMultiplier: _readDouble(
        map,
        'radiusSpearRangeMultiplier',
        fallback.radiusSpearRangeMultiplier,
        min: 0.3,
        max: 3.0,
      ),
    );
  }
}

class KineticArmorConfig {
  const KineticArmorConfig({
    this.energyCost = 20.0,
    this.durationSeconds = 20.0,
    this.redEnergyOnHit = 1.0,
    this.redEnergyOnDashBump = 1.5,
    this.maxDamageReductionPercent = 95.0,
  });

  final double energyCost;
  final double durationSeconds;
  final double redEnergyOnHit;
  final double redEnergyOnDashBump;
  final double maxDamageReductionPercent;

  KineticArmorConfig copyWith({
    double? energyCost,
    double? durationSeconds,
    double? redEnergyOnHit,
    double? redEnergyOnDashBump,
    double? maxDamageReductionPercent,
  }) {
    return KineticArmorConfig(
      energyCost: _clampMin(energyCost ?? this.energyCost, 0.0),
      durationSeconds: _clampMin(durationSeconds ?? this.durationSeconds, 0.5),
      redEnergyOnHit: _clampMin(redEnergyOnHit ?? this.redEnergyOnHit, 0.0),
      redEnergyOnDashBump: _clampMin(
        redEnergyOnDashBump ?? this.redEnergyOnDashBump,
        0.0,
      ),
      maxDamageReductionPercent:
          (maxDamageReductionPercent ?? this.maxDamageReductionPercent)
              .clamp(0.0, 95.0),
    );
  }

  factory KineticArmorConfig.fromMap(
    Map<dynamic, dynamic>? map,
    KineticArmorConfig fallback,
  ) {
    if (map == null) return fallback;
    return KineticArmorConfig(
      energyCost: _readDouble(map, 'energyCost', fallback.energyCost, min: 0.0),
      durationSeconds: _readDouble(
        map,
        'durationSeconds',
        fallback.durationSeconds,
        min: 0.5,
      ),
      redEnergyOnHit: _readDouble(
        map,
        'redEnergyOnHit',
        fallback.redEnergyOnHit,
        min: 0.0,
      ),
      redEnergyOnDashBump: _readDouble(
        map,
        'redEnergyOnDashBump',
        fallback.redEnergyOnDashBump,
        min: 0.0,
      ),
      maxDamageReductionPercent: _readDouble(
        map,
        'maxDamageReductionPercent',
        fallback.maxDamageReductionPercent,
        min: 0.0,
        max: 95.0,
      ),
    );
  }
}

class OverchargeConfig {
  const OverchargeConfig({
    this.energyCost = 30.0,
    this.minRedEnergyRequired = 95.0,
    this.durationSeconds = 30.0,
    this.moveSpeedBonusPercent = 50.0,
    this.attackSpeedBonusPercent = 50.0,
  });

  final double energyCost;
  final double minRedEnergyRequired;
  final double durationSeconds;
  final double moveSpeedBonusPercent;
  final double attackSpeedBonusPercent;

  double get moveSpeedMultiplier => 1.0 + (moveSpeedBonusPercent / 100.0);
  double get attackSpeedMultiplier => 1.0 + (attackSpeedBonusPercent / 100.0);

  OverchargeConfig copyWith({
    double? energyCost,
    double? minRedEnergyRequired,
    double? durationSeconds,
    double? moveSpeedBonusPercent,
    double? attackSpeedBonusPercent,
  }) {
    return OverchargeConfig(
      energyCost: _clampMin(energyCost ?? this.energyCost, 0.0),
      minRedEnergyRequired:
          (minRedEnergyRequired ?? this.minRedEnergyRequired).clamp(0.0, 100.0),
      durationSeconds: _clampMin(durationSeconds ?? this.durationSeconds, 1.0),
      moveSpeedBonusPercent:
          (moveSpeedBonusPercent ?? this.moveSpeedBonusPercent)
              .clamp(0.0, 300.0),
      attackSpeedBonusPercent:
          (attackSpeedBonusPercent ?? this.attackSpeedBonusPercent)
              .clamp(0.0, 300.0),
    );
  }

  factory OverchargeConfig.fromMap(
    Map<dynamic, dynamic>? map,
    OverchargeConfig fallback,
  ) {
    if (map == null) return fallback;
    return OverchargeConfig(
      energyCost: _readDouble(map, 'energyCost', fallback.energyCost, min: 0.0),
      minRedEnergyRequired: _readDouble(
        map,
        'minRedEnergyRequired',
        fallback.minRedEnergyRequired,
        min: 0.0,
        max: 100.0,
      ),
      durationSeconds: _readDouble(
        map,
        'durationSeconds',
        fallback.durationSeconds,
        min: 1.0,
      ),
      moveSpeedBonusPercent: _readDouble(
        map,
        'moveSpeedBonusPercent',
        fallback.moveSpeedBonusPercent,
        min: 0.0,
        max: 300.0,
      ),
      attackSpeedBonusPercent: _readDouble(
        map,
        'attackSpeedBonusPercent',
        fallback.attackSpeedBonusPercent,
        min: 0.0,
        max: 300.0,
      ),
    );
  }
}

class SonicAbilitiesConfig {
  const SonicAbilitiesConfig({
    this.maxRedEnergy = 100.0,
    this.redEnergyDecayPerSecond = 0.048,
    this.ultraSonicDash = const UltraSonicDashConfig(),
    this.ultraSonicClap = const UltraSonicClapConfig(),
    this.kineticArmor = const KineticArmorConfig(),
    this.overcharge = const OverchargeConfig(),
  });

  final double maxRedEnergy;
  final double redEnergyDecayPerSecond;
  final UltraSonicDashConfig ultraSonicDash;
  final UltraSonicClapConfig ultraSonicClap;
  final KineticArmorConfig kineticArmor;
  final OverchargeConfig overcharge;

  SonicAbilitiesConfig copyWith({
    double? maxRedEnergy,
    double? redEnergyDecayPerSecond,
    UltraSonicDashConfig? ultraSonicDash,
    UltraSonicClapConfig? ultraSonicClap,
    KineticArmorConfig? kineticArmor,
    OverchargeConfig? overcharge,
  }) {
    return SonicAbilitiesConfig(
      maxRedEnergy: _clampMin(maxRedEnergy ?? this.maxRedEnergy, 10.0),
      redEnergyDecayPerSecond: _clampMin(
        redEnergyDecayPerSecond ?? this.redEnergyDecayPerSecond,
        0.0,
      ),
      ultraSonicDash: ultraSonicDash ?? this.ultraSonicDash,
      ultraSonicClap: ultraSonicClap ?? this.ultraSonicClap,
      kineticArmor: kineticArmor ?? this.kineticArmor,
      overcharge: overcharge ?? this.overcharge,
    );
  }

  factory SonicAbilitiesConfig.fromMap(
    Map<dynamic, dynamic>? map,
    SonicAbilitiesConfig fallback,
  ) {
    if (map == null) return fallback;
    return SonicAbilitiesConfig(
      maxRedEnergy: _readDouble(
        map,
        'maxRedEnergy',
        fallback.maxRedEnergy,
        min: 10.0,
      ),
      redEnergyDecayPerSecond: _readDouble(
        map,
        'redEnergyDecayPerSecond',
        fallback.redEnergyDecayPerSecond,
        min: 0.0,
      ),
      ultraSonicDash: UltraSonicDashConfig.fromMap(
        _asMap(map['ultraSonicDash']),
        fallback.ultraSonicDash,
      ),
      ultraSonicClap: UltraSonicClapConfig.fromMap(
        _asMap(map['ultraSonicClap']),
        fallback.ultraSonicClap,
      ),
      kineticArmor: KineticArmorConfig.fromMap(
        _asMap(map['kineticArmor']),
        fallback.kineticArmor,
      ),
      overcharge: OverchargeConfig.fromMap(
        _asMap(map['overcharge']),
        fallback.overcharge,
      ),
    );
  }
}

class AbilitiesConfig {
  const AbilitiesConfig({
    this.maxEnergy = 100.0,
    this.energyRegenPerSecond = 1.5,
    this.energyOnKill = 5.0,
    this.fireShield = const FireShieldConfig(),
    this.fireChakram = const FireChakramConfig(),
    this.fireChain = const FireChainConfig(),
    this.fireSpirit = const FireSpiritConfig(),
    this.sonicSet = const SonicAbilitiesConfig(),
  });

  final double maxEnergy;
  final double energyRegenPerSecond;
  final double energyOnKill;
  final FireShieldConfig fireShield;
  final FireChakramConfig fireChakram;
  final FireChainConfig fireChain;
  final FireSpiritConfig fireSpirit;
  final SonicAbilitiesConfig sonicSet;

  AbilitiesConfig copyWith({
    double? maxEnergy,
    double? energyRegenPerSecond,
    double? energyOnKill,
    FireShieldConfig? fireShield,
    FireChakramConfig? fireChakram,
    FireChainConfig? fireChain,
    FireSpiritConfig? fireSpirit,
    SonicAbilitiesConfig? sonicSet,
  }) {
    return AbilitiesConfig(
      maxEnergy: _clampMin(maxEnergy ?? this.maxEnergy, 10.0),
      energyRegenPerSecond: _clampMin(
        energyRegenPerSecond ?? this.energyRegenPerSecond,
        0.0,
      ),
      energyOnKill: _clampMin(energyOnKill ?? this.energyOnKill, 0.0),
      fireShield: fireShield ?? this.fireShield,
      fireChakram: fireChakram ?? this.fireChakram,
      fireChain: fireChain ?? this.fireChain,
      fireSpirit: fireSpirit ?? this.fireSpirit,
      sonicSet: sonicSet ?? this.sonicSet,
    );
  }

  factory AbilitiesConfig.fromMap(
    Map<dynamic, dynamic>? map,
    AbilitiesConfig fallback,
  ) {
    if (map == null) return fallback;
    return AbilitiesConfig(
      maxEnergy: _readDouble(map, 'maxEnergy', fallback.maxEnergy, min: 10.0),
      energyRegenPerSecond: _readDouble(
        map,
        'energyRegenPerSecond',
        fallback.energyRegenPerSecond,
        min: 0.0,
      ),
      energyOnKill: _readDouble(
        map,
        'energyOnKill',
        fallback.energyOnKill,
        min: 0.0,
      ),
      fireShield: FireShieldConfig.fromMap(
        _asMap(map['fireShield']),
        fallback.fireShield,
      ),
      fireChakram: FireChakramConfig.fromMap(
        _asMap(map['fireChakram']),
        fallback.fireChakram,
      ),
      fireChain: FireChainConfig.fromMap(
        _asMap(map['fireChain']),
        fallback.fireChain,
      ),
      fireSpirit: FireSpiritConfig.fromMap(
        _asMap(map['fireSpirit']),
        fallback.fireSpirit,
      ),
      sonicSet: SonicAbilitiesConfig.fromMap(
        _asMap(map['sonicSet']),
        fallback.sonicSet,
      ),
    );
  }
}

class MovementConfig {
  const MovementConfig({
    this.sprintThresholdMultiplier = 1.333,
    this.sprintRampSeconds = 1.5,
    this.heroMass = 100.0,
    this.heroForce = 2000.0,
    this.frictionCoefficient = 0.901,
    this.cheatAccelerationCoefficient = 0.049,
    this.linearExcessDragPerSecond = 0.053,
    this.turnCommitFullDegrees = 45.0,
    this.turnCommitRampExponent = 2.0,
    this.oppositeBrakeMultiplier = 1.2,
    this.noInputBrakeMultiplier = 1.0,
    this.maxSpeedRunMultiplier = 20.0,
    this.offTrackFrictionEnabled = false,
    this.offTrackDragPerSecond = 2.8,
    this.offTrackMaxSpeedRunMultiplier = 0.65,
  });

  /// Speed multiplier (relative to hero.runSpeed) where instant combat movement
  /// finishes ramping and engages full Newtonian circular-grip momentum physics.
  /// Default 1.333 (= 400 px/s at 300 px/s runSpeed).
  final double sprintThresholdMultiplier;

  /// Seconds of holding a forward direction (0° or 45° adjustments) to ramp
  /// linearly from 1.0x runSpeed up to [sprintThresholdMultiplier].
  final double sprintRampSeconds;

  final double heroMass;
  final double heroForce;
  final double frictionCoefficient;
  final double cheatAccelerationCoefficient;
  final double linearExcessDragPerSecond;
  final double turnCommitFullDegrees;
  final double turnCommitRampExponent;
  final double oppositeBrakeMultiplier;
  final double noInputBrakeMultiplier;
  final double maxSpeedRunMultiplier;
  final bool offTrackFrictionEnabled;
  final double offTrackDragPerSecond;
  final double offTrackMaxSpeedRunMultiplier;

  /// Linear propulsion acceleration from Newton's 2nd law (100 px = 1 meter).
  double get linearAccelerationPxPerSec2 =>
      (heroForce / (heroMass > 1.0 ? heroMass : 1.0)) * 100.0;

  MovementConfig copyWith({
    double? sprintThresholdMultiplier,
    double? sprintRampSeconds,
    double? heroMass,
    double? heroForce,
    double? frictionCoefficient,
    double? cheatAccelerationCoefficient,
    double? linearExcessDragPerSecond,
    double? turnCommitFullDegrees,
    double? turnCommitRampExponent,
    double? oppositeBrakeMultiplier,
    double? noInputBrakeMultiplier,
    double? maxSpeedRunMultiplier,
    bool? offTrackFrictionEnabled,
    double? offTrackDragPerSecond,
    double? offTrackMaxSpeedRunMultiplier,
  }) {
    return MovementConfig(
      sprintThresholdMultiplier:
          (sprintThresholdMultiplier ?? this.sprintThresholdMultiplier).clamp(
            1.0,
            2.5,
          ),
      sprintRampSeconds: (sprintRampSeconds ?? this.sprintRampSeconds).clamp(
        0.0,
        5.0,
      ),
      heroMass: (heroMass ?? this.heroMass).clamp(1.0, 1000.0),
      heroForce: (heroForce ?? this.heroForce).clamp(0.0, 100000.0),
      frictionCoefficient: (frictionCoefficient ?? this.frictionCoefficient)
          .clamp(0.0, 30.0),
      cheatAccelerationCoefficient:
          (cheatAccelerationCoefficient ?? this.cheatAccelerationCoefficient)
              .clamp(0.0, 20.0),
      linearExcessDragPerSecond:
          (linearExcessDragPerSecond ?? this.linearExcessDragPerSecond).clamp(
            0.0,
            20.0,
          ),
      turnCommitFullDegrees:
          (turnCommitFullDegrees ?? this.turnCommitFullDegrees).clamp(
            0.0,
            180.0,
          ),
      turnCommitRampExponent:
          (turnCommitRampExponent ?? this.turnCommitRampExponent).clamp(
            0.0,
            5.0,
          ),
      oppositeBrakeMultiplier:
          (oppositeBrakeMultiplier ?? this.oppositeBrakeMultiplier).clamp(
            0.0,
            20.0,
          ),
      noInputBrakeMultiplier:
          (noInputBrakeMultiplier ?? this.noInputBrakeMultiplier).clamp(
            0.0,
            20.0,
          ),
      maxSpeedRunMultiplier:
          (maxSpeedRunMultiplier ?? this.maxSpeedRunMultiplier).clamp(
            1.0,
            25.0,
          ),
      offTrackFrictionEnabled:
          offTrackFrictionEnabled ?? this.offTrackFrictionEnabled,
      offTrackDragPerSecond:
          (offTrackDragPerSecond ?? this.offTrackDragPerSecond).clamp(
            0.0,
            20.0,
          ),
      offTrackMaxSpeedRunMultiplier:
          (offTrackMaxSpeedRunMultiplier ?? this.offTrackMaxSpeedRunMultiplier)
              .clamp(0.1, 2.0),
    );
  }

  factory MovementConfig.fromMap(
    Map<dynamic, dynamic>? map,
    MovementConfig fallback,
  ) {
    if (map == null) return fallback;
    return MovementConfig(
      sprintThresholdMultiplier: _readDouble(
        map,
        'sprintThresholdMultiplier',
        fallback.sprintThresholdMultiplier,
        min: 1.0,
        max: 2.5,
      ),
      sprintRampSeconds: _readDouble(
        map,
        'sprintRampSeconds',
        fallback.sprintRampSeconds,
        min: 0.0,
        max: 5.0,
      ),
      heroMass: _readDouble(
        map,
        'heroMass',
        fallback.heroMass,
        min: 1.0,
        max: 1000.0,
      ),
      heroForce: _readDouble(
        map,
        'heroForce',
        fallback.heroForce,
        min: 0.0,
        max: 100000.0,
      ),
      frictionCoefficient: _readDouble(
        map,
        'frictionCoefficient',
        fallback.frictionCoefficient,
        min: 0.0,
        max: 30.0,
      ),
      cheatAccelerationCoefficient: _readDouble(
        map,
        'cheatAccelerationCoefficient',
        fallback.cheatAccelerationCoefficient,
        min: 0.0,
        max: 20.0,
      ),
      linearExcessDragPerSecond: _readDouble(
        map,
        'linearExcessDragPerSecond',
        fallback.linearExcessDragPerSecond,
        min: 0.0,
        max: 20.0,
      ),
      turnCommitFullDegrees: _readDouble(
        map,
        'turnCommitFullDegrees',
        fallback.turnCommitFullDegrees,
        min: 0.0,
        max: 180.0,
      ),
      turnCommitRampExponent: _readDouble(
        map,
        'turnCommitRampExponent',
        fallback.turnCommitRampExponent,
        min: 0.0,
        max: 5.0,
      ),
      oppositeBrakeMultiplier: _readDouble(
        map,
        'oppositeBrakeMultiplier',
        fallback.oppositeBrakeMultiplier,
        min: 0.0,
        max: 20.0,
      ),
      noInputBrakeMultiplier: _readDouble(
        map,
        'noInputBrakeMultiplier',
        fallback.noInputBrakeMultiplier,
        min: 0.0,
        max: 20.0,
      ),
      maxSpeedRunMultiplier: _readDouble(
        map,
        'maxSpeedRunMultiplier',
        fallback.maxSpeedRunMultiplier,
        min: 1.0,
        max: 25.0,
      ),
      offTrackFrictionEnabled: _readBool(
        map,
        'offTrackFrictionEnabled',
        fallback.offTrackFrictionEnabled,
      ),
      offTrackDragPerSecond: _readDouble(
        map,
        'offTrackDragPerSecond',
        fallback.offTrackDragPerSecond,
        min: 0.0,
        max: 20.0,
      ),
      offTrackMaxSpeedRunMultiplier: _readDouble(
        map,
        'offTrackMaxSpeedRunMultiplier',
        fallback.offTrackMaxSpeedRunMultiplier,
        min: 0.1,
        max: 2.0,
      ),
    );
  }
}

enum RaceTrackLayout {
  vertical20k(
    'vertical20k',
    '20k Vertical',
    '20,000 px vertical straightaway for W + A/D Quake 3 acceleration testing.',
  ),
  circuit(
    'circuit',
    'Circuit',
    'Technical non-circular loop with straight, sweeper, S-chicane & hairpin.',
  );

  const RaceTrackLayout(this.yamlKey, this.label, this.description);
  final String yamlKey;
  final String label;
  final String description;

  static RaceTrackLayout fromString(String? raw, RaceTrackLayout fallback) {
    if (raw == null) return fallback;
    final clean = raw.trim().toLowerCase();
    for (final v in RaceTrackLayout.values) {
      if (v.yamlKey.toLowerCase() == clean || v.name.toLowerCase() == clean) {
        return v;
      }
    }
    return fallback;
  }
}

class RaceTrackConfig {
  const RaceTrackConfig({
    this.layout = RaceTrackLayout.circuit,
    this.width = 4200.0,
    this.height = 2800.0,
    this.verticalTrackLength = 20000.0,
    this.trackHalfWidth = 140.0,
  });

  final RaceTrackLayout layout;
  final double width;
  final double height;
  final double verticalTrackLength;
  final double trackHalfWidth;

  RaceTrackConfig copyWith({
    RaceTrackLayout? layout,
    double? width,
    double? height,
    double? verticalTrackLength,
    double? trackHalfWidth,
  }) {
    return RaceTrackConfig(
      layout: layout ?? this.layout,
      width: _clampMin(width ?? this.width, 1800.0),
      height: _clampMin(height ?? this.height, 1200.0),
      verticalTrackLength: (verticalTrackLength ?? this.verticalTrackLength)
          .clamp(4000.0, 50000.0),
      trackHalfWidth: (trackHalfWidth ?? this.trackHalfWidth).clamp(65.0, 260.0),
    );
  }

  factory RaceTrackConfig.fromMap(
    Map<dynamic, dynamic>? map,
    RaceTrackConfig fallback,
  ) {
    if (map == null) return fallback;
    return RaceTrackConfig(
      layout: RaceTrackLayout.fromString(
        map['layout']?.toString(),
        fallback.layout,
      ),
      width: _readDouble(map, 'width', fallback.width, min: 1800.0),
      height: _readDouble(map, 'height', fallback.height, min: 1200.0),
      verticalTrackLength: _readDouble(
        map,
        'verticalTrackLength',
        fallback.verticalTrackLength,
        min: 4000.0,
        max: 50000.0,
      ),
      trackHalfWidth: _readDouble(
        map,
        'trackHalfWidth',
        fallback.trackHalfWidth,
        min: 65.0,
        max: 260.0,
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
    this.abilities = const AbilitiesConfig(),
    this.movement = const MovementConfig(),
    this.raceTrack = const RaceTrackConfig(),
  });

  final HeroConfig hero;
  final ComboConfig combo;
  final WeaponConfig sword;
  final WeaponConfig hammer;
  final WeaponConfig spear;
  final TrainingRoomConfig trainingRoom;
  final BattleRoomConfig battleRoom;
  final AbilitiesConfig abilities;
  final MovementConfig movement;
  final RaceTrackConfig raceTrack;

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
    AbilitiesConfig? abilities,
    MovementConfig? movement,
    RaceTrackConfig? raceTrack,
  }) {
    return GameConfig(
      hero: hero ?? this.hero,
      combo: combo ?? this.combo,
      sword: sword ?? this.sword,
      hammer: hammer ?? this.hammer,
      spear: spear ?? this.spear,
      trainingRoom: trainingRoom ?? this.trainingRoom,
      battleRoom: battleRoom ?? this.battleRoom,
      abilities: abilities ?? this.abilities,
      movement: movement ?? this.movement,
      raceTrack: raceTrack ?? this.raceTrack,
    );
  }

  static GameConfig defaults() {
    return const GameConfig(
      hero: HeroConfig(
        maxHp: 250.0,
        runSpeed: 300.0,
        dashDistance: 165.0,
        dashDuration: 0.20,
        hitboxRadius: 50.0,
        invulnerabilitySeconds: 0.35,
      ),
      combo: ComboConfig(
        speedIncreasePercent: 14.997,
        specialEveryNthHit: 3,
        allowEarlyComboBuffer: true,
        skipReturnOnCombo: true,
        cancelHitOnEarlyPress: false,
      ),
      sword: WeaponConfig(
        type: WeaponType.sword,
        range: 105.0,
        angleDegrees: 135.0,
        specialSpinRange: 120.0,
        specialDamageMultiplier: 1.35,
        lightAttack: AttackPhaseConfig(
          backSwing: 0.12,
          forwardSwing: 0.10,
          hit: 0.17,
          returnPhase: 0.14,
          damage: 26.0,
          dashDistance: 95.0,
        ),
        mediumAttack: AttackPhaseConfig(
          backSwing: 0.15,
          forwardSwing: 0.125,
          hit: 0.21,
          returnPhase: 0.175,
          damage: 33.0,
          dashDistance: 150.0,
        ),
        strongAttack: AttackPhaseConfig(
          backSwing: 0.18,
          forwardSwing: 0.15,
          hit: 0.255,
          returnPhase: 0.21,
          damage: 39.0,
          dashDistance: 215.0,
        ),
        combos: [
          WeaponComboMove(
            name: 'Execution Slash',
            sequence: [AttackKind.light, AttackKind.light, AttackKind.strong],
            description: 'Final Strong (L) deals 2.0x damage',
            damageMultiplier: 2.0,
          ),
          WeaponComboMove(
            name: 'Tempest Cleave',
            sequence: [
              AttackKind.light,
              AttackKind.medium,
              AttackKind.light,
              AttackKind.strong,
            ],
            description: '240° sweeping arc, 1.45x range, 1.5x DMG + knockback',
            damageMultiplier: 1.5,
            rangeMultiplier: 1.45,
            angleDegreesOverride: 240.0,
            knockbackDistance: 65.0,
          ),
          WeaponComboMove(
            name: 'Whirlwind Flurry',
            sequence: [
              AttackKind.strong,
              AttackKind.medium,
              AttackKind.light,
              AttackKind.light,
              AttackKind.light,
            ],
            description: 'Rapidly repeats final strike 3x in a row with 360° spin',
            damageMultiplier: 1.15,
            rangeMultiplier: 1.25,
            is360Spin: true,
            repeatCount: 3,
            repeatSpeedMultiplier: 2.1,
          ),
        ],
      ),
      hammer: WeaponConfig(
        type: WeaponType.hammer,
        range: 98.0,
        angleDegrees: 95.0,
        specialStunDurationSeconds: 1.8,
        specialStunRangeMultiplier: 1.25,
        specialDamageMultiplier: 1.4,
        lightAttack: AttackPhaseConfig(
          backSwing: 0.20,
          forwardSwing: 0.15,
          hit: 0.19,
          returnPhase: 0.22,
          damage: 38.0,
          dashDistance: 85.0,
        ),
        mediumAttack: AttackPhaseConfig(
          backSwing: 0.25,
          forwardSwing: 0.185,
          hit: 0.235,
          returnPhase: 0.275,
          damage: 48.0,
          dashDistance: 140.0,
        ),
        strongAttack: AttackPhaseConfig(
          backSwing: 0.30,
          forwardSwing: 0.225,
          hit: 0.285,
          returnPhase: 0.33,
          damage: 57.0,
          dashDistance: 195.0,
        ),
        combos: [
          WeaponComboMove(
            name: 'Skullcrusher',
            sequence: [
              AttackKind.medium,
              AttackKind.medium,
              AttackKind.strong,
            ],
            description: 'Final Strong (L) deals 2.1x DMG & stuns for 2.0s',
            damageMultiplier: 2.1,
            rangeMultiplier: 1.2,
            stunDurationSeconds: 2.0,
          ),
          WeaponComboMove(
            name: 'Tremor Quake',
            sequence: [
              AttackKind.light,
              AttackKind.medium,
              AttackKind.strong,
              AttackKind.medium,
            ],
            description: '360° ground quake, 1.5x range, 1.6x DMG, 2.2s stun',
            damageMultiplier: 1.6,
            rangeMultiplier: 1.5,
            is360Spin: true,
            stunDurationSeconds: 2.2,
            knockbackDistance: 80.0,
          ),
          WeaponComboMove(
            name: "Titan's Rampage",
            sequence: [
              AttackKind.strong,
              AttackKind.medium,
              AttackKind.light,
              AttackKind.medium,
              AttackKind.strong,
            ],
            description: 'Rapidly slams 2x in a row (1.75x DMG each, 2.5s stun)',
            damageMultiplier: 1.75,
            rangeMultiplier: 1.4,
            stunDurationSeconds: 2.5,
            knockbackDistance: 100.0,
            repeatCount: 2,
            repeatSpeedMultiplier: 1.85,
          ),
        ],
      ),
      spear: WeaponConfig(
        type: WeaponType.spear,
        range: 165.0,
        angleDegrees: 46.0,
        specialRangeMultiplier: 1.40,
        specialKnockbackDistance: 95.0,
        specialDamageMultiplier: 1.30,
        lightAttack: AttackPhaseConfig(
          backSwing: 0.11,
          forwardSwing: 0.09,
          hit: 0.16,
          returnPhase: 0.13,
          damage: 24.0,
          dashDistance: 110.0,
        ),
        mediumAttack: AttackPhaseConfig(
          backSwing: 0.135,
          forwardSwing: 0.11,
          hit: 0.20,
          returnPhase: 0.16,
          damage: 30.0,
          dashDistance: 175.0,
        ),
        strongAttack: AttackPhaseConfig(
          backSwing: 0.165,
          forwardSwing: 0.135,
          hit: 0.24,
          returnPhase: 0.195,
          damage: 36.0,
          dashDistance: 245.0,
        ),
        combos: [
          WeaponComboMove(
            name: 'Dragon Fang',
            sequence: [AttackKind.light, AttackKind.medium, AttackKind.strong],
            description: 'Final Strong (L) deals 2.0x DMG, 1.6x range & launches',
            damageMultiplier: 2.0,
            rangeMultiplier: 1.6,
            knockbackDistance: 120.0,
          ),
          WeaponComboMove(
            name: 'Impaling Surge',
            sequence: [
              AttackKind.medium,
              AttackKind.light,
              AttackKind.light,
              AttackKind.strong,
            ],
            description: '1.6x dash surge, 1.55x range, 1.7x DMG + 1.2s stun',
            damageMultiplier: 1.7,
            rangeMultiplier: 1.55,
            dashDistanceMultiplier: 1.6,
            knockbackDistance: 150.0,
            stunDurationSeconds: 1.2,
          ),
          WeaponComboMove(
            name: 'Phantom Barrage',
            sequence: [
              AttackKind.strong,
              AttackKind.light,
              AttackKind.light,
              AttackKind.light,
              AttackKind.medium,
            ],
            description: 'Rapidly thrusts 3x in a row (1.35x range, pushback)',
            damageMultiplier: 1.15,
            rangeMultiplier: 1.35,
            knockbackDistance: 50.0,
            repeatCount: 3,
            repeatSpeedMultiplier: 2.2,
          ),
        ],
      ),
      trainingRoom: TrainingRoomConfig(
        width: 1280.0,
        height: 820.0,
        dummyHp: 5000.0,
        dummyRegenDelaySeconds: 3.0,
      ),
      battleRoom: BattleRoomConfig(
        cameraSizeMultiplier: 2.0,
        spawnIntervalSeconds: 5.0,
        baseMonstersPerSpawn: 1,
        extraMonsterIntervalSeconds: 120.0,
        extraMonstersPerInterval: 1,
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
          moveSpeed: 115.0,
          attackRangeScreenFraction: 0.32,
          attackWindupSeconds: 0.50,
          attackCooldownSeconds: 1.65,
          projectileSpeed: 560.0,
          projectileRadius: 10.0,
          projectileMaxRangeScreenFraction: 0.36,
          retreatTriggerFraction: 0.45,
          retreatSpeedMultiplier: 1.25,
          retreatMaxSeconds: 1.20,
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
      abilities: AbilitiesConfig.fromMap(
        _asMap(parsed['abilities']),
        base.abilities,
      ),
      movement: MovementConfig.fromMap(
        _asMap(parsed['movement']),
        base.movement,
      ),
      raceTrack: RaceTrackConfig.fromMap(
        _asMap(parsed['raceTrack']),
        base.raceTrack,
      ),
    );
  }

  String toYamlString() {
    return '''# Diablo-Style 2D Combat Prototype Configuration
# Edit any values below and click "Apply YAML" to update live gameplay.

hero:
  maxHp: ${_fmt(hero.maxHp)}
  runSpeed: ${_fmt(hero.runSpeed)}
  dashDistance: ${_fmt(hero.dashDistance)}
  dashDuration: ${_fmt(hero.dashDuration)}
  walkDuringAttacks: ${hero.walkDuringAttacks}
  keepMomentumDuringAttacks: ${hero.keepMomentumDuringAttacks}
  allowDashAttacks: ${hero.allowDashAttacks}
  hitboxRadius: ${_fmt(hero.hitboxRadius)}
  invulnerabilitySeconds: ${_fmt(hero.invulnerabilitySeconds)}

movement:
  sprintThresholdMultiplier: ${_fmt(movement.sprintThresholdMultiplier)}
  sprintRampSeconds: ${_fmt(movement.sprintRampSeconds)}
  heroMass: ${_fmt(movement.heroMass)}
  heroForce: ${_fmt(movement.heroForce)}
  frictionCoefficient: ${_fmt(movement.frictionCoefficient)}
  cheatAccelerationCoefficient: ${_fmt(movement.cheatAccelerationCoefficient)}
  linearExcessDragPerSecond: ${_fmt(movement.linearExcessDragPerSecond)}
  turnCommitFullDegrees: ${_fmt(movement.turnCommitFullDegrees)}
  turnCommitRampExponent: ${_fmt(movement.turnCommitRampExponent)}
  oppositeBrakeMultiplier: ${_fmt(movement.oppositeBrakeMultiplier)}
  noInputBrakeMultiplier: ${_fmt(movement.noInputBrakeMultiplier)}
  maxSpeedRunMultiplier: ${_fmt(movement.maxSpeedRunMultiplier)}
  offTrackFrictionEnabled: ${movement.offTrackFrictionEnabled}
  offTrackDragPerSecond: ${_fmt(movement.offTrackDragPerSecond)}
  offTrackMaxSpeedRunMultiplier: ${_fmt(movement.offTrackMaxSpeedRunMultiplier)}

raceTrack:
  layout: ${raceTrack.layout.yamlKey}
  width: ${_fmt(raceTrack.width)}
  height: ${_fmt(raceTrack.height)}
  verticalTrackLength: ${_fmt(raceTrack.verticalTrackLength)}
  trackHalfWidth: ${_fmt(raceTrack.trackHalfWidth)}

combo:
  speedIncreasePercent: ${_fmt(combo.speedIncreasePercent)}
  specialEveryNthHit: ${combo.specialEveryNthHit}
  allowEarlyComboBuffer: ${combo.allowEarlyComboBuffer}
  skipReturnOnCombo: ${combo.skipReturnOnCombo}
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
  energyCircleRegenPerSecond: ${_fmt(trainingRoom.energyCircleRegenPerSecond)}
  energyCircleRadius: ${_fmt(trainingRoom.energyCircleRadius)}

battleRoom:
  cameraSizeMultiplier: ${_fmt(battleRoom.cameraSizeMultiplier)}
  spawnIntervalSeconds: ${_fmt(battleRoom.spawnIntervalSeconds)}
  baseMonstersPerSpawn: ${battleRoom.baseMonstersPerSpawn}
  extraMonsterIntervalSeconds: ${_fmt(battleRoom.extraMonsterIntervalSeconds)}
  extraMonstersPerInterval: ${battleRoom.extraMonstersPerInterval}
  maxActiveMonsters: ${battleRoom.maxActiveMonsters}
  monsterDropChance: ${_fmt(battleRoom.monsterDropChance)}
  healDropSharePercent: ${_fmt(battleRoom.healDropSharePercent)}
  healthPackHealPercent: ${_fmt(battleRoom.healthPackHealPercent)}
  energyPackRestorePercent: ${_fmt(battleRoom.energyPackRestorePercent)}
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
    projectileMaxRangeScreenFraction: ${_fmt(battleRoom.rangedMonster.projectileMaxRangeScreenFraction)}
    retreatTriggerFraction: ${_fmt(battleRoom.rangedMonster.retreatTriggerFraction)}
    retreatSpeedMultiplier: ${_fmt(battleRoom.rangedMonster.retreatSpeedMultiplier)}
    retreatMaxSeconds: ${_fmt(battleRoom.rangedMonster.retreatMaxSeconds)}

abilities:
  maxEnergy: ${_fmt(abilities.maxEnergy)}
  energyRegenPerSecond: ${_fmt(abilities.energyRegenPerSecond)}
  energyOnKill: ${_fmt(abilities.energyOnKill)}
  fireChakram:
    energyCost: ${_fmt(abilities.fireChakram.energyCost)}
    damageMaxHpPercentPerSecond: ${_fmt(abilities.fireChakram.damageMaxHpPercentPerSecond)}
    ensnaredDamageMaxHpPercentPerSecond: ${_fmt(abilities.fireChakram.ensnaredDamageMaxHpPercentPerSecond)}
    speedRunMultiplier: ${_fmt(abilities.fireChakram.speedRunMultiplier)}
    maxDistanceScreenFraction: ${_fmt(abilities.fireChakram.maxDistanceScreenFraction)}
    hoverDurationSeconds: ${_fmt(abilities.fireChakram.hoverDurationSeconds)}
    radiusHeroMultiplier: ${_fmt(abilities.fireChakram.radiusHeroMultiplier)}
  fireSpirit:
    energyCost: ${_fmt(abilities.fireSpirit.energyCost)}
    damagePerSecond: ${_fmt(abilities.fireSpirit.damagePerSecond)}
    speedRunMultiplier: ${_fmt(abilities.fireSpirit.speedRunMultiplier)}
    maxDistanceScreenFraction: ${_fmt(abilities.fireSpirit.maxDistanceScreenFraction)}
    radiusHeroMultiplier: ${_fmt(abilities.fireSpirit.radiusHeroMultiplier)}
  fireChain:
    energyCost: ${_fmt(abilities.fireChain.energyCost)}
    damagePerSecond: ${_fmt(abilities.fireChain.damagePerSecond)}
    durationSeconds: ${_fmt(abilities.fireChain.durationSeconds)}
    attackSpeedSlowPercent: ${_fmt(abilities.fireChain.attackSpeedSlowPercent)}
    radiusSwordRangeMultiplier: ${_fmt(abilities.fireChain.radiusSwordRangeMultiplier)}
  fireShield:
    energyCost: ${_fmt(abilities.fireShield.energyCost)}
    damagePerSecond: ${_fmt(abilities.fireShield.damagePerSecond)}
    absorbDamage: ${_fmt(abilities.fireShield.absorbDamage)}
    durationSeconds: ${_fmt(abilities.fireShield.durationSeconds)}
    radiusSwordRangeMultiplier: ${_fmt(abilities.fireShield.radiusSwordRangeMultiplier)}
  sonicSet:
    maxRedEnergy: ${_fmt(abilities.sonicSet.maxRedEnergy)}
    redEnergyDecayPerSecond: ${_fmt(abilities.sonicSet.redEnergyDecayPerSecond)}
    ultraSonicDash:
      energyCost: ${_fmt(abilities.sonicSet.ultraSonicDash.energyCost)}
      redEnergyGain: ${_fmt(abilities.sonicSet.ultraSonicDash.redEnergyGain)}
      dashDistanceMultiplier: ${_fmt(abilities.sonicSet.ultraSonicDash.dashDistanceMultiplier)}
      dashSpeedMultiplier: ${_fmt(abilities.sonicSet.ultraSonicDash.dashSpeedMultiplier)}
      holdRunSpeedMultiplier: ${_fmt(abilities.sonicSet.ultraSonicDash.holdRunSpeedMultiplier)}
      holdEnergyCostPerSecond: ${_fmt(abilities.sonicSet.ultraSonicDash.holdEnergyCostPerSecond)}
      holdTurnRateDegreesPerSecond: ${_fmt(abilities.sonicSet.ultraSonicDash.holdTurnRateDegreesPerSecond)}
      bumpKnockbackDistance: ${_fmt(abilities.sonicSet.ultraSonicDash.bumpKnockbackDistance)}
      bumpCooldownSeconds: ${_fmt(abilities.sonicSet.ultraSonicDash.bumpCooldownSeconds)}
    ultraSonicClap:
      energyCost: ${_fmt(abilities.sonicSet.ultraSonicClap.energyCost)}
      redEnergyGain: ${_fmt(abilities.sonicSet.ultraSonicClap.redEnergyGain)}
      durationSeconds: ${_fmt(abilities.sonicSet.ultraSonicClap.durationSeconds)}
      damageTakenBonusPercent: ${_fmt(abilities.sonicSet.ultraSonicClap.damageTakenBonusPercent)}
      radiusSpearRangeMultiplier: ${_fmt(abilities.sonicSet.ultraSonicClap.radiusSpearRangeMultiplier)}
    kineticArmor:
      energyCost: ${_fmt(abilities.sonicSet.kineticArmor.energyCost)}
      durationSeconds: ${_fmt(abilities.sonicSet.kineticArmor.durationSeconds)}
      redEnergyOnHit: ${_fmt(abilities.sonicSet.kineticArmor.redEnergyOnHit)}
      redEnergyOnDashBump: ${_fmt(abilities.sonicSet.kineticArmor.redEnergyOnDashBump)}
      maxDamageReductionPercent: ${_fmt(abilities.sonicSet.kineticArmor.maxDamageReductionPercent)}
    overcharge:
      energyCost: ${_fmt(abilities.sonicSet.overcharge.energyCost)}
      minRedEnergyRequired: ${_fmt(abilities.sonicSet.overcharge.minRedEnergyRequired)}
      durationSeconds: ${_fmt(abilities.sonicSet.overcharge.durationSeconds)}
      moveSpeedBonusPercent: ${_fmt(abilities.sonicSet.overcharge.moveSpeedBonusPercent)}
      attackSpeedBonusPercent: ${_fmt(abilities.sonicSet.overcharge.attackSpeedBonusPercent)}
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
