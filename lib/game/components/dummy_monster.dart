import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import '../sprite_bank.dart';
import 'damage_target.dart';
import 'vfx_components.dart';

class DummyMonster extends CombatTarget {
  DummyMonster({
    required Vector2 worldPos,
    required this.sprites,
    required double maxHp,
    required this._regenDelaySeconds,
  }) : _maxHp = maxHp,
       _hp = maxHp,
       super(position: worldPos.clone(), bodyRadius: 30.0) {
    priority = position.y.round();
  }

  final SpriteBank sprites;
  double _maxHp;
  double _hp;
  double _regenDelaySeconds;

  @override
  double get maxHp => _maxHp;
  double get hp => _hp;
  double get regenDelaySeconds => _regenDelaySeconds;

  double _timeSinceLastHit = 999.0;
  double _hitFlashTimer = 0.0;
  double _stunTimer = 0.0;
  double _fireChainTimer = 0.0;
  double _fireChainDps = 0.0;
  Vector2? _fireChainAnchor;
  double _burnVisualTimer = 0.0;
  double _fireDmgPopupAccum = 0.0;
  double _fireDmgPopupCooldown = 0.0;
  double _disorientTimer = 0.0;
  double _disorientDamageMult = 1.0;
  Vector2 _visualShakeOffset = Vector2.zero();
  double _animTime = 0.0;
  String _cachedLabelText = '';
  TextPainter? _cachedLabelPainter;

  @override
  bool get isFireChained => _fireChainTimer > 0.0;
  bool get isDisoriented => _disorientTimer > 0.0;
  double get effectiveDamageTakenMultiplier =>
      _disorientTimer > 0.0 ? _disorientDamageMult : 1.0;

  static final ui.Paint _ringPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.0
    ..color = const Color(0x88F59E0B);
  static final ui.Paint _baseSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none;
  static final ui.Paint _hitFlashPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      Color(0xBBFFFFFF),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _stunPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      Color(0x55FACC15),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _starPaint = ui.Paint()
    ..color = const Color(0xFFFDE047);
  static final ui.Paint _hpBgPaint = ui.Paint()
    ..color = const Color(0xCC0F172A);
  static final ui.Paint _hpFillPaint = ui.Paint()
    ..color = const Color(0xFFEF4444);
  static final ui.Paint _regenPaint = ui.Paint()
    ..color = const Color(0xFF38BDF8);
  static final ui.Paint _fireChainGlowPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 7.0
    ..strokeCap = ui.StrokeCap.round
    ..color = const Color(0x66FF5500);
  static final ui.Paint _fireChainLinkPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.6
    ..strokeCap = ui.StrokeCap.round
    ..color = const Color(0xFFFFD166);
  static final ui.Paint _fireChainRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 3.0
    ..color = const Color(0xEEFB923C);
  static final ui.Paint _burnSpritePaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      Color(0x44FF6B00),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _flameVfxPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.low;
  static final ui.Paint _disorientPaint = ui.Paint()
    ..filterQuality = ui.FilterQuality.none
    ..colorFilter = const ui.ColorFilter.mode(
      Color(0x4438BDF8),
      ui.BlendMode.srcATop,
    );
  static final ui.Paint _disorientRingPaint = ui.Paint()
    ..style = ui.PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..color = const Color(0xDD38BDF8);

  // Rolling 4-second DPS meter for training feedback
  final List<(double timestamp, double dmg)> _recentHits = [];
  double totalClock = 0.0;

  double get recentDps {
    if (_recentHits.isEmpty) return 0.0;
    final sum = _recentHits.fold<double>(0.0, (acc, e) => acc + e.$2);
    final span = math.max(1.0, totalClock - _recentHits.first.$1);
    return sum / math.min(4.0, span);
  }

  double get regenCountdownProgress {
    if (_hp >= _maxHp) return 1.0;
    return (_timeSinceLastHit / _regenDelaySeconds).clamp(0.0, 1.0);
  }

  @override
  bool get isTargetAlive => true;

  void applyConfig({required double maxHp, required double regenDelaySeconds}) {
    final wasFull = _hp >= _maxHp - 0.01;
    _maxHp = maxHp;
    _regenDelaySeconds = regenDelaySeconds;
    if (wasFull || _hp > _maxHp) {
      _hp = _maxHp;
    }
  }

  @override
  void receiveAttackHit({
    required int swingId,
    required double damage,
    required double stunSeconds,
    required Vector2 knockbackVector,
    required bool isSpecial,
  }) {
    markHitBySwing(swingId);
    final amplifiedDamage = damage * effectiveDamageTakenMultiplier;
    _hp = math.max(1.0, _hp - amplifiedDamage);
    _timeSinceLastHit = 0.0;
    _hitFlashTimer = 0.14;
    _recentHits.add((totalClock, amplifiedDamage));

    if (stunSeconds > 0) {
      _stunTimer = math.max(_stunTimer, stunSeconds);
    }

    // Visual shudder on hit / Spear pushback without moving the dummy's world position!
    if (knockbackVector.length2 > 1.0) {
      _visualShakeOffset = knockbackVector.normalized() * 14.0;
    } else {
      _visualShakeOffset = Vector2((swingId.isEven ? 1 : -1) * 5.0, -3.0);
    }

    final parentWorld = parent;
    if (parentWorld != null) {
      parentWorld.add(
        SpriteSheetBurstVfx(
          sheet: sprites.hitSparkSheet,
          frameCount: 7,
          frameWidth: 32,
          frameHeight: 32,
          worldPos: position + Vector2(0, -34),
          renderSize: Vector2.all(isSpecial ? 68 : 50),
        ),
      );
      parentWorld.add(
        FloatingTextComponent(
          worldPos: position + Vector2((swingId % 3 - 1) * 14.0, -72),
          text: isDisoriented
              ? '-${amplifiedDamage.toStringAsFixed(0)}!'
              : '-${amplifiedDamage.toStringAsFixed(0)}',
          color: isDisoriented
              ? const Color(0xFF38BDF8)
              : (isSpecial
                    ? const Color(0xFFFDE047)
                    : const Color(0xFFF8FAFC)),
          fontSize: (isSpecial || isDisoriented) ? 19.0 : 15.0,
        ),
      );
      if (stunSeconds > 0) {
        parentWorld.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -96),
            text: 'STUNNED (${stunSeconds.toStringAsFixed(1)}s)',
            color: const Color(0xFFFBBF24),
            fontSize: 13.5,
          ),
        );
      } else if (knockbackVector.length2 > 1.0) {
        parentWorld.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -96),
            text: 'PUSHBACK! (IMMOBILE DUMMY)',
            color: const Color(0xFF6EE7B7),
            fontSize: 12.5,
          ),
        );
      }
    }
  }

  @override
  void receiveContinuousDamage(double damage, {bool isFire = true}) {
    if (damage <= 0) return;
    final amplifiedDamage = damage * effectiveDamageTakenMultiplier;
    _hp = math.max(1.0, _hp - amplifiedDamage);
    _timeSinceLastHit = 0.0;
    if (isFire) {
      _burnVisualTimer = math.max(_burnVisualTimer, 0.22);
    }
    _recentHits.add((totalClock, amplifiedDamage));
    _fireDmgPopupAccum += amplifiedDamage;
    if (_fireDmgPopupCooldown <= 0.0 && _fireDmgPopupAccum >= 1.0) {
      _flushFireDamagePopup();
    }
  }

  void _flushFireDamagePopup() {
    final shown = _fireDmgPopupAccum.round();
    if (shown <= 0) return;
    _fireDmgPopupAccum = 0.0;
    _fireDmgPopupCooldown = 0.34;
    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -76),
        text: '-$shown',
        color: const Color(0xFFFB923C),
        fontSize: 14.0,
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
    if (durationSeconds <= 0) return;
    final wasChained = _fireChainTimer > 0.0;
    _fireChainTimer = math.max(_fireChainTimer, durationSeconds);
    _fireChainDps = math.max(_fireChainDps, damagePerSecond);
    _fireChainAnchor = anchorPos.clone();
    _burnVisualTimer = math.max(_burnVisualTimer, durationSeconds);
    if (!wasChained) {
      parent?.add(
        FloatingTextComponent(
          worldPos: position + Vector2(0, -96),
          text: 'CHAINED (${durationSeconds.toStringAsFixed(1)}s)',
          color: const Color(0xFFF97316),
          fontSize: 13.5,
        ),
      );
    }
  }

  @override
  void applyDisorient({
    required double durationSeconds,
    required double damageTakenMultiplier,
  }) {
    if (durationSeconds <= 0) return;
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
          worldPos: position + Vector2(0, -98),
          text: 'DISORIENTED (+$bonusPct% DMG)',
          color: const Color(0xFF38BDF8),
          fontSize: 13.5,
        ),
      );
    }
  }

  @override
  void applyPushback(Vector2 knockbackVector) {
    if (knockbackVector.length2 <= 1.0) return;
    _visualShakeOffset = knockbackVector.normalized() * 16.0;
    _hitFlashTimer = math.max(_hitFlashTimer, 0.10);
    parent?.add(
      FloatingTextComponent(
        worldPos: position + Vector2(0, -94),
        text: 'SONIC BUMP!',
        color: const Color(0xFF67E8F9),
        fontSize: 12.5,
        duration: 0.55,
      ),
    );
  }

  @override
  void update(double dt) {
    super.update(dt);
    totalClock += dt;
    _recentHits.removeWhere((e) => totalClock - e.$1 > 4.0);

    if (_stunTimer > 0) {
      _stunTimer = math.max(0.0, _stunTimer - dt);
    } else {
      _animTime += dt;
    }

    if (_hitFlashTimer > 0) {
      _hitFlashTimer = math.max(0.0, _hitFlashTimer - dt);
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
    if (_fireChainTimer > 0) {
      final tickDt = math.min(dt, _fireChainTimer);
      _fireChainTimer = math.max(0.0, _fireChainTimer - dt);
      receiveContinuousDamage(_fireChainDps * tickDt, isFire: true);
      if (_fireChainTimer <= 0.0) {
        _fireChainDps = 0.0;
        _fireChainAnchor = null;
      }
    }
    if (_disorientTimer > 0) {
      _disorientTimer = math.max(0.0, _disorientTimer - dt);
      if (_disorientTimer <= 0.0) {
        _disorientDamageMult = 1.0;
      }
    }

    if (_visualShakeOffset.length2 > 0.05) {
      _visualShakeOffset.scale(math.pow(0.001, dt).toDouble());
    } else {
      _visualShakeOffset.setZero();
    }

    if (_hp < _maxHp) {
      _timeSinceLastHit += dt;
      if (_timeSinceLastHit >= _regenDelaySeconds) {
        _hp = _maxHp;
        parent?.add(
          FloatingTextComponent(
            worldPos: position + Vector2(0, -82),
            text: 'FULL HP REGENERATED',
            color: const Color(0xFF4ADE80),
            fontSize: 13.0,
          ),
        );
      }
    }
  }

  @override
  void render(ui.Canvas canvas) {
    // Ground shadow + target ring
    canvas.drawOval(
      ui.Rect.fromCenter(
        center: ui.Offset.zero,
        width: bodyRadius * 2.1,
        height: bodyRadius * 1.55,
      ),
      _ringPaint,
    );

    // Treant sprite (4 frames of 80x84)
    final frame = ((_animTime * 5.0).floor()) % 4;
    final src = ui.Rect.fromLTWH(frame * 80.0, 0, 80, 84);
    const drawW = 108.0;
    const drawH = 114.0;
    final dst = ui.Rect.fromLTWH(
      -drawW * 0.5 + _visualShakeOffset.x,
      -drawH + 14.0 + _visualShakeOffset.y,
      drawW,
      drawH,
    );

    // Fire Chain tether & ground shackle under dummy
    if (_fireChainTimer > 0) {
      final anchor = _fireChainAnchor;
      if (anchor != null) {
        final dx = anchor.x - position.x;
        final dy = anchor.y - position.y;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist > 4.0) {
          final end = ui.Offset(dx, dy - 18.0);
          const start = ui.Offset(0, -24.0);
          canvas.drawLine(start, end, _fireChainGlowPaint);
          final links = math.max(4, (dist / 14.0).round());
          final nx = -dy / dist;
          final ny = dx / dist;
          for (var i = 0; i < links; i++) {
            final t0 = i / links;
            final t1 = (i + 0.65) / links;
            final sway = math.sin(totalClock * 16.0 + i * 1.1) * 2.5;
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
      final pulse = 1.0 + math.sin(totalClock * 14.0) * 0.08;
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset.zero,
          width: bodyRadius * 2.35 * pulse,
          height: bodyRadius * 1.7 * pulse,
        ),
        _fireChainGlowPaint,
      );
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset.zero,
          width: bodyRadius * 2.25 * pulse,
          height: bodyRadius * 1.62 * pulse,
        ),
        _fireChainRingPaint,
      );
    }

    final paint = _hitFlashTimer > 0
        ? _hitFlashPaint
        : (_stunTimer > 0
              ? _stunPaint
              : (_burnVisualTimer > 0
                    ? _burnSpritePaint
                    : (_disorientTimer > 0
                          ? _disorientPaint
                          : _baseSpritePaint)));
    canvas.drawImageRect(sprites.treantSheet, src, dst, paint);

    if (_burnVisualTimer > 0 && sprites.isLoaded) {
      final fIdx = ((totalClock * 12.0).floor()) % 4;
      final fSrc = ui.Rect.fromLTWH(fIdx * 128.0, 0, 128, 128);
      final flameSize = _fireChainTimer > 0 ? 58.0 : 44.0;
      final fDst = ui.Rect.fromCenter(
        center: const ui.Offset(0, -34),
        width: flameSize,
        height: flameSize,
      );
      canvas.drawImageRect(sprites.fireFlameSheet, fSrc, fDst, _flameVfxPaint);
    }

    // Stunned orbiting stars
    if (_stunTimer > 0) {
      for (var i = 0; i < 3; i++) {
        final a = totalClock * 6.5 + i * (2 * math.pi / 3);
        canvas.drawCircle(
          ui.Offset(math.cos(a) * 22.0, -96.0 + math.sin(a) * 7.0),
          4.0,
          _starPaint,
        );
      }
    }

    if (_disorientTimer > 0) {
      final wobble = math.sin(totalClock * 12.0) * 3.5;
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset(wobble, -92.0),
          width: 40.0,
          height: 12.0,
        ),
        _disorientRingPaint,
      );
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset(-wobble, -96.0),
          width: 26.0,
          height: 8.0,
        ),
        _disorientRingPaint,
      );
    }

    // Overhead HP bar + 3-second regen countdown bar
    const barW = 86.0;
    const barH = 8.0;
    const barTop = -114.0;
    const bgRect = ui.Rect.fromLTWH(-barW * 0.5, barTop, barW, barH);
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(bgRect, const ui.Radius.circular(3)),
      _hpBgPaint,
    );
    final hpRatio = (_hp / _maxHp).clamp(0.0, 1.0);
    final fillRect = ui.Rect.fromLTWH(
      -barW * 0.5 + 1,
      barTop + 1,
      (barW - 2) * hpRatio,
      barH - 2,
    );
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(fillRect, const ui.Radius.circular(2)),
      _hpFillPaint,
    );

    // Regen timer bar right below HP bar when damaged
    if (_hp < _maxHp) {
      final regenRatio = regenCountdownProgress;
      final regenRect = ui.Rect.fromLTWH(
        -barW * 0.5,
        barTop + barH + 2,
        barW * regenRatio,
        3.0,
      );
      canvas.drawRect(regenRect, _regenPaint);
    }

    final labelText = 'DUMMY  ${_hp.toStringAsFixed(0)} / ${_maxHp.toStringAsFixed(0)}';
    if (_cachedLabelPainter == null || _cachedLabelText != labelText) {
      _cachedLabelText = labelText;
      _cachedLabelPainter = TextPainter(
        text: TextSpan(
          text: labelText,
          style: const TextStyle(
            color: Color(0xFFFDE68A),
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            shadows: [
              Shadow(
                color: Color(0xEE000000),
                offset: Offset(1, 1),
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    }
    final tp = _cachedLabelPainter!;
    tp.paint(canvas, Offset(-tp.width * 0.5, barTop - 15));
  }
}
