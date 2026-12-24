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
import 'components/ability_components.dart';
import 'components/damage_target.dart';
import 'components/dummy_monster.dart';
import 'components/enemy_monster.dart';
import 'components/energy_circle.dart';
import 'components/health_pack.dart';
import 'components/hero_component.dart';
import 'components/portal_component.dart';
import 'components/projectile_component.dart';
import 'components/race_track_component.dart';
import 'components/room_arena.dart';
import 'components/vfx_components.dart';
import 'sprite_bank.dart';

class HudSnapshot {
  const HudSnapshot({
    required this.room,
    required this.heroHp,
    required this.heroMaxHp,
    required this.heroEnergy,
    required this.heroMaxEnergy,
    required this.activeAbilitySet,
    required this.heroRedEnergy,
    required this.heroMaxRedEnergy,
    required this.fireShieldRemaining,
    required this.fireShieldMax,
    required this.fireShieldDurationRemaining,
    required this.controllableChakramPhase,
    required this.chakramHoverRemaining,
    required this.activeChakramCount,
    required this.fireSpiritActive,
    required this.fireSpiritProgress,
    required this.isSonicMoving,
    required this.kineticArmorDurationRemaining,
    required this.kineticArmorDamageReductionPercent,
    required this.overchargeDurationRemaining,
    required this.movementState,
    required this.currentSpeedPxPerSec,
    required this.peakSpeedPxPerSec,
    required this.speedRunMultiplier,
    required this.currentTurnRateDegPerSec,
    required this.currentMinTurnRadiusPx,
    required this.isOnRaceTrack,
    required this.raceTrackLayout,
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
  final double heroEnergy;
  final double heroMaxEnergy;
  final AbilitySetType activeAbilitySet;
  final double heroRedEnergy;
  final double heroMaxRedEnergy;
  final double fireShieldRemaining;
  final double fireShieldMax;
  final double fireShieldDurationRemaining;
  final ChakramPhase? controllableChakramPhase;
  final double chakramHoverRemaining;
  final int activeChakramCount;
  final bool fireSpiritActive;
  final double fireSpiritProgress;
  final bool isSonicMoving;
  final double kineticArmorDurationRemaining;
  final double kineticArmorDamageReductionPercent;
  final double overchargeDurationRemaining;

  bool get isFireShieldActive =>
      fireShieldRemaining > 0.0 && fireShieldDurationRemaining > 0.0;
  bool get isKineticArmorActive => kineticArmorDurationRemaining > 0.0;
  bool get isOverchargeActive => overchargeDurationRemaining > 0.0;
  bool get hasRedEnergy => activeAbilitySet == AbilitySetType.sonic;
  final MovementState movementState;
  final double currentSpeedPxPerSec;
  final double peakSpeedPxPerSec;
  final double speedRunMultiplier;
  final double currentTurnRateDegPerSec;
  final double currentMinTurnRadiusPx;
  final bool isOnRaceTrack;
  final RaceTrackLayout raceTrackLayout;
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
  final List<PortalComponent> _portals = [];
  DummyMonster? _dummy;
  EnergyCircleComponent? _energyCircle;
  RaceTrackComponent? _raceTrack;
  final List<EnemyMonster> _monsters = [];
  final List<HealthPackComponent> _healthPacks = [];
  final List<Component> _roomProps = [];
  final List<FireChakramComponent> _chakrams = [];
  FireSpiritComponent? _fireSpirit;

  List<HealthPackComponent> get activeHealthPacks =>
      List.unmodifiable(_healthPacks);
  List<FireChakramComponent> get activeChakrams => List.unmodifiable(_chakrams);
  FireSpiritComponent? get activeFireSpirit => _fireSpirit;
  EnergyCircleComponent? get energyCircle => _energyCircle;
  RaceTrackComponent? get raceTrack => _raceTrack;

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
  bool _isHoldingU = false;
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
    final rawW = hasLayout && size.x > 0 ? size.x : 1280.0;
    final rawH = hasLayout && size.y > 0 ? size.y : 720.0;
    final viewW = rawW / _cameraZoom;
    final viewH = rawH / _cameraZoom;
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
    final prevCircleRadius = _config.trainingRoom.energyCircleRadius;
    final prevCircleRegen = _config.trainingRoom.energyCircleRegenPerSecond;
    final prevRaceLayout = _config.raceTrack.layout;
    final prevRaceW = _config.raceTrack.width;
    final prevRaceH = _config.raceTrack.height;
    final prevRaceVertLen = _config.raceTrack.verticalTrackLength;
    final prevRaceHalfW = _config.raceTrack.trackHalfWidth;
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
          (prevTrainingH - updated.trainingRoom.height).abs() > 1.0 ||
          (prevCircleRadius - updated.trainingRoom.energyCircleRadius).abs() >
              0.5 ||
          (prevCircleRegen - updated.trainingRoom.energyCircleRegenPerSecond)
                  .abs() >
              0.1) {
        _loadRoom(RoomType.training, preserveHeroFraction: true);
      }
    } else if (currentRoom == RoomType.raceTrack) {
      if (prevRaceLayout != updated.raceTrack.layout ||
          (prevRaceW - updated.raceTrack.width).abs() > 1.0 ||
          (prevRaceH - updated.raceTrack.height).abs() > 1.0 ||
          (prevRaceVertLen - updated.raceTrack.verticalTrackLength).abs() >
              1.0 ||
          (prevRaceHalfW - updated.raceTrack.trackHalfWidth).abs() > 0.5) {
        _loadRoom(
          RoomType.raceTrack,
          preserveHeroFraction: prevRaceLayout == updated.raceTrack.layout,
        );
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
      _isHoldingU = false;
      _heldPhysical.clear();
      _heldLogical.clear();
      if (isReady) {
        hero.stopSonicRun();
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
    for (final p in _portals) {
      p.removeFromParent();
    }
    _portals.clear();
    _dummy?.removeFromParent();
    _dummy = null;
    _energyCircle?.removeFromParent();
    _energyCircle = null;
    _raceTrack?.removeFromParent();
    _raceTrack = null;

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

    for (final c in _chakrams) {
      c.removeFromParent();
    }
    _chakrams.clear();

    _fireSpirit?.removeFromParent();
    _fireSpirit = null;

    for (final child in world.children.toList()) {
      if (child is EnemyProjectile ||
          child is FireBurstVfx ||
          child is SonicBurstVfx) {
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
    _isHoldingU = false;
    combat.resetAll();
    movement.reset();
    hero.restoreFullHp();
    movement.peakSpeed = 0.0;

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

      final battlePortal = PortalComponent(
        worldPos: Vector2(w * 0.20, h * 0.50),
        destination: RoomType.battle,
        sprites: sprites,
        visibleRectGetter: () => _visibleWorldRect,
      );
      _portals.add(battlePortal);
      world.add(battlePortal);

      final racePortal = PortalComponent(
        worldPos: Vector2(w * 0.20, h * 0.72),
        destination: RoomType.raceTrack,
        sprites: sprites,
        visibleRectGetter: () => _visibleWorldRect,
      );
      _portals.add(racePortal);
      world.add(racePortal);

      final circle = EnergyCircleComponent(
        worldPos: Vector2(w * 0.44, h * 0.68),
        radius: _config.trainingRoom.energyCircleRadius,
        regenPerSecond: _config.trainingRoom.energyCircleRegenPerSecond,
        visibleRectGetter: () => _visibleWorldRect,
      );
      _energyCircle = circle;
      world.add(circle);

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
    } else if (target == RoomType.raceTrack) {
      final layout = _config.raceTrack.layout;
      final isVertical = layout == RaceTrackLayout.vertical20k;
      final w = isVertical ? 2200.0 : _config.raceTrack.width;
      final h = isVertical
          ? (_config.raceTrack.verticalTrackLength + 800.0)
          : _config.raceTrack.height;

      final arena = RoomArena(
        roomType: RoomType.raceTrack,
        arenaWidth: w,
        arenaHeight: h,
        sprites: sprites,
        obstacles: const [],
        visibleRectGetter: () => _visibleWorldRect,
      );
      _arena = arena;
      world.add(arena);

      final track = RaceTrackComponent(
        arenaWidth: w,
        arenaHeight: h,
        trackHalfWidth: _config.raceTrack.trackHalfWidth,
        visibleRectGetter: () => _visibleWorldRect,
        layout: layout,
      );
      _raceTrack = track;
      world.add(track);

      // Return portal sits safely off-track near the start line (and finish line on 20k straight!)
      if (isVertical) {
        final startReturnPortal = PortalComponent(
          worldPos: Vector2(w * 0.5 - _config.raceTrack.trackHalfWidth - 150.0, h - 400.0),
          destination: RoomType.training,
          sprites: sprites,
          visibleRectGetter: () => _visibleWorldRect,
        );
        final finishReturnPortal = PortalComponent(
          worldPos: Vector2(w * 0.5 - _config.raceTrack.trackHalfWidth - 150.0, 400.0),
          destination: RoomType.training,
          sprites: sprites,
          visibleRectGetter: () => _visibleWorldRect,
        );
        _portals.addAll([startReturnPortal, finishReturnPortal]);
        world.add(startReturnPortal);
        world.add(finishReturnPortal);
      } else {
        final returnPortal = PortalComponent(
          worldPos: Vector2(w * 0.32, h * 0.66),
          destination: RoomType.training,
          sprites: sprites,
          visibleRectGetter: () => _visibleWorldRect,
        );
        _portals.add(returnPortal);
        world.add(returnPortal);
      }

      if (oldRel != null) {
        hero.position.setFrom(
          arena.resolveMovement(
            Vector2(oldRel.x * w, oldRel.y * h),
            hero.hitboxRadius,
          ),
        );
      } else {
        final startDir = isVertical ? Direction8.north : Direction8.east;
        hero.position.setFrom(track.startLinePosition);
        combat.facing = startDir;
        movement.reset(facingAngleRadians: track.startHeadingRadians);
      }
      _showBanner(
        isVertical
            ? '20k Vertical Track — Carve turns (W+A / W+D) in a wave to build speed! Going straight decays speed; S brakes fast!'
            : 'Technical Circuit — Carve turns to accelerate; higher speed slows turning! Press opposite direction to brake rapidly!',
        4.2,
      );
    } else {
      // Battle Room: sized by cameraSizeMultiplier (default 2.0x camera size)
      final battleSize = computeBattleArenaSize(size);
      final w = battleSize.x;
      final h = battleSize.y;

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
      _portals.add(portal);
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

  /// Computes the Battle Pit arena dimensions for a given camera viewport size.
  Vector2 computeBattleArenaSize(Vector2 viewportSize) {
    final camW = viewportSize.x > 200 ? viewportSize.x : 1200.0;
    final camH = viewportSize.y > 200 ? viewportSize.y : 720.0;
    final mult = _config.battleRoom.cameraSizeMultiplier;
    return Vector2(math.max(1200.0, camW * mult), math.max(800.0, camH * mult));
  }

  RoomArena? get activeArena => _arena;
  void setBattleArenaForTest(RoomArena arena) {
    _arena = arena;
    currentRoom = RoomType.battle;
  }

  List<EnemyMonster> get activeMonsters => _monsters;

  /// Spawns the current wave count of Battle Pit monsters based on elapsed time
  /// (e.g. 1 monster during 0-2 min, 2 monsters at 2+ min, +1 every 2 min).
  int spawnBattleWave({double? elapsedSecondsOverride}) {
    final elapsed = elapsedSecondsOverride ?? _battleElapsed;
    final count = _config.battleRoom.monstersPerSpawnAt(elapsed);
    var spawned = 0;
    for (var i = 0; i < count; i++) {
      if (_spawnBattleMonster()) {
        spawned += 1;
      } else {
        break;
      }
    }
    return spawned;
  }

  bool _spawnBattleMonster() {
    final arena = _arena;
    if (arena == null) return false;
    if (_monsters.length >= _config.battleRoom.maxActiveMonsters) return false;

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
        hero.restoreEnergy(_config.abilities.energyOnKill, showPopup: true);
        maybeDropHealthPackAt(m.position);
      },
      hpMultiplier: hpMult,
      damageMultiplier: dmgMult,
      speedMultiplier: spdMult,
      tierNumber: tier + 1,
    );

    _monsters.add(monster);
    world.add(monster);
    return true;
  }

  /// Rolls against `battleRoom.monsterDropChance` (default 30%) and spawns either
  /// a collectible Health pack (`healDropSharePercent`, default 75%) or Energy pack
  /// (remaining 25%) at [worldPos] in the Battle Room.
  HealthPackComponent? maybeDropHealthPackAt(
    Vector2 worldPos, {
    double? rollOverride,
    double? typeRollOverride,
  }) {
    if (currentRoom != RoomType.battle) return null;
    final bCfg = _config.battleRoom;
    final chance = bCfg.monsterDropChance;
    if (chance <= 0.0) return null;
    final roll = rollOverride ?? _rng.nextDouble();
    if (roll >= chance) return null;

    final typeRoll = typeRollOverride ?? _rng.nextDouble();
    final healShare = (bCfg.healDropSharePercent / 100.0).clamp(0.0, 1.0);
    final kind = typeRoll < healShare
        ? DropPickupKind.health
        : DropPickupKind.energy;

    final dropPos = _arena != null
        ? _arena!.resolveMovement(worldPos, 18.0)
        : worldPos.clone();

    final pack = HealthPackComponent(
      worldPos: dropPos,
      kind: kind,
      visibleRectGetter: () => _visibleWorldRect,
      heroPosGetter: () => hero.position,
      heroRadiusGetter: () => hero.hitboxRadius,
      onTryCollect: (collected) {
        final gained = collected.kind == DropPickupKind.health
            ? hero.healPercentOfMaxHp(
                _config.battleRoom.healthPackHealPercent,
              )
            : hero.restorePercentOfMaxEnergy(
                _config.battleRoom.energyPackRestorePercent,
              );
        if (gained > 0.0) {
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
      _isHoldingU = false;
      _heldPhysical.clear();
      _heldLogical.clear();
      if (isReady) {
        hero.stopSonicRun();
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

    if (event is KeyUpEvent && isReady) {
      if (phys == PhysicalKeyboardKey.keyU || log == LogicalKeyboardKey.keyU) {
        _isHoldingU = false;
        hero.stopSonicRun();
        _pushHud(force: true);
        return KeyEventResult.handled;
      }
    }

    if (event is KeyDownEvent && isReady) {
      if (phys == PhysicalKeyboardKey.f1 || log == LogicalKeyboardKey.f1) {
        switchAbilitySet(AbilitySetType.fire);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.f2 || log == LogicalKeyboardKey.f2) {
        switchAbilitySet(AbilitySetType.sonic);
        return KeyEventResult.handled;
      }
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
      if (phys == PhysicalKeyboardKey.keyU || log == LogicalKeyboardKey.keyU) {
        _isHoldingU = true;
        useAbilitySlot(AbilitySlot.fireChakram, holdU: true);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.keyI || log == LogicalKeyboardKey.keyI) {
        useAbilitySlot(AbilitySlot.fireSpirit);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.keyO || log == LogicalKeyboardKey.keyO) {
        useAbilitySlot(AbilitySlot.fireEnsnare);
        return KeyEventResult.handled;
      }
      if (phys == PhysicalKeyboardKey.keyP || log == LogicalKeyboardKey.keyP) {
        useAbilitySlot(AbilitySlot.fireShield);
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

  void triggerAbilityFromUi(AbilitySlot slot) {
    if (!isReady) return;
    audio.unlock();
    useAbilitySlot(slot, holdU: false);
  }

  /// Switches between F1 (Fire) and F2 (Sonic Redline) ability sets.
  /// Only allowed inside the Training Room; locked during Battle Pit.
  bool switchAbilitySet(AbilitySetType target) {
    if (!isReady) return false;
    if (currentRoom != RoomType.training) {
      _showBanner('Ability set switching is only allowed in the Training Room!', 2.2);
      world.add(
        FloatingTextComponent(
          worldPos: hero.position + Vector2(0, -86),
          text: 'LOCKED IN BATTLE PIT',
          color: const Color(0xFFF87171),
          fontSize: 13.0,
          duration: 0.75,
        ),
      );
      _pushHud(force: true);
      return false;
    }
    if (hero.activeAbilitySet == target) return true;

    // Clear previous set's active projectiles, buffs, and red energy cleanly
    for (final c in _chakrams) {
      c.removeFromParent();
    }
    _chakrams.clear();
    _fireSpirit?.removeFromParent();
    _fireSpirit = null;
    _isHoldingU = false;

    hero.clearAllAbilityBuffs();
    hero.activeAbilitySet = target;

    world.add(
      FloatingTextComponent(
        worldPos: hero.position + Vector2(0, -90),
        text: 'SET [${target.keyLabel}]: ${target.label.toUpperCase()}',
        color: target == AbilitySetType.sonic
            ? const Color(0xFF38BDF8)
            : const Color(0xFFFB923C),
        fontSize: 14.5,
        duration: 0.85,
      ),
    );
    _pushHud(force: true);
    return true;
  }

  /// Training Room helper to immediately fill Redline energy to 100 in F2 set.
  void fillRedEnergyInTraining() {
    if (!isReady) return;
    if (currentRoom != RoomType.training || !hero.hasRedEnergy) return;
    hero.fillRedEnergy();
    _pushHud(force: true);
  }

  bool useAbilitySlot(AbilitySlot slot, {bool holdU = false}) {
    if (!isReady) return false;
    if (hero.activeAbilitySet == AbilitySetType.fire) {
      switch (slot) {
        case AbilitySlot.fireChakram:
          return useFireChakram();
        case AbilitySlot.fireSpirit:
          return useFireSpirit();
        case AbilitySlot.fireEnsnare:
          return useFireChain();
        case AbilitySlot.fireShield:
          return useFireShield();
      }
    } else {
      switch (slot) {
        case AbilitySlot.fireChakram:
          return useUltraSonicDash(holdU: holdU);
        case AbilitySlot.fireSpirit:
          return useUltraSonicClap();
        case AbilitySlot.fireEnsnare:
          return useKineticArmor();
        case AbilitySlot.fireShield:
          return useOvercharge();
      }
    }
  }

  double get _currentScreenLength =>
      _visibleWorldRect.width > 100.0 ? _visibleWorldRect.width : 1280.0;

  double _resolveAbilityAimAngle() {
    return combat.isAttacking
        ? combat.facingAngleRadians
        : movement.facingAngleRadians;
  }

  FireChakramComponent? get _controllableChakram {
    for (var i = _chakrams.length - 1; i >= 0; i--) {
      final c = _chakrams[i];
      if (c.phase == ChakramPhase.outbound || c.phase == ChakramPhase.hovering) {
        return c;
      }
    }
    return null;
  }

  /// Ability P (F1): Fire Shield — 20 energy, 30 DPS in sword radius, absorbs 300 dmg for 20s.
  /// Pressing P again refreshes duration & restores the 300 barrier for 20 energy.
  bool useFireShield() {
    if (!isReady) return false;
    final cost = _config.abilities.fireShield.energyCost;
    if (!hero.trySpendEnergy(cost)) {
      _pushHud(force: true);
      return false;
    }
    hero.activateFireShield();
    _pushHud(force: true);
    return true;
  }

  /// Ability U (F1): Fire Chakram — 10 energy on throw (0 energy on stop/return).
  /// - If a chakram is flying outbound: stops in place for 5s (0 energy).
  /// - If a chakram is hovering: flies back to player immediately (0 energy).
  /// - If a chakram is returning: blocked (cannot throw again until it returns!).
  /// - Otherwise (no active chakram): throws a new chakram dealing 5% max HP/s
  ///   (or 10% max HP/s to enemies caught by Fire Ensnare).
  bool useFireChakram() {
    if (!isReady) return false;
    if (_chakrams.isNotEmpty) {
      final active = _chakrams.first;
      if (active.phase == ChakramPhase.outbound) {
        active.stopAndHover();
        _pushHud(force: true);
        return true;
      }
      if (active.phase == ChakramPhase.hovering) {
        active.startReturn();
        _pushHud(force: true);
        return true;
      }
      // Still returning to the hero — cannot fire again until it is back!
      return false;
    }

    final cfg = _config.abilities.fireChakram;
    if (!hero.trySpendEnergy(cfg.energyCost)) {
      _pushHud(force: true);
      return false;
    }

    final chakram = FireChakramComponent(
      origin: hero.position.clone(),
      directionAngle: _resolveAbilityAimAngle(),
      speed: _config.hero.runSpeed * cfg.speedRunMultiplier,
      radius: _config.hero.hitboxRadius * cfg.radiusHeroMultiplier,
      maxDistance: _currentScreenLength * cfg.maxDistanceScreenFraction,
      damageMaxHpPercentPerSecond: cfg.damageMaxHpPercentPerSecond,
      ensnaredDamageMaxHpPercentPerSecond:
          cfg.ensnaredDamageMaxHpPercentPerSecond,
      hoverDurationSeconds: cfg.hoverDurationSeconds,
      sprites: sprites,
      heroPosGetter: () => hero.position,
      heroRadiusGetter: () => hero.hitboxRadius,
      targetsGetter: () => hero.targetsGetter(),
      onFinished: (done) {
        _chakrams.remove(done);
        _pushHud(force: true);
      },
    );
    _chakrams.add(chakram);
    world.add(chakram);
    _pushHud(force: true);
    return true;
  }

  /// Ability O: Fire Chain — 25 energy, roots & slows attack speed by 50% + 100 DPS
  /// for 2s around the player AND around the active Fire Spirit simultaneously!
  bool useFireChain() {
    if (!isReady) return false;
    final cfg = _config.abilities.fireChain;
    if (!hero.trySpendEnergy(cfg.energyCost)) {
      _pushHud(force: true);
      return false;
    }

    final chainRadius = _config.sword.range * cfg.radiusSwordRangeMultiplier;
    final centers = <Vector2>[hero.position.clone()];
    final spirit = _fireSpirit;
    if (spirit != null && spirit.isActive) {
      centers.add(spirit.position.clone());
    }

    for (final center in centers) {
      world.add(
        FireBurstVfx(
          origin: center,
          radius: chainRadius,
          sprites: sprites,
          duration: 0.45,
          showChainSpokes: true,
        ),
      );
    }

    for (final target in hero.targetsGetter()) {
      if (!target.isTargetAlive) continue;
      Vector2? nearestCenter;
      var bestDistSq = double.infinity;
      final hitRange = chainRadius + target.bodyRadius;
      final hitRangeSq = hitRange * hitRange;
      for (final center in centers) {
        final dSq = center.distanceToSquared(target.position);
        if (dSq <= hitRangeSq && dSq < bestDistSq) {
          bestDistSq = dSq;
          nearestCenter = center;
        }
      }
      if (nearestCenter != null) {
        target.applyFireChain(
          durationSeconds: cfg.durationSeconds,
          damagePerSecond: cfg.damagePerSecond,
          attackSpeedMultiplier: cfg.attackSpeedMultiplier,
          anchorPos: nearestCenter,
        );
      }
    }

    _pushHud(force: true);
    return true;
  }

  /// Ability P: Fire Spirit — 15 energy to summon (0 energy to teleport).
  /// Sends a spirit at run speed for 0.5 screen dealing 50 DPS. Pressing P while
  /// active teleports the hero safely to the spirit's position and consumes it.
  bool useFireSpirit() {
    if (!isReady) return false;
    final existing = _fireSpirit;
    if (existing != null && existing.isActive) {
      final departurePos = hero.position.clone();
      final targetPos = existing.position.clone();
      existing.removeFromParent();
      _fireSpirit = null;

      world.add(
        FireBurstVfx(
          origin: departurePos,
          radius: 58.0,
          sprites: sprites,
          duration: 0.34,
        ),
      );

      final resolvedDest = _arena != null
          ? _arena!.resolveMovement(targetPos, hero.hitboxRadius)
          : targetPos;
      hero.position.setFrom(resolvedDest);
      hero.priority = hero.position.y.round();
      _syncCameraAndVisibleRect();

      world.add(
        FireBurstVfx(
          origin: hero.position.clone(),
          radius: 68.0,
          sprites: sprites,
          duration: 0.38,
          accentColor: const Color(0xFFFDE047),
        ),
      );
      world.add(
        FloatingTextComponent(
          worldPos: hero.position + Vector2(0, -84),
          text: 'TELEPORT!',
          color: const Color(0xFFFDE047),
          fontSize: 14.0,
          duration: 0.65,
        ),
      );
      _pushHud(force: true);
      return true;
    }

    final cfg = _config.abilities.fireSpirit;
    if (!hero.trySpendEnergy(cfg.energyCost)) {
      _pushHud(force: true);
      return false;
    }

    final spirit = FireSpiritComponent(
      origin: hero.position.clone(),
      directionAngle: _resolveAbilityAimAngle(),
      speed: _config.hero.runSpeed * cfg.speedRunMultiplier,
      radius: _config.hero.hitboxRadius * cfg.radiusHeroMultiplier,
      maxDistance: _currentScreenLength * cfg.maxDistanceScreenFraction,
      damagePerSecond: cfg.damagePerSecond,
      sprites: sprites,
      targetsGetter: () => hero.targetsGetter(),
      onExpired: (expired) {
        if (identical(_fireSpirit, expired)) {
          _fireSpirit = null;
          _pushHud(force: true);
        }
      },
    );
    _fireSpirit = spirit;
    world.add(spirit);
    _pushHud(force: true);
    return true;
  }

  /// F2 Ability U: Ultra Sonic Dash — 10 energy, +2 red energy.
  /// Dashes 1.5x normal dash distance at 5x normal dash speed, pushing back
  /// bumped enemies. Holding U transitions into 2.5x run speed Sonic Run (1 EN/s).
  bool useUltraSonicDash({bool holdU = false}) {
    if (!isReady || hero.activeAbilitySet != AbilitySetType.sonic) return false;
    final dashCfg = _config.abilities.sonicSet.ultraSonicDash;
    if (!hero.trySpendEnergy(dashCfg.energyCost)) {
      _pushHud(force: true);
      return false;
    }

    final held = _currentHeldWasd;
    final aimAngle = held != null ? held.angleRadians : _resolveAbilityAimAngle();
    hero.startUltraSonicDash(aimAngleRadians: aimAngle, holdU: holdU);
    _pushHud(force: true);
    return true;
  }

  /// F2 Ability I: Ultra Sonic Clap — 20 energy, +4 red energy.
  /// Disorients enemies in spear attack radius for 4s (cannot move, +50% dmg taken).
  bool useUltraSonicClap() {
    if (!isReady || hero.activeAbilitySet != AbilitySetType.sonic) return false;
    final clapCfg = _config.abilities.sonicSet.ultraSonicClap;
    if (!hero.trySpendEnergy(clapCfg.energyCost)) {
      _pushHud(force: true);
      return false;
    }

    hero.addRedEnergy(clapCfg.redEnergyGain);

    final clapRadius =
        _config.spear.range * clapCfg.radiusSpearRangeMultiplier;
    world.add(
      SonicBurstVfx(
        origin: hero.position.clone(),
        radius: clapRadius,
        sprites: sprites,
        duration: 0.44,
        accentColor: const Color(0xFF38BDF8),
      ),
    );

    for (final target in hero.targetsGetter()) {
      if (!target.isTargetAlive) continue;
      final hitRange = clapRadius + target.bodyRadius;
      if (hero.position.distanceToSquared(target.position) <=
          hitRange * hitRange) {
        target.applyDisorient(
          durationSeconds: clapCfg.durationSeconds,
          damageTakenMultiplier: clapCfg.damageTakenMultiplier,
        );
      }
    }

    _pushHud(force: true);
    return true;
  }

  /// F2 Ability O: Kinetic Armor — 30 energy, 20s duration (refreshable).
  /// Reduces incoming damage by (redEnergy / maxRedEnergy) * 80%, gains +1 red
  /// energy on hit, and +1 extra red energy per enemy bumped by Sonic Dash (U).
  bool useKineticArmor() {
    if (!isReady || hero.activeAbilitySet != AbilitySetType.sonic) return false;
    final armorCfg = _config.abilities.sonicSet.kineticArmor;
    if (!hero.trySpendEnergy(armorCfg.energyCost)) {
      _pushHud(force: true);
      return false;
    }

    hero.activateKineticArmor();
    _pushHud(force: true);
    return true;
  }

  /// F2 Ability P: Overcharge — 30 energy, requires >= 95 red energy (cannot re-cast while active).
  /// +100% move speed & +100% attack speed for 30s, locks red energy at 100, then resets to 0.
  bool useOvercharge() {
    if (!isReady || hero.activeAbilitySet != AbilitySetType.sonic) return false;
    if (hero.isOverchargeActive) return false;

    final ocCfg = _config.abilities.sonicSet.overcharge;
    if (hero.redEnergy + 1e-6 < ocCfg.minRedEnergyRequired) {
      world.add(
        FloatingTextComponent(
          worldPos: hero.position + Vector2(0, -82),
          text: 'NEED ${ocCfg.minRedEnergyRequired.round()} RED ENERGY',
          color: const Color(0xFFF87171),
          fontSize: 13.0,
          duration: 0.70,
        ),
      );
      _pushHud(force: true);
      return false;
    }

    if (!hero.trySpendEnergy(ocCfg.energyCost)) {
      _pushHud(force: true);
      return false;
    }

    hero.activateOvercharge();
    _pushHud(force: true);
    return true;
  }

  /// Resets the speedometer peak speed readout.
  void resetPeakSpeed() {
    if (!isReady) return;
    movement.resetPeakSpeed();
    _pushHud(force: true);
  }

  /// Switches between 20k Vertical Straight and Technical Circuit on the Race Track.
  void switchRaceTrackLayout(RaceTrackLayout layout) {
    if (_config.raceTrack.layout == layout) return;
    _config = _config.copyWith(
      raceTrack: _config.raceTrack.copyWith(layout: layout),
    );
    if (isReady && currentRoom == RoomType.raceTrack) {
      _loadRoom(RoomType.raceTrack, preserveHeroFraction: false);
      _pushHud(force: true);
    } else {
      _pushHud(force: true);
    }
  }

  /// Resets the hero cleanly back to the Race Track start line with zero speed.
  void resetHeroToTrackStart() {
    if (!isReady || _raceTrack == null) return;
    final track = _raceTrack!;
    final startDir = _config.raceTrack.layout == RaceTrackLayout.vertical20k
        ? Direction8.north
        : Direction8.east;
    hero.position.setFrom(track.startLinePosition);
    combat.facing = startDir;
    movement.reset(facingAngleRadians: track.startHeadingRadians);
    movement.peakSpeed = 0.0;
    _syncCameraAndVisibleRect();
    _pushHud(force: true);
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

    final circle = _energyCircle;
    final inEnergyCircle =
        circle != null && circle.containsPosition(hero.position);
    if (circle != null) {
      circle.isHeroInside = inEnergyCircle;
    }

    final track = _raceTrack;
    final bool isOffTrack =
        track != null && !track.isOnTrack(hero.position);

    hero.stepHero(
      safeDt,
      heldWasd: _currentHeldWasd,
      heldWasdMask: _currentHeldWasdMask,
      energyRegenOverridePerSecond: inEnergyCircle
          ? circle.regenPerSecond
          : null,
      holdSonicU: _isHoldingU && hero.activeAbilitySet == AbilitySetType.sonic,
      isOffTrack: isOffTrack,
    );

    // Keep hero dead-center on camera every single frame (Diablo 2 style)
    _syncCameraAndVisibleRect();

    // Portal collision check
    for (final portal in _portals) {
      if (portal.canTrigger(hero.position)) {
        _loadRoom(portal.destination);
        _pushHud(force: true);
        return;
      }
    }

    // Battle room spawner
    if (currentRoom == RoomType.battle) {
      _battleElapsed += safeDt;
      _spawnTimer -= safeDt;
      if (_spawnTimer <= 0) {
        spawnBattleWave();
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
        currentRoom == RoomType.raceTrack ||
        movement.currentSpeed > 1.0 ||
        hero.energy < hero.maxEnergy ||
        hero.redEnergy > 0.0 ||
        hero.isFireShieldActive ||
        hero.isKineticArmorActive ||
        hero.isOverchargeActive ||
        hero.isSonicMoving ||
        _chakrams.isNotEmpty ||
        _fireSpirit != null ||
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
      hero.energy.floor(),
      hero.activeAbilitySet,
      hero.redEnergy.floor(),
      hero.fireShieldRemaining.round(),
      hero.fireShieldDurationRemaining.ceil(),
      hero.isSonicMoving,
      hero.kineticArmorDurationRemaining.ceil(),
      hero.overchargeDurationRemaining.ceil(),
      _controllableChakram?.phase,
      _chakrams.length,
      _fireSpirit != null,
      movement.state,
      hero.currentMoveSpeed.round(),
      movement.peakSpeed.round(),
      movement.currentTurnRateDegreesPerSecond.round(),
      movement.currentMinTurnRadiusPx.isFinite
          ? movement.currentMinTurnRadiusPx.round()
          : -1,
      _raceTrack == null || _raceTrack!.isOnTrack(hero.position),
      _config.raceTrack.layout,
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
        heroEnergy: _config.abilities.maxEnergy,
        heroMaxEnergy: _config.abilities.maxEnergy,
        activeAbilitySet: AbilitySetType.fire,
        heroRedEnergy: 0,
        heroMaxRedEnergy: _config.abilities.sonicSet.maxRedEnergy,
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
        movementState: MovementState.idle,
        currentSpeedPxPerSec: 0,
        peakSpeedPxPerSec: 0,
        speedRunMultiplier: 0,
        currentTurnRateDegPerSec: 0,
        currentMinTurnRadiusPx: _config.hero.hitboxRadius,
        isOnRaceTrack: true,
        raceTrackLayout: _config.raceTrack.layout,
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

    final controllableChakram = _controllableChakram;
    final spirit = _fireSpirit;

    return HudSnapshot(
      room: currentRoom,
      heroHp: hero.hp,
      heroMaxHp: hero.maxHp,
      heroEnergy: hero.energy,
      heroMaxEnergy: hero.maxEnergy,
      activeAbilitySet: hero.activeAbilitySet,
      heroRedEnergy: hero.redEnergy,
      heroMaxRedEnergy: hero.maxRedEnergy,
      fireShieldRemaining: hero.fireShieldRemaining,
      fireShieldMax: hero.fireShieldMax,
      fireShieldDurationRemaining: hero.fireShieldDurationRemaining,
      controllableChakramPhase: controllableChakram?.phase,
      chakramHoverRemaining: controllableChakram?.hoverRemaining ?? 0.0,
      activeChakramCount: _chakrams.length,
      fireSpiritActive: spirit != null && spirit.isActive,
      fireSpiritProgress: spirit?.progress ?? 0.0,
      isSonicMoving: hero.isSonicMoving,
      kineticArmorDurationRemaining: hero.kineticArmorDurationRemaining,
      kineticArmorDamageReductionPercent:
          hero.kineticArmorDamageReductionFraction * 100.0,
      overchargeDurationRemaining: hero.overchargeDurationRemaining,
      movementState: movement.state,
      currentSpeedPxPerSec: hero.currentMoveSpeed,
      peakSpeedPxPerSec: movement.peakSpeed,
      speedRunMultiplier:
          hero.currentMoveSpeed / math.max(1.0, _config.hero.runSpeed),
      currentTurnRateDegPerSec: movement.currentTurnRateDegreesPerSecond,
      currentMinTurnRadiusPx: movement.currentMinTurnRadiusPx,
      isOnRaceTrack:
          _raceTrack == null || _raceTrack!.isOnTrack(hero.position),
      raceTrackLayout: _config.raceTrack.layout,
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
