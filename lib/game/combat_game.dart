import '../audio/combat_audio.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../combat/combat_controller.dart';
import '../combat/movement_controller.dart';
import '../config/game_config.dart';
import 'components/damage_target.dart';
import 'components/dummy_monster.dart';
import 'components/enemy_monster.dart';
import 'components/health_pack.dart';
import 'components/hero_component.dart';
import 'components/portal_component.dart';
import 'components/projectile_component.dart';
import 'components/room_arena.dart';
import 'components/vfx_components.dart';
import 'sprite_bank.dart';

class HudSnapshot {
  const HudSnapshot({
    required this.room,
    required this.heroHp,
    required this.heroMaxHp,
    required this.movementMode,
    required this.alwaysRun,
    required this.movementState,
    required this.cameraZoom,
    required this.activeWeapon,
    required this.pendingWeapon,
    required this.phase,
    required this.attackKind,
    required this.phaseProgress,
    required this.totalSwingProgress,
    required this.backDuration,
    required this.forwardDuration,
    required this.hitDuration,
    required this.returnDuration,
    required this.comboCount,
    required this.speedMultiplier,
    required this.currentSwingDealtDamage,
    required this.nextComboIsSpecial,
    required this.comboSequence,
    required this.bufferedAttacks,
    required this.lastTriggeredComboMove,
    required this.activeRepeatIndex,
    required this.activeRepeatTotal,
    required this.feedback,
    required this.hitLogs,
    required this.dummyHp,
    required this.dummyMaxHp,
    required this.dummyDps,
    required this.dummyRegenProgress,
    required this.battleElapsedSeconds,
    required this.battleKills,
    required this.battleAliveMonsters,
    required this.battleSpawnCount,
    required this.nextSpawnInSeconds,
    required this.bannerMessage,
  });

  final RoomType room;
  final double heroHp;
  final double heroMaxHp;
  final HeroMovementMode movementMode;
  final bool alwaysRun;
  final MovementState movementState;
  final double cameraZoom;
  final WeaponType activeWeapon;
  final WeaponType? pendingWeapon;
  final AttackPhase phase;
  final AttackKind attackKind;
  final double phaseProgress;
  final double totalSwingProgress;
  final double backDuration;
  final double forwardDuration;
  final double hitDuration;
  final double returnDuration;
  final int comboCount;
  final double speedMultiplier;
  final bool currentSwingDealtDamage;
  final bool nextComboIsSpecial;
  final List<AttackKind> comboSequence;
  final List<AttackKind> bufferedAttacks;
  final WeaponComboMove? lastTriggeredComboMove;
  final int activeRepeatIndex;
  final int activeRepeatTotal;
  final CombatFeedback feedback;
  final List<HitLogEntry> hitLogs;

  // Training room telemetry
  final double dummyHp;
  final double dummyMaxHp;
  final double dummyDps;
  final double dummyRegenProgress;

  // Battle room telemetry
  final double battleElapsedSeconds;
  final int battleKills;
  final int battleAliveMonsters;
  final int battleSpawnCount;
  final double nextSpawnInSeconds;

  final String? bannerMessage;
}

class CombatPrototypeGame extends FlameGame with KeyboardEvents {
  CombatPrototypeGame({
    required GameConfig initialConfig,
    required this.initialYamlSource,
    CombatAudioEngine? audioEngine,
  }) : _config = initialConfig,
       audio = audioEngine ?? createCombatAudioEngine();

  final CombatAudioEngine audio;

  static const double minCameraZoom = 0.40;
  static const double maxCameraZoom = 2.50;
  static const double zoomStep = 0.05;

  final String initialYamlSource;
  GameConfig _config;
  GameConfig get config => _config;

  late final SpriteBank sprites;
  late final HeroCombatController combat;
  late final HeroMovementController movement;
  late final HeroComponent hero;

  RoomType currentRoom = RoomType.training;
  RoomArena? _arena;
  PortalComponent? _portal;
  DummyMonster? _dummy;
  final List<EnemyMonster> _monsters = [];
  final List<HealthPackComponent> _healthPacks = [];
  final List<Component> _roomProps = [];

  List<HealthPackComponent> get activeHealthPacks =>
      List.unmodifiable(_healthPacks);

  final math.Random _rng = math.Random();

  // Hit log for practice/training room feedback
  final List<HitLogEntry> _trainingHitLogs = [];
  List<HitLogEntry> get trainingHitLogs => List.unmodifiable(_trainingHitLogs);

  // Camera zoom & cached camera viewport rect in world coordinates (updated once per frame)
  double _cameraZoom = 1.0;
  double get cameraZoom => _cameraZoom;
  ui.Rect _visibleWorldRect = const ui.Rect.fromLTWH(0, 0, 1280, 720);
  ui.Rect get visibleWorldRect => _visibleWorldRect;

  // Battle room progression
  double _battleElapsed = 0.0;
  double _spawnTimer = 0.0;
  int _battleSpawnCount = 0;
  int _battleKills = 0;

  // Banner message (e.g. room transition or defeat notice)
  String? _bannerMessage;
  double _bannerTimer = 0.0;

  // Input state
  bool textInputCaptured = false;
  final Set<PhysicalKeyboardKey> _heldPhysical = {};
  final Set<LogicalKeyboardKey> _heldLogical = {};

  // Smart HUD refresh throttling to minimize Flutter widget rebuilds on Web
  double _hudSyncAccum = 0.0;
  int _lastHudStateHash = 0;

  bool isReady = false;

  late final ValueNotifier<HudSnapshot> hudNotifier = ValueNotifier(
    _buildHudSnapshot(),
  );

  /// Lightweight dedicated playhead progress notifier (0..1) so moving the
  /// timeline playhead during attacks never rebuilds the full HUD tree.
  final ValueNotifier<double> swingProgressNotifier = ValueNotifier<double>(
    0.0,
  );

  @override
  Color backgroundColor() => const Color(0xFF090A0F);

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    sprites = SpriteBank(images);
    await Future.wait([sprites.loadAll(), audio.initialize()]);

    movement = HeroMovementController(config: _config);
    combat = HeroCombatController(
      config: _config,
      onHitLog: _handleHitLog,
    )..resolveLiveHeading = movement.resolveAttackHeading;
    hero = HeroComponent(
      startPos: Vector2(400, 420),
      sprites: sprites,
      combat: combat,
      movement: movement,
      configGetter: () => _config,
      arenaGetter: () => _arena!,
      targetsGetter: _activeCombatTargets,
      onHeroDied: _handleHeroDied,
      audio: audio,
    );

    await world.add(hero);
    // Diablo 2 camera: hero is ALWAYS locked dead-center on screen
    camera.viewfinder.anchor = Anchor.center;
    camera.viewfinder.zoom = _cameraZoom;

    _loadRoom(RoomType.training, initialEntry: true);
    combat.updateConfig(_config);
    movement.updateConfig(_config);
    isReady = true;
    _pushHud(force: true);
  }

  void _handleHitLog(HitLogEntry entry) {
    if (currentRoom == RoomType.training) {
      _trainingHitLogs.insert(0, entry);
      if (_trainingHitLogs.length > 30) {
        _trainingHitLogs.removeLast();
      }
      _pushHud(force: true);
    }
  }

  void clearHitLogs() {
    _trainingHitLogs.clear();
    _pushHud(force: true);
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);
    if (isReady) {
      _syncCameraAndVisibleRect();
    }
  }

  void zoomIn() => adjustCameraZoom(zoomStep);

  void zoomOut() => adjustCameraZoom(-zoomStep);

  void resetZoom() {
    if ((_cameraZoom - 1.0).abs() < 1e-6) return;
    _cameraZoom = 1.0;
    camera.viewfinder.zoom = _cameraZoom;
    if (isReady) {
      _syncCameraAndVisibleRect();
      _pushHud(force: true);
    }
  }

  void adjustCameraZoom(double delta) {
    final next = (((_cameraZoom + delta) * 100).round() / 100.0).clamp(
      minCameraZoom,
      maxCameraZoom,
    );
    if ((next - _cameraZoom).abs() < 1e-6) return;
    _cameraZoom = next;
    camera.viewfinder.zoom = _cameraZoom;
    if (isReady) {
      _syncCameraAndVisibleRect();
      _pushHud(force: true);
    }
  }

  void _syncCameraAndVisibleRect() {
    camera.viewfinder.zoom = _cameraZoom;
    camera.viewfinder.position = hero.position;
    final viewW = (size.x > 0 ? size.x : 1280.0) / _cameraZoom;
    final viewH = (size.y > 0 ? size.y : 720.0) / _cameraZoom;
    final halfW = viewW * 0.5;
    final halfH = viewH * 0.5;
    _visibleWorldRect = ui.Rect.fromLTRB(
      hero.position.x - halfW,
      hero.position.y - halfH,
      hero.position.x + halfW,
      hero.position.y + halfH,
    );
  }

  Iterable<CombatTarget> _activeCombatTargets() sync* {
    if (currentRoom == RoomType.training) {
      final d = _dummy;
      if (d != null && d.isMounted) yield d;
    } else {
      for (final m in _monsters) {
        if (m.isTargetAlive && m.isMounted) yield m;
      }
    }
  }

  void applyNewConfig(GameConfig updated) {
    final prevTrainingW = _config.trainingRoom.width;
    final prevTrainingH = _config.trainingRoom.height;
    final prevBattleMult = _config.battleRoom.cameraSizeMultiplier;

    _config = updated;
    if (!isReady) {
      hudNotifier.value = _buildHudSnapshot();
      return;
    }
    combat.updateConfig(updated);
    movement.updateConfig(updated);
    hero.syncHeroStatsFromConfig();

    if (currentRoom == RoomType.training) {
      _dummy?.applyConfig(
        maxHp: updated.trainingRoom.dummyHp,
        regenDelaySeconds: updated.trainingRoom.dummyRegenDelaySeconds,
      );
      if ((prevTrainingW - updated.trainingRoom.width).abs() > 1.0 ||
          (prevTrainingH - updated.trainingRoom.height).abs() > 1.0) {
        _loadRoom(RoomType.training, preserveHeroFraction: true);
      }
    } else if ((prevBattleMult - updated.battleRoom.cameraSizeMultiplier)
            .abs() >
        0.05) {
      _loadRoom(RoomType.battle, preserveHeroFraction: false);
    }

    _pushHud(force: true);
  }

  void setTextInputCaptured(bool captured) {
    textInputCaptured = captured;
    if (captured) {
      _heldPhysical.clear();
      _heldLogical.clear();
      if (isReady) {
        movement.reset();
      }
    }
  }

  void teleportToRoom(RoomType target) {
    if (currentRoom == target) return;
    _loadRoom(target);
    _pushHud(force: true);
  }

  void _handleHeroDied() {
    _showBanner('Defeated in the Battle Pit! Returned to Training Sanctuary.');
    _loadRoom(RoomType.training);
    _pushHud(force: true);
  }

  void _showBanner(String message, [double seconds = 3.2]) {
    _bannerMessage = message;
    _bannerTimer = seconds;
  }

  void _clearCurrentRoomEntities() {
    _arena?.removeFromParent();
    _arena = null;
    _portal?.removeFromParent();
    _portal = null;
    _dummy?.removeFromParent();
    _dummy = null;

    for (final m in _monsters) {
      m.removeFromParent();
    }
    _monsters.clear();

    for (final pack in _healthPacks) {
      pack.removeFromParent();
    }
    _healthPacks.clear();

    for (final p in _roomProps) {
      p.removeFromParent();
    }
    _roomProps.clear();

    for (final child in world.children.toList()) {
      if (child is EnemyProjectile) {
        child.removeFromParent();
      }
    }
  }

  void _loadRoom(
    RoomType target, {
    bool initialEntry = false,
    bool preserveHeroFraction = false,
  }) {
    audio.stopSwing();
    Vector2? oldRel;
    if (preserveHeroFraction && _arena != null) {
      oldRel = Vector2(
        hero.position.x / _arena!.arenaWidth,
        hero.position.y / _arena!.arenaHeight,
      );
    }

    _clearCurrentRoomEntities();
    currentRoom = target;
    combat.resetAll();
    movement.reset();
    hero.restoreFullHp();

    if (target == RoomType.training) {
      final w = _config.trainingRoom.width;
      final h = _config.trainingRoom.height;
      final obstacles = <ArenaObstacle>[
        ArenaObstacle(
          position: Vector2(w * 0.16, h * 0.22),
          collisionRadius: 22,
          kind: ObstacleKind.tallPillar,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.84, h * 0.22),
          collisionRadius: 22,
          kind: ObstacleKind.tallPillar,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.16, h * 0.78),
          collisionRadius: 20,
          kind: ObstacleKind.brokenPillar,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.84, h * 0.78),
          collisionRadius: 24,
          kind: ObstacleKind.statue,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.45, h * 0.20),
          collisionRadius: 16,
          kind: ObstacleKind.brazier,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.67, h * 0.20),
          collisionRadius: 16,
          kind: ObstacleKind.brazier,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.28, h * 0.24),
          collisionRadius: 20,
          kind: ObstacleKind.crate,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.31, h * 0.28),
          collisionRadius: 16,
          kind: ObstacleKind.barrel,
        ),
      ];

      final arena = RoomArena(
        roomType: RoomType.training,
        arenaWidth: w,
        arenaHeight: h,
        sprites: sprites,
        obstacles: obstacles,
        visibleRectGetter: () => _visibleWorldRect,
      );
      _arena = arena;
      world.add(arena);

      for (final obs in obstacles) {
        final prop = PropComponent(
          obstacle: obs,
          sprites: sprites,
          visibleRectGetter: () => _visibleWorldRect,
        );
        _roomProps.add(prop);
        world.add(prop);
      }

      final dummy = DummyMonster(
        worldPos: Vector2(w * 0.56, h * 0.48),
        sprites: sprites,
        maxHp: _config.trainingRoom.dummyHp,
        regenDelaySeconds: _config.trainingRoom.dummyRegenDelaySeconds,
      );
      _dummy = dummy;
      world.add(dummy);

      final portal = PortalComponent(
        worldPos: Vector2(w * 0.20, h * 0.50),
        destination: RoomType.battle,
        sprites: sprites,
        visibleRectGetter: () => _visibleWorldRect,
      );
      _portal = portal;
      world.add(portal);

      if (oldRel != null) {
        hero.position.setFrom(
          arena.resolveMovement(
            Vector2(oldRel.x * w, oldRel.y * h),
            hero.hitboxRadius,
          ),
        );
      } else if (initialEntry) {
        hero.position.setValues(w * 0.40, h * 0.50);
        combat.facing = Direction8.east;
      } else {
        hero.position.setValues(w * 0.29, h * 0.50);
        combat.facing = Direction8.east;
      }
      movement.facing = combat.facing;
    } else {
      // Battle Room: 3x camera size!
      final camW = size.x > 200 ? size.x : 1200.0;
      final camH = size.y > 200 ? size.y : 720.0;
      final mult = _config.battleRoom.cameraSizeMultiplier;
      final w = math.max(2200.0, camW * mult);
      final h = math.max(1450.0, camH * mult);

      final obstacles = <ArenaObstacle>[
        for (final fx in [0.22, 0.50, 0.78])
          for (final fy in [0.24, 0.76])
            ArenaObstacle(
              position: Vector2(w * fx, h * fy),
              collisionRadius: 24,
              kind: (fx == 0.50)
                  ? ObstacleKind.statue
                  : ObstacleKind.tallPillar,
            ),
        for (final fx in [0.35, 0.65])
          for (final fy in [0.40, 0.60])
            ArenaObstacle(
              position: Vector2(w * fx, h * fy),
              collisionRadius: 16,
              kind: ObstacleKind.brazier,
            ),
        ArenaObstacle(
          position: Vector2(w * 0.16, h * 0.45),
          collisionRadius: 28,
          kind: ObstacleKind.boulder,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.84, h * 0.55),
          collisionRadius: 28,
          kind: ObstacleKind.boulder,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.28, h * 0.68),
          collisionRadius: 20,
          kind: ObstacleKind.brokenPillar,
        ),
        ArenaObstacle(
          position: Vector2(w * 0.72, h * 0.32),
          collisionRadius: 20,
          kind: ObstacleKind.brokenPillar,
        ),
      ];

      final arena = RoomArena(
        roomType: RoomType.battle,
        arenaWidth: w,
        arenaHeight: h,
        sprites: sprites,
        obstacles: obstacles,
        visibleRectGetter: () => _visibleWorldRect,
      );
      _arena = arena;
      world.add(arena);

      for (final obs in obstacles) {
        final prop = PropComponent(
          obstacle: obs,
          sprites: sprites,
          visibleRectGetter: () => _visibleWorldRect,
        );
        _roomProps.add(prop);
        world.add(prop);
      }

      final portalPos = Vector2(w * 0.50, h * 0.14);
      final portal = PortalComponent(
        worldPos: portalPos,
        destination: RoomType.training,
        sprites: sprites,
        visibleRectGetter: () => _visibleWorldRect,
      );
      _portal = portal;
      world.add(portal);

      hero.position.setValues(w * 0.50, h * 0.23);
      combat.facing = Direction8.south;
      movement.facing = combat.facing;

      _battleElapsed = 0.0;
      _battleSpawnCount = 0;
      _battleKills = 0;
      _spawnTimer = math.min(1.0, _config.battleRoom.spawnIntervalSeconds);
      _showBanner(
        'Entered the Battle Pit! Monsters spawn every ${_config.battleRoom.spawnIntervalSeconds.toStringAsFixed(0)}s and grow stronger.',
      );
    }

    _syncCameraAndVisibleRect();
  }

  void _spawnBattleMonster() {
    final arena = _arena;
    if (arena == null) return;
    if (_monsters.length >= _config.battleRoom.maxActiveMonsters) return;

    final bCfg = _config.battleRoom;
    final tier = _battleSpawnCount;
    _battleSpawnCount += 1;

    final hpMult = 1.0 + tier * (bCfg.hpPercentPerSpawn / 100.0);
    final dmgMult = 1.0 + tier * (bCfg.damagePercentPerSpawn / 100.0);
    final spdMult = math.min(
      2.2,
      1.0 + tier * (bCfg.speedPercentPerSpawn / 100.0),
    );

    final archetype = (tier % 2 == 0)
        ? MonsterArchetype.melee
        : MonsterArchetype.ranged;

    Vector2 spawnPos = Vector2(arena.arenaWidth * 0.5, arena.arenaHeight * 0.5);
    for (var attempt = 0; attempt < 12; attempt++) {
      final angle = _rng.nextDouble() * math.pi * 2;
      final dist = 420.0 + _rng.nextDouble() * 280.0;
      final candidate =
          hero.position + Vector2(math.cos(angle), math.sin(angle)) * dist;
      final clamped = arena.resolveMovement(candidate, 28.0);
      if (clamped.distanceTo(hero.position) >= 260.0) {
        spawnPos = clamped;
        break;
      }
    }

    final monster = EnemyMonster(
      archetype: archetype,
      spawnPos: spawnPos,
      sprites: sprites,
      arena: arena,
      visibleRectGetter: () => _visibleWorldRect,
      configGetter: () => _config,
      cameraWidthGetter: () => size.x > 200 ? size.x : 1200.0,
      heroPosGetter: () => hero.position,
      heroRadiusGetter: () => hero.hitboxRadius,
      siblingsGetter: () => _monsters,
      onDamageHero: hero.takeDamage,
      onKilled: (m) {
        _monsters.remove(m);
        _battleKills += 1;
        maybeDropHealthPackAt(m.position);
      },
      hpMultiplier: hpMult,
      damageMultiplier: dmgMult,
      speedMultiplier: spdMult,
      tierNumber: tier + 1,
    );

    _monsters.add(monster);
    world.add(monster);
  }

  /// Rolls against `battleRoom.healthPackDropChance` (default 20%) and spawns a
  /// collectible health pack at [worldPos] in the Battle Room.
  HealthPackComponent? maybeDropHealthPackAt(
    Vector2 worldPos, {
    double? rollOverride,
  }) {
    if (currentRoom != RoomType.battle) return null;
    final chance = _config.battleRoom.healthPackDropChance;
    if (chance <= 0.0) return null;
    final roll = rollOverride ?? _rng.nextDouble();
    if (roll >= chance) return null;

    final dropPos = _arena != null
        ? _arena!.resolveMovement(worldPos, 18.0)
        : worldPos.clone();

    final pack = HealthPackComponent(
      worldPos: dropPos,
      visibleRectGetter: () => _visibleWorldRect,
      heroPosGetter: () => hero.position,
      heroRadiusGetter: () => hero.hitboxRadius,
      onTryCollect: (collected) {
        final healed = hero.healPercentOfMaxHp(
          _config.battleRoom.healthPackHealPercent,
        );
        if (healed > 0.0) {
          _healthPacks.remove(collected);
          _pushHud(force: true);
          return true;
        }
        return false;
      },
      onExpired: (expired) {
        _healthPacks.remove(expired);
      },
    );
    _healthPacks.add(pack);
    world.add(pack);
    return pack;
  }

  int get _currentHeldWasdMask {
    if (textInputCaptured) return 0;
    final w =
        _heldPhysical.contains(PhysicalKeyboardKey.keyW) ||
        _heldLogical.contains(LogicalKeyboardKey.keyW) ||
        _heldLogical.contains(LogicalKeyboardKey.arrowUp);
    final a =
        _heldPhysical.contains(PhysicalKeyboardKey.keyA) ||
        _heldLogical.contains(LogicalKeyboardKey.keyA) ||
        _heldLogical.contains(LogicalKeyboardKey.arrowLeft);
    final s =
        _heldPhysical.contains(PhysicalKeyboardKey.keyS) ||
        _heldLogical.contains(LogicalKeyboardKey.keyS) ||
        _heldLogical.contains(LogicalKeyboardKey.arrowDown);
    final d =
        _heldPhysical.contains(PhysicalKeyboardKey.keyD) ||
        _heldLogical.contains(LogicalKeyboardKey.keyD) ||
        _heldLogical.contains(LogicalKeyboardKey.arrowRight);
    return WasdBits.fromBools(w: w, a: a, s: s, d: d);
  }

  Direction8? get _currentHeldWasd =>
      WasdBits.toDirection8(_currentHeldWasdMask);

  @override
  KeyEventResult onKeyEvent(
    KeyEvent event,
    Set<LogicalKeyboardKey> keysPressed,
  ) {
    if (textInputCaptured) {
      _heldPhysical.clear();
      _heldLogical.clear();
      if (isReady) {
        movement.reset();
      }
      return KeyEventResult.ignored;
    }

    audio.unlock();

    _heldLogical
      ..clear()
      ..addAll(keysPressed);
    _heldPhysical
      ..clear()
      ..addAll(HardwareKeyboard.instance.physicalKeysPressed);

    final phys = event.physicalKey;
    final log = event.logicalKey;

    // Camera zoom controls: + zooms in +5%, - zooms out -5%
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      final ch = event.character;
      if (ch == '+' ||
          log == LogicalKeyboardKey.add ||
          log == LogicalKeyboardKey.equal ||
          log == LogicalKeyboardKey.numpadAdd ||
          phys == PhysicalKeyboardKey.numpadAdd) {
        zoomIn();
        return KeyEventResult.handled;
      }
      if (ch == '-' ||
          log == LogicalKeyboardKey.minus ||
          log == LogicalKeyboardKey.underscore ||
          log == LogicalKeyboardKey.numpadSubtract ||
          phys == PhysicalKeyboardKey.numpadSubtract) {
        zoomOut();
        return KeyEventResult.handled;
      }
    }

    // Sync WASD bitmask for walk / double-tap dash / run (ignore KeyRepeatEvent!)
    if (isReady && event is! KeyRepeatEvent) {
      movement.syncHeldMask(
        _currentHeldWasdMask,
        movementLocked: !combat.canWalkNormally,
      );
    }

    if (event is KeyDownEvent && isReady) {
      if (phys == PhysicalKeyboardKey.keyJ || log == LogicalKeyboardKey.keyJ) {
        _triggerAttack(AttackKind.light);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.keyK || log == LogicalKeyboardKey.keyK) {
        _triggerAttack(AttackKind.medium);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.keyL || log == LogicalKeyboardKey.keyL) {
        _triggerAttack(AttackKind.strong);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.digit1 ||
          phys == PhysicalKeyboardKey.numpad1 ||
          log == LogicalKeyboardKey.digit1) {
        combat.requestWeaponSwitch(WeaponType.sword);
        _pushHud(force: true);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.digit2 ||
          phys == PhysicalKeyboardKey.numpad2 ||
          log == LogicalKeyboardKey.digit2) {
        combat.requestWeaponSwitch(WeaponType.hammer);
        _pushHud(force: true);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.digit3 ||
          phys == PhysicalKeyboardKey.numpad3 ||
          log == LogicalKeyboardKey.digit3) {
        combat.requestWeaponSwitch(WeaponType.spear);
        _pushHud(force: true);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.keyO || log == LogicalKeyboardKey.keyO) {
        toggleAlwaysRun();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.handled;
  }

  void _triggerAttack(AttackKind kind) {
    final heading = movement.resolveAttackHeading();
    combat.requestAttack(
      kind,
      heldWasd: heading.isDashing ? heading.direction : null,
      aimAngleRadians: heading.aimAngleRadians,
      dashAttack: heading.isDashing,
    );
    _pushHud(force: true);
  }

  void triggerAttackFromUi(AttackKind kind) {
    if (!isReady) return;
    audio.unlock();
    _triggerAttack(kind);
  }

  void triggerWeaponSwitchFromUi(WeaponType weapon) {
    if (!isReady) return;
    audio.unlock();
    combat.requestWeaponSwitch(weapon);
    _pushHud(force: true);
  }

  /// Toggles Always Run on/off (bound to hotkey O and HUD/config toggle).
  void toggleAlwaysRun() {
    final next = !_config.hero.alwaysRun;
    _config = _config.copyWith(hero: _config.hero.copyWith(alwaysRun: next));
    if (isReady) {
      combat.updateConfig(_config);
      movement.updateConfig(_config);
      world.add(
        FloatingTextComponent(
          worldPos: hero.position + Vector2(0, -82),
          text: next ? 'ALWAYS RUN: ON' : 'ALWAYS RUN: OFF',
          color: next ? const Color(0xFF67E8F9) : const Color(0xFFCBD5E1),
          fontSize: 13.5,
          duration: 0.75,
        ),
      );
      _pushHud(force: true);
    } else {
      hudNotifier.value = _buildHudSnapshot();
    }
  }

  @override
  void update(double dt) {
    final safeDt = math.min(dt, 0.05);
    super.update(safeDt);
    if (!isReady) return;

    if (!identical(movement.config, _config)) {
      movement.updateConfig(_config);
    }
    if (!identical(combat.config, _config)) {
      combat.updateConfig(_config);
    }

    if (_bannerTimer > 0) {
      _bannerTimer = math.max(0.0, _bannerTimer - safeDt);
      if (_bannerTimer == 0) _bannerMessage = null;
    }

    hero.stepHero(safeDt, heldWasd: _currentHeldWasd);

    // Keep hero dead-center on camera every single frame (Diablo 2 style)
    _syncCameraAndVisibleRect();

    // Portal collision check
    final portal = _portal;
    if (portal != null && portal.canTrigger(hero.position)) {
      _loadRoom(portal.destination);
      _pushHud(force: true);
      return;
    }

    // Battle room spawner
    if (currentRoom == RoomType.battle) {
      _battleElapsed += safeDt;
      _spawnTimer -= safeDt;
      if (_spawnTimer <= 0) {
        _spawnBattleMonster();
        _spawnTimer = _config.battleRoom.spawnIntervalSeconds;
      }
    }

    // Fast playhead-only update (zero full HUD rebuilds during attacks!)
    final nextProgress = combat.isAttacking ? combat.totalSwingProgress : 0.0;
    if ((nextProgress - swingProgressNotifier.value).abs() > 0.002 ||
        (nextProgress == 0.0 && swingProgressNotifier.value != 0.0)) {
      swingProgressNotifier.value = nextProgress;
    }

    // Event-driven HUD sync: rebuild full HUD only on discrete state changes
    // or gentle 4 Hz telemetry ticks when timers/DPS are actively ticking.
    _hudSyncAccum += safeDt;
    final stateHash = _computeHudStateHash();
    final hasContinuousTelemetry =
        currentRoom == RoomType.battle ||
        (_dummy != null &&
            (_dummy!.hp < _dummy!.maxHp || _dummy!.recentDps > 0.01));
    if (stateHash != _lastHudStateHash ||
        (hasContinuousTelemetry && _hudSyncAccum >= 0.25)) {
      _lastHudStateHash = stateHash;
      _hudSyncAccum = 0.0;
      hudNotifier.value = _buildHudSnapshot();
    }
  }

  int _computeHudStateHash() {
    return Object.hashAll([
      currentRoom,
      hero.hp.round(),
      _config.hero.movementMode,
      _config.hero.alwaysRun,
      movement.state,
      (_cameraZoom * 100).round(),
      combat.activeWeapon,
      combat.pendingWeapon,
      combat.phase,
      combat.comboCount,
      combat.isComboEligibleInHitWindow,
      combat.displayComboSequenceLength,
      combat.bufferedAttackCount,
      combat.lastTriggeredComboMove?.sequenceCode,
      combat.activeSwing?.repeatIndex,
      combat.lastFeedback,
      _trainingHitLogs.length,
      _trainingHitLogs.isEmpty ? 0 : _trainingHitLogs.first.id,
      _battleKills,
      _monsters.length,
      _battleSpawnCount,
      _bannerMessage,
    ]);
  }

  void _pushHud({required bool force}) {
    if (!isReady) return;
    if (force) {
      _lastHudStateHash = _computeHudStateHash();
      _hudSyncAccum = 0.0;
      swingProgressNotifier.value = combat.isAttacking
          ? combat.totalSwingProgress
          : 0.0;
      hudNotifier.value = _buildHudSnapshot();
    }
  }

  HudSnapshot _buildHudSnapshot() {
    if (!isReady) {
      return HudSnapshot(
        room: RoomType.training,
        heroHp: 250,
        heroMaxHp: 250,
        movementMode: _config.hero.movementMode,
        alwaysRun: _config.hero.alwaysRun,
        movementState: MovementState.idle,
        cameraZoom: _cameraZoom,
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
    }

    final nth = _config.combo.specialEveryNthHit;
    final nextAttackNumber = combat.comboCount + 2;
    final nextIsSpecial =
        combat.isAttacking &&
        combat.currentAttackDealtDamage &&
        !combat.comboWindowLockedOut &&
        (nextAttackNumber % nth == 0);

    return HudSnapshot(
      room: currentRoom,
      heroHp: hero.hp,
      heroMaxHp: hero.maxHp,
      movementMode: _config.hero.movementMode,
      alwaysRun: _config.hero.alwaysRun,
      movementState: movement.state,
      cameraZoom: _cameraZoom,
      activeWeapon: combat.activeWeapon,
      pendingWeapon: combat.pendingWeapon,
      phase: combat.phase,
      attackKind: combat.currentAttackKind,
      phaseProgress: combat.phaseProgress,
      totalSwingProgress: combat.totalSwingProgress,
      backDuration: combat.currentBackDuration,
      forwardDuration: combat.currentForwardDuration,
      hitDuration: combat.currentHitDuration,
      returnDuration: combat.currentReturnDuration,
      comboCount: combat.comboCount,
      speedMultiplier: combat.speedMultiplier,
      currentSwingDealtDamage:
          combat.currentAttackDealtDamage &&
          !combat.comboWindowLockedOut &&
          !combat.isInAutoRepeatBurst,
      nextComboIsSpecial: nextIsSpecial,
      comboSequence: combat.displayComboSequence,
      bufferedAttacks: combat.bufferedAttackKinds,
      lastTriggeredComboMove: combat.lastTriggeredComboTimer > 0
          ? combat.lastTriggeredComboMove
          : null,
      activeRepeatIndex: combat.activeSwing?.repeatIndex ?? 1,
      activeRepeatTotal: combat.activeSwing?.repeatTotal ?? 1,
      feedback: combat.lastFeedback,
      hitLogs: List.unmodifiable(_trainingHitLogs),
      dummyHp: _dummy?.hp ?? _config.trainingRoom.dummyHp,
      dummyMaxHp: _dummy?.maxHp ?? _config.trainingRoom.dummyHp,
      dummyDps: _dummy?.recentDps ?? 0.0,
      dummyRegenProgress: _dummy?.regenCountdownProgress ?? 1.0,
      battleElapsedSeconds: _battleElapsed,
      battleKills: _battleKills,
      battleAliveMonsters: _monsters.length,
      battleSpawnCount: _battleSpawnCount,
      nextSpawnInSeconds: math.max(0.0, _spawnTimer),
      bannerMessage: _bannerMessage,
    );
  }
}
