import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';

import '../../combat/combat_controller.dart';
import '../../config/game_config.dart';
import '../sprite_bank.dart';
import 'damage_target.dart';
import 'projectile_component.dart';
import 'room_arena.dart';
import 'vfx_components.dart';

enum MonsterArchetype { melee, ranged }

enum _MonsterState { chasing, retreating, windup, striking, cooldown }

class EnemyMonster extends CombatTarget {
  EnemyMonster({
    required this.archetype,
    required Vector2 spawnPos,
    required this.sprites,
    required this.arena,
    required this.visibleRectGetter,
    required this.configGetter,
    required this.cameraWidthGetter,
    required this.heroPosGetter,
    required this.heroRadiusGetter,
    required this.siblingsGetter,
    required this.onDamageHero,
    required this.onKilled,
    required this.hpMultiplier,
    required this.damageMultiplier,
    required this.speedMultiplier,
    required this.tierNumber,
  }) : super(
         position: spawnPos.clone(),
         bodyRadius: archetype == MonsterArchetype.melee ? 18.0 : 17.0,
       ) {
    _maxHp = _computeBaseMaxHp() * hpMultiplier;
    _hp = _maxHp;
    priority = position.y.round();
  }

  static const double _strikeDurationSeconds = 0.28;
  static const double _hitReactDurationSeconds = 0.24;
  static const double _deathAnimDurationSeconds = 0.80;
  static const double _deathCorpseHoldSeconds = 0.45;
  static const int _goblinFrameCount = 12;

  // Scaled to ~115 cm relative to the 190 cm Knight (~70.5 px tall -> ~42.6 px goblins)
  static const double _meleeGoblinDrawSize = 78.0;
  static const double _throwerGoblinDrawSize = 85.0;

  final MonsterArchetype archetype;
  final SpriteBank sprites;
  final RoomArena arena;
  final ui.Rect Function() visibleRectGetter;
  final GameConfig Function() configGetter;
  final double Function() cameraWidthGetter;
  final Vector2 Function() heroPosGetter;
  final double Function() heroRadiusGetter;
  final Iterable<EnemyMonster> Function() siblingsGetter;
  final void Function(double damage) onDamageHero;
  final void Function(EnemyMonster monster) onKilled;

  final double hpMultiplier;
  final double damageMultiplier;
  final double speedMultiplier;
  final int tierNumber;

  late double _maxHp;
  late double _hp;
  bool _dead = false;
  bool _playingDeathAnim = false;
  double _deathElapsed = 0.0;

  _MonsterState _state = _MonsterState.chasing;
  double _stateTimer = 0.0;
  double _retreatElapsed = 0.0;
  double _retreatCooldown = 0.0;
  double _stunTimer = 0.0;
  double _hitFlashTimer = 0.0;
  double _hitReactTimer = 0.0;
  double _animClock = 0.0;
  bool _facingLeft = false;
  Direction8 _facing = Direction8.south;
  double _attackAngle = 0.0;

  bool get isPlayingDeathAnimation => _playingDeathAnim;
  bool get isRetreating => _state == _MonsterState.retreating;
  Direction8 get facing => _facing;

  // Fire Chain & continuous fire DoT state
  double _fireChainTimer = 0.0;
  double _fireChainDps = 0.0;
  double _fireChainAttackSpeedMult = 1.0;
  Vector2? _fireChainAnchor;
  double _burnVisualTimer = 0.0;
  double _fireDmgPopupAccum = 0.0;
  double _fireDmgPopupCooldown = 0.0;

  // Ultra Sonic Clap Disorient state (rooted, can still attack, +50% incoming dmg)
  double _disorientTimer = 0.0;
  double _disorientDamageMult = 1.0;

  Vector2 _knockbackVelocity = Vector2.zero();

  @override
  bool get isFireChained => _fireChainTimer > 0.0;
  double get fireChainRemaining => _fireChainTimer;
  bool get isDisoriented => _disorientTimer > 0.0;
  double get disorientRemaining => _disorientTimer;
  double get effectiveDamageTakenMultiplier =>
      _disorientTimer > 0.0 ? _disorientDamageMult : 1.0;
  double get effectiveAttackSpeedMultiplier =>
      _fireChainTimer > 0.0 ? _fireChainAttackSpeedMult : 1.0;
  double get hp => _hp;
  @override
  double get maxHp => _maxHp;

  // Cached Paints — avoid allocating ui.Paint/ColorFilter every frame for every monster
  static final ui.Paint _shadowPaint = ui.Paint()
    ..color = const ui.Color(0x55000000);
  static final ui.Paint _baseSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.medium;
  static final ui.Paint _deathFadePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.medium;
  static final ui.Paint _hitFlashSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      ui.Color(0xCCFFFFFF),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _stunSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      ui.Color(0x66FACC15),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _windupSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      ui.Color(0x38EF4444),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _starPaint = ui.Paint()
    ..color = const ui.Color(0xFFFDE047);
  static final ui.Paint _hpBgPaint = ui.Paint()
    ..color = const ui.Color(0xCC0F172A);
  static final ui.Paint _meleeHpPaint = ui.Paint()
    ..color = const ui.Color(0xFFEF4444);
  static final ui.Paint _rangedHpPaint = ui.Paint()
    ..color = const ui.Color(0xFFD946EF);
  static final ui.Paint _windupRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.5;
  static final ui.Paint _meleeSlashArcPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeCap = ui.StrokeCap.round;
  static final ui.Paint _fireChainGlowPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 7.0
    ..strokeCap = ui.StrokeCap.round
    ..color = const ui.Color(0x66FF5500);
  static final ui.Paint _fireChainLinkPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..strokeCap = ui.StrokeCap.round
    ..color = const ui.Color(0xFFFFD166);
  static final ui.Paint _fireChainRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..color = const ui.Color(0xEEFB923C);
  static final ui.Paint _burnSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      ui.Color(0x44FF6B00),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _flameVfxPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.low;
  static final ui.Paint _disorientSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      ui.Color(0x4438BDF8),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _disorientRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..color = const ui.Color(0xDD38BDF8);

  @override
  bool get isTargetAlive => !_dead && _hp > 0;

  void _syncPriority() {
    final p = position.y.round();
    if (priority != p) priority = p;
  }

  double _computeBaseMaxHp() {
    final cfg = configGetter().battleRoom;
    return archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.maxHp
        : cfg.rangedMonster.maxHp;
  }

  double get _effectiveDamage {
    final cfg = configGetter().battleRoom;
    final base = archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.damage
        : cfg.rangedMonster.damage;
    return base * damageMultiplier;
  }

  double get _effectiveMoveSpeed {
    final cfg = configGetter().battleRoom;
    final base = archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.moveSpeed
        : cfg.rangedMonster.moveSpeed;
    return base * speedMultiplier;
  }

  double get _effectiveAttackRange {
    final cfg = configGetter().battleRoom;
    if (archetype == MonsterArchetype.melee) {
      return cfg.meleeMonster.attackRange;
    }
    final camW = math.max(640.0, cameraWidthGetter());
    return camW * cfg.rangedMonster.attackRangeScreenFraction;
  }

  double get _windupDuration {
    final cfg = configGetter().battleRoom;
    final raw = archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.attackWindupSeconds
        : cfg.rangedMonster.attackWindupSeconds;
    return math.max(0.05, raw);
  }

  double get _cooldownDuration {
    final cfg = configGetter().battleRoom;
    return archetype == MonsterArchetype.melee
        ? cfg.meleeMonster.attackCooldownSeconds
        : cfg.rangedMonster.attackCooldownSeconds;
  }

  @override
  void receiveAttackHit({
    required int swingId,
    required double damage,
    required double stunSeconds,
    required Vector2 knockbackVector,
    required bool isSpecial,
  }) {
    if (_dead) return;
    markHitBySwing(swingId);
    final amplifiedDamage = damage * effectiveDamageTakenMultiplier;
    _hp -= amplifiedDamage;
    _hitFlashTimer = 0.14;
    if (_state != _MonsterState.windup && _state != _MonsterState.striking) {
      _hitReactTimer = _hitReactDurationSeconds;
    }

    if (stunSeconds > 0) {
      _stunTimer = math.max(_stunTimer, stunSeconds);
      _state = _MonsterState.chasing;
      _stateTimer = 0.0;
    }

    if (knockbackVector.length2 > 1.0) {
      _knockbackVelocity = knockbackVector * 7.5;
    }

    final parentWorld = parent;
    if (parentWorld != null) {
      parentWorld.add(
        SpriteSheetBurstVfx(
          sheet: sprites.hitSparkSheet,
          frameCount: 7,
          frameWidth: 32,
          frameHeight: 32,
          worldPos: position + Vector2(0, -28),
          renderSize: Vector2.all(isSpecial ? 64 : 46),
        ),
      );
      parentWorld.add(
        FloatingTextComponent(
          worldPos: position + Vector2((swingId % 3 - 1) * 10.0, -64),
          text: isDisoriented
              ? '-${amplifiedDamage.toStringAsFixed(0)}!'
              : '-${amplifiedDamage.toStringAsFixed(0)}',
          color: isDisoriented
              ? const ui.Color(0xFF38BDF8)
              : (isSpecial
                    ? const ui.Color(0xFFFDE047)
                    : const ui.Color(0xFFF8FAFC)),
          fontSize: (isSpecial || isDisoriented) ? 18.0 : 14.5,
        ),
      );
      if (stunSeconds > 0 && _hp > 0) {
        parentWorld.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -84),
            text: 'STUN!',
            color: const ui.Color(0xFFFBBF24),
            fontSize: 13.0,
          ),
        );
      }
    }

    if (_hp <= 0) {
      _die();
    }
  }

  @override
  void receiveContinuousDamage(double damage, {bool isFire = true}) {
    if (_dead || damage <= 0) return;
    final amplifiedDamage = damage * effectiveDamageTakenMultiplier;
    _hp -= amplifiedDamage;
    if (isFire) {
      _burnVisualTimer = math.max(_burnVisualTimer, 0.22);
    }
    _fireDmgPopupAccum += amplifiedDamage;
    if (_fireDmgPopupCooldown <= 0.0 && _fireDmgPopupAccum >= 1.0) {
      _flushFireDamagePopup();
    }
    if (_hp <= 0) {
      if (_fireDmgPopupAccum >= 0.5) {
        _flushFireDamagePopup();
      }
      _die();
    }
  }

  void _flushFireDamagePopup() {
    final shown = _fireDmgPopupAccum.round();
    if (shown <= 0) return;
    _fireDmgPopupAccum = 0.0;
    _fireDmgPopupCooldown = 0.34;
    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -68),
        text: '-$shown',
        color: const ui.Color(0xFFFB923C),
        fontSize: 13.5,
        duration: 0.55,
      ),
    );
  }

  @override
  void applyFireChain({
    required double durationSeconds,
    required double damagePerSecond,
    required double attackSpeedMultiplier,
    required Vector2 anchorPos,
  }) {
    if (_dead || durationSeconds <= 0) return;
    final wasChained = _fireChainTimer > 0.0;
    _fireChainTimer = math.max(_fireChainTimer, durationSeconds);
    _fireChainDps = math.max(_fireChainDps, damagePerSecond);
    _fireChainAttackSpeedMult = math.min(
      _fireChainAttackSpeedMult,
      attackSpeedMultiplier.clamp(0.1, 1.0),
    );
    _fireChainAnchor = anchorPos.clone();
    _burnVisualTimer = math.max(_burnVisualTimer, durationSeconds);
    if (!wasChained) {
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(0, -86),
          text: 'CHAINED!',
          color: const ui.Color(0xFFF97316),
          fontSize: 13.0,
          duration: 0.70,
        ),
      );
    }
  }

  @override
  void applyDisorient({
    required double durationSeconds,
    required double damageTakenMultiplier,
  }) {
    if (_dead || durationSeconds <= 0) return;
    final wasDisoriented = _disorientTimer > 0.0;
    _disorientTimer = math.max(_disorientTimer, durationSeconds);
    _disorientDamageMult = math.max(
      _disorientDamageMult,
      damageTakenMultiplier,
    );
    if (!wasDisoriented) {
      final bonusPct = ((_disorientDamageMult - 1.0) * 100.0).round();
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(0, -88),
          text: 'DISORIENTED (+$bonusPct% DMG)',
          color: const ui.Color(0xFF38BDF8),
          fontSize: 12.5,
          duration: 0.80,
        ),
      );
    }
  }

  @override
  void applyPushback(Vector2 knockbackVector) {
    if (_dead || knockbackVector.length2 <= 1.0) return;
    _knockbackVelocity = knockbackVector * 7.5;
    _hitFlashTimer = math.max(_hitFlashTimer, 0.10);
  }

  void _die() {
    if (_dead) return;
    _dead = true;
    _fireChainTimer = 0.0;
    _disorientTimer = 0.0;
    _burnVisualTimer = 0.0;
    _stunTimer = 0.0;
    onKilled(this);

    final bool hasDeathSheet =
        (archetype == MonsterArchetype.melee && sprites.hasGoblinSprites) ||
        (archetype == MonsterArchetype.ranged &&
            sprites.hasGoblinThrowerSprites);
    if (hasDeathSheet) {
      // Play the full 8-direction Goblin death animation & brief corpse fade!
      _playingDeathAnim = true;
      _deathElapsed = 0.0;
      priority = position.y.round() - 500;
      return;
    }

    parent?.add(
      SpriteSheetBurstVfx(
        sheet: sprites.explosionSheet,
        frameCount: 8,
        frameWidth: 48,
        frameHeight: 48,
        worldPos: position + Vector2(0, -24),
        renderSize: Vector2.all(84),
        duration: 0.42,
      ),
    );
    removeFromParent();
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_dead) {
      if (_playingDeathAnim) {
        _deathElapsed += dt;
        if (_deathElapsed >=
            _deathAnimDurationSeconds + _deathCorpseHoldSeconds) {
          _playingDeathAnim = false;
          removeFromParent();
        }
      }
      return;
    }

    if (_hitFlashTimer > 0) {
      _hitFlashTimer = math.max(0.0, _hitFlashTimer - dt);
    }
    if (_hitReactTimer > 0) {
      _hitReactTimer = math.max(0.0, _hitReactTimer - dt);
    }
    if (_retreatCooldown > 0) {
      _retreatCooldown = math.max(0.0, _retreatCooldown - dt);
    }
    if (_burnVisualTimer > 0) {
      _burnVisualTimer = math.max(0.0, _burnVisualTimer - dt);
    }
    if (_fireDmgPopupCooldown > 0) {
      _fireDmgPopupCooldown = math.max(0.0, _fireDmgPopupCooldown - dt);
      if (_fireDmgPopupCooldown == 0.0 && _fireDmgPopupAccum >= 1.0) {
        _flushFireDamagePopup();
      }
    }

    // Apply Fire Chain DoT & root timer
    final bool rootedByChain = _fireChainTimer > 0.0;
    final bool rootedByDisorient = _disorientTimer > 0.0;
    final bool cannotMove = rootedByChain || rootedByDisorient;
    final double attackDt = rootedByChain
        ? dt * _fireChainAttackSpeedMult
        : dt;
    if (rootedByChain) {
      final tickDt = math.min(dt, _fireChainTimer);
      _fireChainTimer = math.max(0.0, _fireChainTimer - dt);
      receiveContinuousDamage(_fireChainDps * tickDt, isFire: true);
      if (_dead) return;
      if (_fireChainTimer <= 0.0) {
        _fireChainDps = 0.0;
        _fireChainAttackSpeedMult = 1.0;
        _fireChainAnchor = null;
      }
    }
    if (rootedByDisorient) {
      _disorientTimer = math.max(0.0, _disorientTimer - dt);
      if (_disorientTimer <= 0.0) {
        _disorientDamageMult = 1.0;
      }
    }

    if (!rootedByChain && _knockbackVelocity.length2 > 4.0) {
      final desired = Vector2(
        position.x + _knockbackVelocity.x * dt,
        position.y + _knockbackVelocity.y * dt,
      );
      position.setFrom(arena.resolveMovement(desired, bodyRadius));
      _knockbackVelocity.scale(math.pow(0.0004, dt).toDouble());
      _syncPriority();
    } else {
      _knockbackVelocity.setZero();
    }

    if (_stunTimer > 0) {
      _stunTimer = math.max(0.0, _stunTimer - dt);
      return;
    }

    _animClock += attackDt;

    final heroPos = heroPosGetter();
    final toHeroX = heroPos.x - position.x;
    final toHeroY = heroPos.y - position.y;
    final distToHero = math.sqrt(toHeroX * toHeroX + toHeroY * toHeroY);
    if (_state != _MonsterState.striking &&
        _state != _MonsterState.retreating) {
      if (toHeroX.abs() > 2.0) {
        _facingLeft = toHeroX < 0;
      }
      if (distToHero > 4.0) {
        _facing = Direction8.fromAngle(math.atan2(toHeroY, toHeroX));
      }
    }

    final atkRange = _effectiveAttackRange;
    final rCfg = configGetter().battleRoom.rangedMonster;
    final retreatTriggerDist = atkRange * rCfg.retreatTriggerFraction;
    final safeThrowDist = atkRange * 0.80;

    switch (_state) {
      case _MonsterState.chasing:
        if (archetype == MonsterArchetype.ranged &&
            !cannotMove &&
            _retreatCooldown <= 0.0 &&
            rCfg.retreatTriggerFraction > 0.0 &&
            distToHero < retreatTriggerDist) {
          _state = _MonsterState.retreating;
          _retreatElapsed = 0.0;
        } else if (distToHero <= atkRange) {
          _state = _MonsterState.windup;
          _stateTimer = _windupDuration;
          _attackAngle = math.atan2(toHeroY, toHeroX);
        } else if (!cannotMove) {
          _moveTowardHero(toHeroX, toHeroY, distToHero, dt);
        }

      case _MonsterState.retreating:
        if (cannotMove) {
          _retreatCooldown = 1.2;
          _state = distToHero <= atkRange
              ? _MonsterState.windup
              : _MonsterState.chasing;
          if (_state == _MonsterState.windup) {
            _stateTimer = _windupDuration;
            _attackAngle = math.atan2(toHeroY, toHeroX);
          }
          break;
        }
        _retreatElapsed += dt;
        final movedDist = _retreatFromHero(
          toHeroX,
          toHeroY,
          distToHero,
          dt,
          speedMult: rCfg.retreatSpeedMultiplier,
        );
        final expectedStep =
            _effectiveMoveSpeed * rCfg.retreatSpeedMultiplier * dt;
        final pinnedOnWall = expectedStep > 0.5 && movedDist < expectedStep * 0.35;
        final newDistToHero = position.distanceTo(heroPos);
        if (newDistToHero >= safeThrowDist ||
            _retreatElapsed >= rCfg.retreatMaxSeconds ||
            pinnedOnWall) {
          _retreatCooldown = 1.6;
          _attackAngle = math.atan2(
            heroPos.y - position.y,
            heroPos.x - position.x,
          );
          _facing = Direction8.fromAngle(_attackAngle);
          _facingLeft = (heroPos.x - position.x) < 0;
          if (newDistToHero <= atkRange) {
            _state = _MonsterState.windup;
            _stateTimer = _windupDuration;
          } else {
            _state = _MonsterState.chasing;
          }
        }

      case _MonsterState.windup:
        _attackAngle = math.atan2(toHeroY, toHeroX);
        _stateTimer -= attackDt;
        if (_stateTimer <= 0) {
          _executeAttack(heroPos, distToHero);
          _state = _MonsterState.striking;
          _stateTimer = _strikeDurationSeconds;
        }

      case _MonsterState.striking:
        _stateTimer -= attackDt;
        if (_stateTimer <= 0) {
          _state = _MonsterState.cooldown;
          _stateTimer = math.max(
            0.15,
            _cooldownDuration - _strikeDurationSeconds,
          );
        }

      case _MonsterState.cooldown:
        _stateTimer -= attackDt;
        if (archetype == MonsterArchetype.ranged &&
            !cannotMove &&
            _retreatCooldown <= 0.0 &&
            rCfg.retreatTriggerFraction > 0.0 &&
            distToHero < retreatTriggerDist) {
          _state = _MonsterState.retreating;
          _retreatElapsed = 0.0;
          break;
        }
        if (_stateTimer <= 0) {
          _state = _MonsterState.chasing;
        }
    }
  }

  void _moveTowardHero(
    double toHeroX,
    double toHeroY,
    double distToHero,
    double dt,
  ) {
    if (distToHero < 0.001) return;
    final seekX = toHeroX / distToHero;
    final seekY = toHeroY / distToHero;

    // Zero-allocation scalar separation steering
    double sepX = 0.0;
    double sepY = 0.0;
    final px = position.x;
    final py = position.y;
    for (final other in siblingsGetter()) {
      if (identical(other, this) || !other.isTargetAlive) continue;
      final dx = px - other.position.x;
      final dy = py - other.position.y;
      final minSep = bodyRadius + other.bodyRadius + 10.0;
      final d2 = dx * dx + dy * dy;
      if (d2 > 0.01 && d2 < minSep * minSep) {
        final d = math.sqrt(d2);
        final w = (minSep - d) / (minSep * d);
        sepX += dx * w;
        sepY += dy * w;
      }
    }

    var steerX = seekX + sepX * 1.15;
    var steerY = seekY + sepY * 1.15;
    final steerLenSq = steerX * steerX + steerY * steerY;
    if (steerLenSq > 0.0001) {
      final inv = 1.0 / math.sqrt(steerLenSq);
      steerX *= inv;
      steerY *= inv;
    }

    final step = _effectiveMoveSpeed * dt;
    final desired = Vector2(px + steerX * step, py + steerY * step);
    position.setFrom(arena.resolveMovement(desired, bodyRadius));
    _syncPriority();
  }

  /// Sprints away from a too-close hero while gently sliding away from arena edges.
  /// Returns the actual distance moved so the caller can detect being cornered.
  double _retreatFromHero(
    double toHeroX,
    double toHeroY,
    double distToHero,
    double dt, {
    required double speedMult,
  }) {
    final inv = distToHero > 0.01 ? 1.0 / distToHero : 0.0;
    var awayX = distToHero > 0.01 ? -toHeroX * inv : 1.0;
    var awayY = distToHero > 0.01 ? -toHeroY * inv : 0.0;

    // Gentle inward nudge near arena walls so retreating goblins strafe along walls
    final bounds = arena.walkableBounds;
    const edgeMargin = 110.0;
    if (position.x < bounds.left + edgeMargin) awayX += 0.65;
    if (position.x > bounds.right - edgeMargin) awayX -= 0.65;
    if (position.y < bounds.top + edgeMargin) awayY += 0.65;
    if (position.y > bounds.bottom - edgeMargin) awayY -= 0.65;

    final lenSq = awayX * awayX + awayY * awayY;
    if (lenSq > 0.0001) {
      final invLen = 1.0 / math.sqrt(lenSq);
      awayX *= invLen;
      awayY *= invLen;
    }

    final awayAngle = math.atan2(awayY, awayX);
    _facing = Direction8.fromAngle(awayAngle);
    _facingLeft = awayX < 0;

    final prevX = position.x;
    final prevY = position.y;
    final step = _effectiveMoveSpeed * speedMult * dt;
    final desired = Vector2(prevX + awayX * step, prevY + awayY * step);
    position.setFrom(arena.resolveMovement(desired, bodyRadius));
    _syncPriority();
    return math.sqrt(
      (position.x - prevX) * (position.x - prevX) +
          (position.y - prevY) * (position.y - prevY),
    );
  }

  void _executeAttack(Vector2 heroPos, double distToHero) {
    if (archetype == MonsterArchetype.melee) {
      final reach = _effectiveAttackRange + heroRadiusGetter() + 14.0;
      if (distToHero <= reach) {
        onDamageHero(_effectiveDamage);
        parent?.add(
          SpriteSheetBurstVfx(
            sheet: sprites.hitSparkSheet,
            frameCount: 7,
            frameWidth: 32,
            frameHeight: 32,
            worldPos: heroPos + Vector2(0, -24),
            renderSize: Vector2.all(52),
            tint: const ui.Color(0xFFEF4444),
          ),
        );
      }
    } else {
      final rCfg = configGetter().battleRoom.rangedMonster;
      final dir = heroPos - position;
      if (dir.length2 < 0.001) dir.setValues(1, 0);
      final maxStoneRange =
          cameraWidthGetter() * rCfg.projectileMaxRangeScreenFraction;
      parent?.add(
        EnemyProjectile(
          origin: position.clone(),
          direction: dir,
          speed: rCfg.projectileSpeed,
          damage: _effectiveDamage,
          radius: rCfg.projectileRadius,
          maxRange: maxStoneRange,
          sprites: sprites,
          arena: arena,
          heroPosGetter: heroPosGetter,
          heroRadiusGetter: heroRadiusGetter,
          onHitHero: onDamageHero,
        ),
      );
    }
  }

  @override
  void render(ui.Canvas canvas) {
    // Viewport culling: skip drawing monsters well outside camera view!
    final vis = visibleRectGetter();
    const pad = 160.0;
    if (position.x < vis.left - pad ||
        position.x > vis.right + pad ||
        position.y < vis.top - pad ||
        position.y > vis.bottom + pad) {
      return;
    }

    // While playing death animation, render only the fading shadow + dying goblin corpse!
    if (_dead) {
      final ui.Image? deathImg =
          (archetype == MonsterArchetype.melee && sprites.hasGoblinSprites)
          ? sprites.goblinImage(GoblinSheet.death)
          : (archetype == MonsterArchetype.ranged &&
                sprites.hasGoblinThrowerSprites)
          ? sprites.goblinThrowerImage(GoblinThrowerSheet.death)
          : null;
      if (!_playingDeathAnim || deathImg == null) return;
      final totalDeath = _deathAnimDurationSeconds + _deathCorpseHoldSeconds;
      final fadeStart = _deathAnimDurationSeconds + _deathCorpseHoldSeconds * 0.25;
      final alpha = _deathElapsed <= fadeStart
          ? 1.0
          : (1.0 -
                    ((_deathElapsed - fadeStart) /
                        math.max(0.05, totalDeath - fadeStart)))
                .clamp(0.0, 1.0);
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: const ui.Offset(0, 4),
          width: bodyRadius * 2.2,
          height: bodyRadius * 1.2,
        ),
        _shadowPaint..color = ui.Color.fromRGBO(0, 0, 0, 0.30 * alpha),
      );
      _shadowPaint.color = const ui.Color(0x55000000);
      final progress = (_deathElapsed / _deathAnimDurationSeconds).clamp(
        0.0,
        0.999,
      );
      final frame = (progress * _goblinFrameCount).floor().clamp(
        0,
        _goblinFrameCount - 1,
      );
      final src = ui.Rect.fromLTWH(
        frame * 128.0,
        _facing.spriteRow * 128.0,
        128.0,
        128.0,
      );
      final drawSize = archetype == MonsterArchetype.melee
          ? _meleeGoblinDrawSize
          : _throwerGoblinDrawSize;
      final footAnchor = archetype == MonsterArchetype.melee ? 0.74 : 0.76;
      final dst = ui.Rect.fromLTWH(
        -drawSize * 0.5,
        -drawSize * footAnchor,
        drawSize,
        drawSize,
      );
      _deathFadePaint.color = ui.Color.fromRGBO(255, 255, 255, alpha);
      canvas.drawImageRect(deathImg, src, dst, _deathFadePaint);
      return;
    }

    // Ground shadow ellipse
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: const ui.Offset(0, 3),
        width: bodyRadius * 2.0,
        height: bodyRadius * 1.15,
      ),
      _shadowPaint,
    );

    // Attack windup ground telegraph
    if (_state == _MonsterState.windup) {
      final p = (1.0 - (_stateTimer / _windupDuration)).clamp(0.0, 1.0);
      final teleColor = archetype == MonsterArchetype.melee
          ? const ui.Color(0xFFEF4444)
          : const ui.Color(0xFFD946EF);
      _windupRingPaint.color = teleColor.withValues(alpha: 0.45 + 0.5 * p);
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset.zero,
          width: bodyRadius * (2.1 + p * 0.8),
          height: bodyRadius * (1.5 + p * 0.55),
        ),
        _windupRingPaint,
      );
    }

    // Melee strike cleave arc VFX right during impact frames
    if (archetype == MonsterArchetype.melee &&
        _state == _MonsterState.striking) {
      final t = (1.0 - (_stateTimer / _strikeDurationSeconds)).clamp(0.0, 1.0);
      final fade = (1.0 - t).clamp(0.0, 1.0);
      _meleeSlashArcPaint
        ..strokeWidth = 7.0 * fade + 2.0
        ..color = const ui.Color(0xFFEF4444).withValues(alpha: 0.85 * fade);
      final arcRadius = _effectiveAttackRange * 0.92;
      canvas.drawArc(
        ui.Rect.fromCircle(center: const ui.Offset(0, -18), radius: arcRadius),
        _attackAngle - 0.85,
        1.7,
        false,
        _meleeSlashArcPaint,
      );
    }

    final ui.Paint spritePaint;
    if (_hitFlashTimer > 0) {
      spritePaint = _hitFlashSpritePaint;
    } else if (_stunTimer > 0) {
      spritePaint = _stunSpritePaint;
    } else if (_burnVisualTimer > 0) {
      spritePaint = _burnSpritePaint;
    } else if (_disorientTimer > 0) {
      spritePaint = _disorientSpritePaint;
    } else if (_state == _MonsterState.windup) {
      spritePaint = _windupSpritePaint;
    } else {
      spritePaint = _baseSpritePaint;
    }

    // Fire Chain tether & ground shackle under monster
    if (_fireChainTimer > 0) {
      _renderFireChainBindings(canvas);
    }

    if (archetype == MonsterArchetype.melee) {
      if (sprites.hasGoblinSprites) {
        _renderMeleeGoblin(canvas, spritePaint);
      } else {
        _renderMeleeOgre(canvas, spritePaint);
      }
    } else {
      if (sprites.hasGoblinThrowerSprites) {
        _renderRangedGoblinThrower(canvas, spritePaint);
      } else {
        _renderRangedWitch(canvas, spritePaint);
      }
    }

    // Burning flame overlay on monster when taking fire DoT or chained
    if (_burnVisualTimer > 0 && sprites.isLoaded) {
      final fIdx = ((_animClock * 12.0).floor()) % 4;
      final src = ui.Rect.fromLTWH(fIdx * 128.0, 0, 128, 128);
      final flameSize = _fireChainTimer > 0 ? 40.0 : 30.0;
      final dst = ui.Rect.fromCenter(
        center: const ui.Offset(0, -18),
        width: flameSize,
        height: flameSize,
      );
      canvas.drawImageRect(sprites.fireFlameSheet, src, dst, _flameVfxPaint);
    }

    if (_stunTimer > 0) {
      for (var i = 0; i < 3; i++) {
        final a = _animClock * 8.0 + _stunTimer * 7.0 + i * (2 * math.pi / 3);
        canvas.drawCircle(
          ui.Offset(math.cos(a) * 14.0, -58.0 + math.sin(a) * 4.5),
          3.0,
          _starPaint,
        );
      }
    }

    if (_disorientTimer > 0) {
      final wobble = math.sin(_animClock * 12.0) * 2.5;
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset(wobble, -50.0),
          width: 28.0,
          height: 9.0,
        ),
        _disorientRingPaint,
      );
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset(-wobble, -53.5),
          width: 18.0,
          height: 6.0,
        ),
        _disorientRingPaint,
      );
    }

    // Overhead HP bar
    final barTop = -58.0;
    const barW = 44.0;
    const barH = 5.5;
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(-barW * 0.5, barTop, barW, barH),
        const ui.Radius.circular(2.5),
      ),
      _hpBgPaint,
    );
    final hpRatio = (_hp / _maxHp).clamp(0.0, 1.0);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(
          -barW * 0.5 + 1,
          barTop + 1,
          (barW - 2) * hpRatio,
          barH - 2,
        ),
        const ui.Radius.circular(1.5),
      ),
      archetype == MonsterArchetype.melee ? _meleeHpPaint : _rangedHpPaint,
    );
  }

  void _renderMeleeGoblin(ui.Canvas canvas, ui.Paint spritePaint) {
    final GoblinSheet sheet;
    final int frame;
    double lunge = 0.0;

    switch (_state) {
      case _MonsterState.retreating:
        sheet = GoblinSheet.run;
        frame = ((_animClock * 16.0).floor()) % _goblinFrameCount;
      case _MonsterState.chasing:
        if (_hitReactTimer > 0.0) {
          sheet = GoblinSheet.hit;
          final p = (1.0 - (_hitReactTimer / _hitReactDurationSeconds)).clamp(
            0.0,
            0.999,
          );
          frame = (p * _goblinFrameCount).floor().clamp(
            0,
            _goblinFrameCount - 1,
          );
        } else if (speedMultiplier > 1.25) {
          sheet = GoblinSheet.run;
          frame = ((_animClock * 15.0).floor()) % _goblinFrameCount;
        } else {
          sheet = GoblinSheet.walk;
          frame = ((_animClock * 12.0).floor()) % _goblinFrameCount;
        }
      case _MonsterState.windup:
        // Frames 0..4: raise tied-stone club overhead!
        sheet = GoblinSheet.attack;
        final p = (1.0 - (_stateTimer / _windupDuration)).clamp(0.0, 0.999);
        frame = (p * 5.0).floor().clamp(0, 4);
        lunge = -3.0 * p;
      case _MonsterState.striking:
        // Frames 5..11: heavy downward stone-club smash & follow-through!
        sheet = GoblinSheet.attack;
        final t = (1.0 - (_stateTimer / _strikeDurationSeconds)).clamp(
          0.0,
          0.999,
        );
        frame = 5 + (t * 7.0).floor().clamp(0, 6);
        lunge = 7.0 * (1.0 - t);
      case _MonsterState.cooldown:
        if (_hitReactTimer > 0.0) {
          sheet = GoblinSheet.hit;
          final p = (1.0 - (_hitReactTimer / _hitReactDurationSeconds)).clamp(
            0.0,
            0.999,
          );
          frame = (p * _goblinFrameCount).floor().clamp(
            0,
            _goblinFrameCount - 1,
          );
        } else {
          sheet = GoblinSheet.idle;
          frame = ((_animClock * 9.0).floor()) % _goblinFrameCount;
        }
    }

    final src = ui.Rect.fromLTWH(
      frame * 128.0,
      _facing.spriteRow * 128.0,
      128.0,
      128.0,
    );
    final ox = math.cos(_attackAngle) * lunge;
    final oy = math.sin(_attackAngle) * lunge;
    final dst = ui.Rect.fromLTWH(
      -_meleeGoblinDrawSize * 0.5 + ox,
      -_meleeGoblinDrawSize * 0.74 + oy,
      _meleeGoblinDrawSize,
      _meleeGoblinDrawSize,
    );
    canvas.drawImageRect(sprites.goblinImage(sheet), src, dst, spritePaint);
  }

  void _renderRangedGoblinThrower(ui.Canvas canvas, ui.Paint spritePaint) {
    final GoblinThrowerSheet sheet;
    final int frame;
    double lunge = 0.0;

    switch (_state) {
      case _MonsterState.retreating:
        sheet = GoblinThrowerSheet.run;
        frame = ((_animClock * 16.0).floor()) % _goblinFrameCount;
      case _MonsterState.chasing:
        if (_hitReactTimer > 0.0) {
          sheet = GoblinThrowerSheet.hit;
          final p = (1.0 - (_hitReactTimer / _hitReactDurationSeconds)).clamp(
            0.0,
            0.999,
          );
          frame = (p * _goblinFrameCount).floor().clamp(
            0,
            _goblinFrameCount - 1,
          );
        } else if (speedMultiplier > 1.25) {
          sheet = GoblinThrowerSheet.run;
          frame = ((_animClock * 15.0).floor()) % _goblinFrameCount;
        } else {
          sheet = GoblinThrowerSheet.walk;
          frame = ((_animClock * 12.0).floor()) % _goblinFrameCount;
        }
      case _MonsterState.windup:
        // Frames 0..6: dip gloved right hand into hip bag -> raise stone high behind shoulder!
        sheet = GoblinThrowerSheet.attack;
        final p = (1.0 - (_stateTimer / _windupDuration)).clamp(0.0, 0.999);
        frame = (p * 7.0).floor().clamp(0, 6);
        lunge = -2.5 * p;
      case _MonsterState.striking:
        // Frames 7..11: explosive forward stone release & follow-through!
        sheet = GoblinThrowerSheet.attack;
        final t = (1.0 - (_stateTimer / _strikeDurationSeconds)).clamp(
          0.0,
          0.999,
        );
        frame = 7 + (t * 5.0).floor().clamp(0, 4);
        lunge = 5.0 * (1.0 - t);
      case _MonsterState.cooldown:
        if (_hitReactTimer > 0.0) {
          sheet = GoblinThrowerSheet.hit;
          final p = (1.0 - (_hitReactTimer / _hitReactDurationSeconds)).clamp(
            0.0,
            0.999,
          );
          frame = (p * _goblinFrameCount).floor().clamp(
            0,
            _goblinFrameCount - 1,
          );
        } else {
          sheet = GoblinThrowerSheet.idle;
          frame = ((_animClock * 9.0).floor()) % _goblinFrameCount;
        }
    }

    final src = ui.Rect.fromLTWH(
      frame * 128.0,
      _facing.spriteRow * 128.0,
      128.0,
      128.0,
    );
    final ox = math.cos(_attackAngle) * lunge;
    final oy = math.sin(_attackAngle) * lunge;
    final dst = ui.Rect.fromLTWH(
      -_throwerGoblinDrawSize * 0.5 + ox,
      -_throwerGoblinDrawSize * 0.76 + oy,
      _throwerGoblinDrawSize,
      _throwerGoblinDrawSize,
    );
    canvas.drawImageRect(
      sprites.goblinThrowerImage(sheet),
      src,
      dst,
      spritePaint,
    );
  }

  void _renderMeleeOgre(ui.Canvas canvas, ui.Paint spritePaint) {
    // Ogre sprites face LEFT natively (club swings toward -X).
    // Flip horizontally when facing RIGHT toward the hero!
    final ui.Image sheet;
    final int frame;
    double lungeOffset = 0.0;

    switch (_state) {
      case _MonsterState.retreating:
      case _MonsterState.chasing:
        sheet = sprites.ogreWalkSheet;
        frame = ((_animClock * 9.0).floor()) % 6;
      case _MonsterState.windup:
        // Frames 0..3: raise giant spiked club overhead
        sheet = sprites.ogreAttackSheet;
        final p = (1.0 - (_stateTimer / _windupDuration)).clamp(0.0, 0.999);
        frame = (p * 4.0).floor().clamp(0, 3);
        lungeOffset = -4.0 * p; // Slight coil back before slam
      case _MonsterState.striking:
        // Frames 4..6: heavy overhead club smash arc + follow-through!
        sheet = sprites.ogreAttackSheet;
        final t = (1.0 - (_stateTimer / _strikeDurationSeconds)).clamp(
          0.0,
          0.999,
        );
        frame = 4 + (t * 3.0).floor().clamp(0, 2);
        lungeOffset = 10.0 * (1.0 - t); // Forward lunge on smash!
      case _MonsterState.cooldown:
        sheet = sprites.ogreIdleSheet;
        frame = ((_animClock * 6.0).floor()) % 4;
    }

    canvas.save();
    if (!_facingLeft) {
      canvas.scale(-1.0, 1.0);
    }
    // In local space, -X is forward (direction of club swing)
    final src = ui.Rect.fromLTWH(frame * 144.0, 0, 144, 80);
    const drawW = 208.0;
    const drawH = 116.0;
    final dst = ui.Rect.fromLTWH(
      -drawW * 0.5 - lungeOffset,
      -drawH + 10.0,
      drawW,
      drawH,
    );
    canvas.drawImageRect(sheet, src, dst, spritePaint);
    canvas.restore();
  }

  void _renderRangedWitch(ui.Canvas canvas, ui.Paint spritePaint) {
    canvas.save();
    if (_facingLeft) {
      canvas.scale(-1.0, 1.0);
    }
    final frame = ((_animClock * 7.5).floor()) % 5;
    final src = ui.Rect.fromLTWH(frame * 55.0, 0, 55, 93);
    const drawW = 58.0;
    const drawH = 98.0;
    final hover = math.sin(_animClock * 4.5) * 3.5;
    final dst = ui.Rect.fromLTWH(
      -drawW * 0.5,
      -drawH + 10.0 + hover,
      drawW,
      drawH,
    );
    canvas.drawImageRect(sprites.witchSheet, src, dst, spritePaint);
    canvas.restore();
  }

  void _renderFireChainBindings(ui.Canvas canvas) {
    final anchor = _fireChainAnchor;
    if (anchor != null) {
      final dx = anchor.x - position.x;
      final dy = anchor.y - position.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist > 4.0) {
        final end = ui.Offset(dx, dy - 16.0);
        const start = ui.Offset(0, -18.0);
        canvas.drawLine(start, end, _fireChainGlowPaint);
        // Segmented glowing chain links
        final links = math.max(4, (dist / 14.0).round());
        final nx = -dy / dist;
        final ny = dx / dist;
        for (var i = 0; i < links; i++) {
          final t0 = i / links;
          final t1 = (i + 0.65) / links;
          final sway = math.sin(_animClock * 16.0 + i * 1.1) * 2.5;
          final p0 = ui.Offset(
            start.dx + (end.dx - start.dx) * t0 + nx * sway,
            start.dy + (end.dy - start.dy) * t0 + ny * sway,
          );
          final p1 = ui.Offset(
            start.dx + (end.dx - start.dx) * t1 + nx * sway,
            start.dy + (end.dy - start.dy) * t1 + ny * sway,
          );
          canvas.drawLine(p0, p1, _fireChainLinkPaint);
        }
      }
    }

    // Fiery shackle ring around feet
    final pulse = 1.0 + math.sin(_animClock * 14.0) * 0.08;
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: const ui.Offset(0, -2),
        width: bodyRadius * 2.35 * pulse,
        height: bodyRadius * 1.5 * pulse,
      ),
      _fireChainGlowPaint,
    );
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: const ui.Offset(0, -2),
        width: bodyRadius * 2.25 * pulse,
        height: bodyRadius * 1.42 * pulse,
      ),
      _fireChainRingPaint,
    );
  }
}
