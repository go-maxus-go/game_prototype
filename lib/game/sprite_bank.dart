import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flame/cache.dart';
import 'package:flame/components.dart';

import '../config/game_config.dart';

enum KnightSheet {
  idle('knight/Idle.png'),
  walk('knight/Walk.png'),
  run('knight/Run.png'),
  roll('knight/Rolling.png'),
  melee('knight/Melee.png'),
  melee2('knight/Melee2.png'),
  meleeSpin('knight/MeleeSpin.png'),
  special1('knight/Special1.png'),
  pummel('knight/Pummel.png'),
  meleeRun('knight/MeleeRun.png'),
  takeDamage('knight/TakeDamage.png');

  const KnightSheet(this.assetPath);
  final String assetPath;
}

enum GoblinSheet {
  idle('monsters/yellow_goblin/Idle.png'),
  walk('monsters/yellow_goblin/Walk.png'),
  run('monsters/yellow_goblin/Run.png'),
  attack('monsters/yellow_goblin/Attack.png'),
  hit('monsters/yellow_goblin/Hit.png'),
  death('monsters/yellow_goblin/Death.png');

  const GoblinSheet(this.assetPath);
  final String assetPath;
}

enum GoblinThrowerSheet {
  idle('monsters/goblin_thrower/Idle.png'),
  walk('monsters/goblin_thrower/Walk.png'),
  run('monsters/goblin_thrower/Run.png'),
  attack('monsters/goblin_thrower/Attack.png'),
  hit('monsters/goblin_thrower/Hit.png'),
  death('monsters/goblin_thrower/Death.png');

  const GoblinThrowerSheet(this.assetPath);
  final String assetPath;
}

class SpriteBank {
  SpriteBank(this._images);

  final Images _images;

  final Map<KnightSheet, ui.Image> _knightImages = {};
  final Map<GoblinSheet, ui.Image> _goblinImages = {};
  final Map<GoblinThrowerSheet, ui.Image> _goblinThrowerImages = {};
  bool _isLoaded = false;
  bool get isLoaded => _isLoaded;
  bool get hasGoblinSprites =>
      _goblinImages.length == GoblinSheet.values.length;
  ui.Image goblinImage(GoblinSheet sheet) => _goblinImages[sheet]!;
  void setGoblinImageForTest(GoblinSheet sheet, ui.Image image) {
    _goblinImages[sheet] = image;
  }

  bool get hasGoblinThrowerSprites =>
      _goblinThrowerImages.length == GoblinThrowerSheet.values.length;
  ui.Image goblinThrowerImage(GoblinThrowerSheet sheet) =>
      _goblinThrowerImages[sheet]!;
  void setGoblinThrowerImageForTest(GoblinThrowerSheet sheet, ui.Image image) {
    _goblinThrowerImages[sheet] = image;
  }
  late final ui.Image stoneGround;
  late final ui.Image grass;
  late final ui.Image wall;
  late final ui.Image props;

  late final ui.Image demonSheet;
  late final ui.Image ogreIdleSheet;
  late final ui.Image ogreWalkSheet;
  late final ui.Image ogreAttackSheet;
  late final ui.Image witchSheet;
  late final ui.Image treantSheet;

  late final ui.Image explosionSheet;
  late final ui.Image pulseSheet;
  late final ui.Image hitSparkSheet;
  late final ui.Image fireRingSheet;
  late final ui.Image fireFlameSheet;
  late final ui.Image fireSpiritSheet;
  late final ui.Image energyShieldSheet;
  late final ui.Image electroShockSheet;
  late final ui.Image energySmackSheet;

  // Pre-baked seamless repeating floor shaders (1 draw call for any arena size!)
  late final ui.Image _trainingFloorTile;
  late final ui.Image _battleFloorTile;
  late final ui.Image _raceFloorTile;
  late final ui.Paint trainingFloorPaint;
  late final ui.Paint battleFloorPaint;
  late final ui.Paint raceFloorPaint;

  // Pre-sliced prop sprites from TX Props.png
  late final Sprite portalPadSprite;
  late final Sprite tallPillarSprite;
  late final Sprite brokenPillarSprite;
  late final Sprite statueSprite;
  late final Sprite crateSprite;
  late final Sprite barrelSprite;
  late final Sprite brazierSprite;
  late final Sprite boulderSprite;

  Future<void> loadAll() async {
    for (final sheet in KnightSheet.values) {
      _knightImages[sheet] = await _images.load(sheet.assetPath);
    }
    for (final sheet in GoblinSheet.values) {
      _goblinImages[sheet] = await _images.load(sheet.assetPath);
    }
    for (final sheet in GoblinThrowerSheet.values) {
      _goblinThrowerImages[sheet] = await _images.load(sheet.assetPath);
    }
    stoneGround = await _images.load('env/stone_ground.png');
    grass = await _images.load('env/grass.png');
    wall = await _images.load('env/wall.png');
    props = await _images.load('env/props.png');

    demonSheet = await _images.load('monsters/demon.png');
    ogreIdleSheet = await _images.load('monsters/ogre-idle.png');
    ogreWalkSheet = await _images.load('monsters/ogre-walk.png');
    ogreAttackSheet = await _images.load('monsters/ogre-attack.png');
    witchSheet = await _images.load('monsters/witch.png');
    treantSheet = await _images.load('monsters/treant.png');

    explosionSheet = await _images.load('vfx/explosion.png');
    pulseSheet = await _images.load('vfx/pulse.png');
    hitSparkSheet = await _images.load('vfx/hit_spark.png');
    fireRingSheet = await _images.load('vfx/fire_ring_sheet.png');
    fireFlameSheet = await _images.load('vfx/fire_flame_sheet.png');
    fireSpiritSheet = await _images.load('vfx/fire_spirit_sheet.png');
    energyShieldSheet = await _images.load('vfx/energy_shield.png');
    electroShockSheet = await _images.load('vfx/electro_shock.png');
    energySmackSheet = await _images.load('vfx/energy_smack.png');

    portalPadSprite = Sprite(
      props,
      srcPosition: Vector2(353, 269),
      srcSize: Vector2(94, 72),
    );
    tallPillarSprite = Sprite(
      props,
      srcPosition: Vector2(352, 174),
      srcSize: Vector2(32, 77),
    );
    brokenPillarSprite = Sprite(
      props,
      srcPosition: Vector2(416, 194),
      srcSize: Vector2(32, 57),
    );
    statueSprite = Sprite(
      props,
      srcPosition: Vector2(445, 21),
      srcSize: Vector2(37, 72),
    );
    crateSprite = Sprite(
      props,
      srcPosition: Vector2(160, 18),
      srcSize: Vector2(32, 46),
    );
    barrelSprite = Sprite(
      props,
      srcPosition: Vector2(162, 153),
      srcSize: Vector2(28, 36),
    );
    brazierSprite = Sprite(
      props,
      srcPosition: Vector2(453, 118),
      srcSize: Vector2(22, 37),
    );
    boulderSprite = Sprite(
      props,
      srcPosition: Vector2(3, 430),
      srcSize: Vector2(57, 42),
    );

    _trainingFloorTile = await _bakeFloorTile(
      baseColor: const ui.Color(0xFF282B34),
      slabAlpha: 0.36,
    );
    _battleFloorTile = await _bakeFloorTile(
      baseColor: const ui.Color(0xFF1F1D24),
      slabAlpha: 0.28,
    );
    _raceFloorTile = await _bakeGrassFloorTile();

    final identityMatrix = Float64List.fromList(<double>[
      1,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
    ]);

    trainingFloorPaint = ui.Paint()
      ..shader = ui.ImageShader(
        _trainingFloorTile,
        ui.TileMode.repeated,
        ui.TileMode.repeated,
        identityMatrix,
      );
    battleFloorPaint = ui.Paint()
      ..shader = ui.ImageShader(
        _battleFloorTile,
        ui.TileMode.repeated,
        ui.TileMode.repeated,
        identityMatrix,
      );
    raceFloorPaint = ui.Paint()
      ..shader = ui.ImageShader(
        _raceFloorTile,
        ui.TileMode.repeated,
        ui.TileMode.repeated,
        identityMatrix,
      );
    _isLoaded = true;
  }

  Future<ui.Image> _bakeGrassFloorTile() async {
    const w = 128;
    const h = 128;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, 128, 128));
    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 128, 128),
      ui.Paint()..color = const ui.Color(0xFF1E2D1F),
    );
    final grassPaint = ui.Paint()
      ..filterQuality = ui.FilterQuality.none
      ..color = const ui.Color(0x70FFFFFF);
    canvas.drawImageRect(
      grass,
      const ui.Rect.fromLTWH(0, 0, 128, 128),
      const ui.Rect.fromLTWH(0, 0, 128, 128),
      grassPaint,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    picture.dispose();
    return image;
  }

  /// Bakes a seamless 192x144 staggered stone-slab + isometric diamond grid tile once at startup.
  Future<ui.Image> _bakeFloorTile({
    required ui.Color baseColor,
    required double slabAlpha,
  }) async {
    const w = 192;
    const h = 144;
    const tileW = 96.0;
    const tileH = 72.0;

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, 192, 144));

    canvas.drawRect(
      const ui.Rect.fromLTWH(0, 0, 192, 144),
      ui.Paint()..color = baseColor,
    );

    const srcSlab = ui.Rect.fromLTWH(4, 4, 88, 88);
    final tilePaint = ui.Paint()
      ..filterQuality = ui.FilterQuality.none
      ..color = ui.Color.fromRGBO(255, 255, 255, slabAlpha);

    // Row 0
    for (final x in const [0.0, tileW]) {
      canvas.drawImageRect(
        stoneGround,
        srcSlab,
        ui.Rect.fromLTWH(x, 0, tileW - 2, tileH - 2),
        tilePaint,
      );
    }
    // Row 1 (half-tile stagger wrapped seamlessly at x=-48, 48, 144)
    for (final x in const [-tileW * 0.5, tileW * 0.5, tileW * 1.5]) {
      canvas.drawImageRect(
        stoneGround,
        srcSlab,
        ui.Rect.fromLTWH(x, tileH, tileW - 2, tileH - 2),
        tilePaint,
      );
    }

    // Seamless isometric diamond grid lines
    final isoPaint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = const ui.Color(0x16FFFFFF);
    for (var row = 0; row < 2; row++) {
      final cy = row * tileH;
      for (var col = 0; col < 2; col++) {
        final cx = col * tileW;
        final path = ui.Path()
          ..moveTo(cx + tileW * 0.5, cy)
          ..lineTo(cx + tileW, cy + tileH * 0.5)
          ..lineTo(cx + tileW * 0.5, cy + tileH)
          ..lineTo(cx, cy + tileH * 0.5)
          ..close();
        canvas.drawPath(path, isoPaint);
      }
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    picture.dispose();
    return image;
  }

  ui.Image knightImage(KnightSheet sheet) => _knightImages[sheet]!;

  KnightSheet attackSheetFor({
    required WeaponType weapon,
    required AttackKind kind,
    required bool isSpecialThirdHit,
    bool is360Spin = false,
  }) {
    if (is360Spin) return KnightSheet.meleeSpin;
    switch (weapon) {
      case WeaponType.sword:
        if (isSpecialThirdHit) return KnightSheet.meleeSpin;
        switch (kind) {
          case AttackKind.light:
            return KnightSheet.melee;
          case AttackKind.medium:
            return KnightSheet.melee2;
          case AttackKind.strong:
            return KnightSheet.special1;
        }
      case WeaponType.hammer:
        if (isSpecialThirdHit) return KnightSheet.special1;
        switch (kind) {
          case AttackKind.light:
            return KnightSheet.pummel;
          case AttackKind.medium:
            return KnightSheet.melee2;
          case AttackKind.strong:
            return KnightSheet.special1;
        }
      case WeaponType.spear:
        if (isSpecialThirdHit) return KnightSheet.meleeRun;
        switch (kind) {
          case AttackKind.light:
            return KnightSheet.pummel;
          case AttackKind.medium:
            return KnightSheet.melee;
          case AttackKind.strong:
            return KnightSheet.meleeRun;
        }
    }
  }
}
