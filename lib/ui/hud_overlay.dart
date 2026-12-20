import 'package:material_ui/material_ui.dart';

import '../combat/combat_controller.dart';
import '../combat/movement_controller.dart';
import '../combat/quake_skate_controller.dart';
import '../config/game_config.dart';
import '../game/combat_game.dart';
import '../game/components/ability_components.dart';

class GameHudOverlay extends StatelessWidget {
  const GameHudOverlay({
    super.key,
    required this.game,
    required this.isConfigOpen,
    required this.onToggleConfig,
    required this.onRestoreGameFocus,
  });

  final CombatPrototypeGame game;
  final bool isConfigOpen;
  final VoidCallback onToggleConfig;
  final VoidCallback onRestoreGameFocus;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<HudSnapshot>(
      valueListenable: game.hudNotifier,
      builder: (context, snap, _) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Stack(
              children: [
                // Top Row: Room & HP/Energy | Stats | Controls & Config Toggle
                Align(
                  alignment: Alignment.topCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        runSpacing: 6,
                        spacing: 8,
                        children: [
                          _buildHeroAndRoomCard(snap),
                          _buildRoomTelemetryCard(snap),
                          _buildRightControls(snap),
                        ],
                      ),
                      if (snap.bannerMessage != null) ...[
                        const SizedBox(height: 8),
                        Center(
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xDD1E1B2E),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFF59E0B),
                                  width: 1.2,
                                ),
                              ),
                              child: Text(
                                snap.bannerMessage!,
                                style: const TextStyle(
                                  color: Color(0xFFFEF3C7),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // Left-side Hit Timing Log (Training Room only)
                if (snap.room == RoomType.training)
                  Positioned(
                    left: 0,
                    top: 76,
                    bottom: 205,
                    child: RepaintBoundary(
                      child: _buildTrainingHitLogPanel(snap),
                    ),
                  ),
                // Right-side Weapon Combos Panel (Training Room only, hidden when config drawer is open)
                if (snap.room == RoomType.training && !isConfigOpen)
                  Positioned(
                    right: 0,
                    top: 76,
                    bottom: 185,
                    child: RepaintBoundary(
                      child: _buildTrainingWeaponCombosPanel(snap),
                    ),
                  ),
                // Bottom Center: Live 4-phase Combo Timeline + UIOP Abilities + Weapon Bar
                Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        RepaintBoundary(
                          child: _buildPhaseTimelinePanel(snap),
                        ),
                        const SizedBox(height: 5),
                        RepaintBoundary(
                          child: _buildAbilitiesBar(snap),
                        ),
                        const SizedBox(height: 5),
                        RepaintBoundary(
                          child: _buildWeaponAndControlsBar(snap),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTrainingHitLogPanel(HudSnapshot snap) {
    final entries = snap.hitLogs;

    return Container(
      width: 250,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xEB0D111A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF334155), width: 1.2),

      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.timer_outlined, size: 14, color: Color(0xFFFBBF24)),
                  SizedBox(width: 6),
                  Text(
                    'HIT TIMING LOG',
                    style: TextStyle(
                      color: Color(0xFFE2E8F0),
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                    ),
                  ),
                ],
              ),
              if (entries.isNotEmpty)
                InkWell(
                  canRequestFocus: false,
                  onTap: () {
                    game.clearHitLogs();
                    onRestoreGameFocus();
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'CLEAR',
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Dial J/K/L early or during HIT to combo & trigger weapon finishers!',
            style: TextStyle(color: Color(0xFF64748B), fontSize: 9.5),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: entries.isEmpty
                ? const Center(
                    child: Text(
                      'No attacks yet.\nAttack dummy to practice combo timing!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xFF475569),
                        fontSize: 10.5,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: entries.length,
                    separatorBuilder: (context, index) => const SizedBox(height: 4),
                    itemBuilder: (context, index) {
                      final item = entries[index];
                      return _buildHitLogItem(item);
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHitLogItem(HitLogEntry item) {
    final (Color badgeBg, Color badgeFg, Color border) = switch (item.category) {
      HitLogCategory.tooEarly => (
        const Color(0x33EF4444),
        const Color(0xFFF87171),
        const Color(0xFFEF4444),
      ),
      HitLogCategory.tooLate => (
        const Color(0x33F97316),
        const Color(0xFFFB923C),
        const Color(0xFFF97316),
      ),
      HitLogCategory.combo => (
        const Color(0x3338BDF8),
        const Color(0xFF38BDF8),
        const Color(0xFF0284C7),
      ),
      HitLogCategory.miss => (
        const Color(0x3364748B),
        const Color(0xFF94A3B8),
        const Color(0xFF475569),
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF161B26),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: border, width: 0.8),
                ),
                child: Text(
                  item.category.label,
                  style: TextStyle(
                    color: badgeFg,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${item.weapon.label} ${item.kind.keyChar}',
                style: const TextStyle(
                  color: Color(0xFFCBD5E1),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '${item.timestampSeconds.toStringAsFixed(1)}s',
                style: const TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            item.message,
            style: const TextStyle(
              color: Color(0xFFE2E8F0),
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Color _attackKindColor(AttackKind kind) {
    switch (kind) {
      case AttackKind.light:
        return const Color(0xFF38BDF8);
      case AttackKind.medium:
        return const Color(0xFFF59E0B);
      case AttackKind.strong:
        return const Color(0xFFF43F5E);
    }
  }

  Widget _buildTrainingWeaponCombosPanel(HudSnapshot snap) {
    final weaponCfg = game.config.weaponFor(snap.activeWeapon);
    final combos = weaponCfg.combos;
    final seq = snap.comboSequence;
    final chainExample = combos.length >= 2
        ? '${combos.first.sequenceCode} → ${combos.last.sequenceCode}'
        : (combos.isNotEmpty ? combos.first.sequenceCode : '');

    return Container(
      width: 272,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xEB0D111A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF334155), width: 1.2),

      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 14, color: Color(0xFFFDE047)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${snap.activeWeapon.label.toUpperCase()} COMBOS',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE2E8F0),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Quick weapon tabs so player can inspect combos for all 3 weapons
          Row(
            children: [
              for (final w in WeaponType.values)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: InkWell(
                      canRequestFocus: false,
                      borderRadius: BorderRadius.circular(5),
                      onTap: () {
                        game.triggerWeaponSwitchFromUi(w);
                        onRestoreGameFocus();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: snap.activeWeapon == w
                              ? const Color(0xFF0284C7)
                              : const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: snap.activeWeapon == w
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFF334155),
                          ),
                        ),
                        child: Text(
                          '[${w.keyLabel}] ${w.label}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: snap.activeWeapon == w
                                ? Colors.white
                                : const Color(0xFF94A3B8),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          // Live current input sequence indicator
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF161B26),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF334155)),
            ),
            child: Row(
              children: [
                const Text(
                  'CHAIN:',
                  style: TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: seq.isEmpty
                      ? Text(
                          snap.lastTriggeredComboMove != null
                              ? '${snap.lastTriggeredComboMove!.name}!'
                              : 'Press J / K / L on HIT',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: snap.lastTriggeredComboMove != null
                                ? const Color(0xFFFDE047)
                                : const Color(0xFF64748B),
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      : Wrap(
                          spacing: 3,
                          runSpacing: 3,
                          children: [
                            for (final k in seq)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: _attackKindColor(k)
                                      .withValues(alpha: 0.25),
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(
                                    color: _attackKindColor(k),
                                    width: 0.9,
                                  ),
                                ),
                                child: Text(
                                  k.keyChar,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < combos.length; i++) ...[
                    if (i > 0) const SizedBox(height: 5),
                    _buildComboMoveCard(
                      move: combos[i],
                      matchedLen: HeroCombatController.matchedPrefixLength(
                        seq,
                        combos[i].sequence,
                      ),
                      justTriggered:
                          snap.lastTriggeredComboMove?.sequenceCode ==
                          combos[i].sequenceCode,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (chainExample.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Dial a combo early, then time on HIT to chain ($chainExample)',
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildComboMoveCard({
    required WeaponComboMove move,
    required int matchedLen,
    required bool justTriggered,
  }) {
    final isProgressing = matchedLen > 0;
    final borderColor = justTriggered
        ? const Color(0xFFFDE047)
        : (isProgressing
              ? const Color(0xFF38BDF8)
              : const Color(0xFF334155));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: justTriggered
            ? const Color(0x33F59E0B)
            : const Color(0xFF161B26),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: borderColor,
          width: justTriggered ? 1.6 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  move.name,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: justTriggered
                        ? const Color(0xFFFEF08A)
                        : Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: justTriggered
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF1E293B),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  justTriggered
                      ? 'TRIGGERED!'
                      : '${move.sequence.length}-HIT',
                  style: TextStyle(
                    color: justTriggered
                        ? Colors.black
                        : const Color(0xFF94A3B8),
                    fontSize: 8.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < move.sequence.length; i++) ...[
                _comboKeyPill(
                  kind: move.sequence[i],
                  lit: justTriggered || i < matchedLen,
                ),
                if (i < move.sequence.length - 1)
                  const Text(
                    '›',
                    style: TextStyle(
                      color: Color(0xFF475569),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          Text(
            move.description,
            style: const TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 9.8,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }

  Widget _comboKeyPill({required AttackKind kind, required bool lit}) {
    final baseColor = _attackKindColor(kind);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: lit
            ? const Color(0xFFFDE047)
            : baseColor.withValues(alpha: 0.22),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: lit ? const Color(0xFFFEF08A) : baseColor,
          width: lit ? 1.3 : 0.9,
        ),
      ),
      child: Text(
        kind.keyChar,
        style: TextStyle(
          color: lit ? Colors.black : Colors.white,
          fontSize: 10.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _buildHeroAndRoomCard(HudSnapshot snap) {
    final hpRatio = snap.heroMaxHp <= 0
        ? 0.0
        : (snap.heroHp / snap.heroMaxHp).clamp(0.0, 1.0);
    final energyRatio = snap.heroMaxEnergy <= 0
        ? 0.0
        : (snap.heroEnergy / snap.heroMaxEnergy).clamp(0.0, 1.0);
    final redRatio = snap.heroMaxRedEnergy <= 0
        ? 0.0
        : (snap.heroRedEnergy / snap.heroMaxRedEnergy).clamp(0.0, 1.0);
    final shieldRatio = snap.fireShieldMax <= 0
        ? 0.0
        : (snap.fireShieldRemaining / snap.fireShieldMax).clamp(0.0, 1.0);
    final isBattle = snap.room == RoomType.battle;
    final isRace = snap.room == RoomType.raceTrack;
    final overchargeReady =
        snap.hasRedEnergy &&
        snap.heroRedEnergy + 1e-6 >=
            game.config.abilities.sonicSet.overcharge.minRedEnergyRequired;

    final Color roomBorderColor = isBattle
        ? const Color(0xFF991B1B)
        : (isRace ? const Color(0xFF047857) : const Color(0xFF334155));
    final Color roomBadgeBg = isBattle
        ? const Color(0x33EF4444)
        : (isRace ? const Color(0x3310B981) : const Color(0x3338BDF8));
    final Color roomBadgeFg = isBattle
        ? const Color(0xFFFCA5A5)
        : (isRace ? const Color(0xFF6EE7B7) : const Color(0xFF7DD3FC));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xD911131A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: roomBorderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: roomBadgeBg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              snap.room.label.toUpperCase(),
              style: TextStyle(
                color: roomBadgeFg,
                fontWeight: FontWeight.w800,
                fontSize: 11.5,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'HP ${snap.heroHp.toStringAsFixed(0)}/${snap.heroMaxHp.toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: Color(0xFFE2E8F0),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (snap.isFireShieldActive) ...[
                    const SizedBox(width: 6),
                    Text(
                      'SHIELD ${snap.fireShieldRemaining.toStringAsFixed(0)} (${snap.fireShieldDurationRemaining.toStringAsFixed(0)}s)',
                      style: const TextStyle(
                        color: Color(0xFFFB923C),
                        fontSize: 10.0,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (snap.isKineticArmorActive) ...[
                    const SizedBox(width: 6),
                    Text(
                      'ARMOR ${snap.kineticArmorDamageReductionPercent.round()}% (${snap.kineticArmorDurationRemaining.toStringAsFixed(0)}s)',
                      style: const TextStyle(
                        color: Color(0xFF38BDF8),
                        fontSize: 10.0,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                  if (snap.isOverchargeActive) ...[
                    const SizedBox(width: 6),
                    Text(
                      'OVERCHARGE ${snap.overchargeDurationRemaining.toStringAsFixed(0)}s',
                      style: const TextStyle(
                        color: Color(0xFFF87171),
                        fontSize: 10.0,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 3),
              SizedBox(
                width: 150,
                height: 7,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      LinearProgressIndicator(
                        value: hpRatio,
                        backgroundColor: const Color(0xFF1E293B),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          hpRatio > 0.35
                              ? const Color(0xFFDC2626)
                              : const Color(0xFFF97316),
                        ),
                      ),
                      if (snap.isFireShieldActive)
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: FractionallySizedBox(
                            widthFactor: shieldRatio,
                            heightFactor: 0.42,
                            child: Container(color: const Color(0xFFFBBF24)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'ENERGY ${snap.heroEnergy.floor()} / ${snap.heroMaxEnergy.toStringAsFixed(0)}',
                style: const TextStyle(
                  color: Color(0xFF7DD3FC),
                  fontSize: 10.0,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                width: 150,
                height: 6,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: energyRatio,
                    backgroundColor: const Color(0xFF1E293B),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF0EA5E9),
                    ),
                  ),
                ),
              ),
              if (snap.hasRedEnergy) ...[
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'REDLINE ${snap.heroRedEnergy.floor()} / ${snap.heroMaxRedEnergy.toStringAsFixed(0)}',
                      style: TextStyle(
                        color: snap.isOverchargeActive || overchargeReady
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFFF87171),
                        fontSize: 10.0,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (!isBattle) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(4),
                        onTap: () {
                          game.fillRedEnergyInTraining();
                          onRestoreGameFocus();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0x33EF4444),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: const Color(0xFFEF4444),
                              width: 0.8,
                            ),
                          ),
                          child: const Text(
                            'FILL RED',
                            style: TextStyle(
                              color: Color(0xFFFECACA),
                              fontSize: 8.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                SizedBox(
                  width: 150,
                  height: 6,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: redRatio,
                      backgroundColor: const Color(0xFF1E293B),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        snap.isOverchargeActive
                            ? const Color(0xFFFCA5A5)
                            : const Color(0xFFEF4444),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (snap.room != RoomType.training) ...[
                _roomNavButton(
                  label: 'Training',
                  color: const Color(0xFF7DD3FC),
                  icon: Icons.school_outlined,
                  target: RoomType.training,
                ),
                const SizedBox(height: 3),
              ],
              if (snap.room != RoomType.battle) ...[
                _roomNavButton(
                  label: 'Battle Pit',
                  color: const Color(0xFFFCA5A5),
                  icon: Icons.blur_circular,
                  target: RoomType.battle,
                ),
                if (snap.room != RoomType.raceTrack) const SizedBox(height: 3),
              ],
              if (snap.room != RoomType.raceTrack)
                _roomNavButton(
                  label: 'Race Track',
                  color: const Color(0xFF6EE7B7),
                  icon: Icons.speed,
                  target: RoomType.raceTrack,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _roomNavButton({
    required String label,
    required Color color,
    required IconData icon,
    required RoomType target,
  }) {
    return TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: color,
        backgroundColor: const Color(0xFF1E293B),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: () {
        game.teleportToRoom(target);
        onRestoreGameFocus();
      },
      icon: Icon(icon, size: 13.5),
      label: Text(
        label,
        style: const TextStyle(fontSize: 11.0, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildRoomTelemetryCard(HudSnapshot snap) {
    if (snap.room == RoomType.raceTrack) {
      final spd = snap.currentSpeedPxPerSec;
      final mult = snap.speedRunMultiplier;
      final spdColor = mult >= 3.0
          ? const Color(0xFFF87171)
          : (mult >= 2.0
                ? const Color(0xFFFBBF24)
                : const Color(0xFF34D399));
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xD911131A),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: snap.isOnRaceTrack
                ? const Color(0xFF047857)
                : const Color(0xFFB45309),
          ),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            _statChip('SPEED', '${spd.round()} px/s', spdColor),
            _statChip(
              'RUN MULT',
              '${mult.toStringAsFixed(2)}x',
              spdColor,
            ),
            _statChip(
              'ZONE',
              snap.skateZone.label,
              switch (snap.skateZone) {
                SkateZone.sweetSpot => const Color(0xFF4ADE80),
                SkateZone.overTurn => const Color(0xFFFB923C),
                SkateZone.braking => const Color(0xFFF87171),
                SkateZone.deadZone || SkateZone.idle => const Color(0xFF94A3B8),
              },
            ),
            InkWell(
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(4),
              onTap: () {
                game.resetPeakSpeed();
                onRestoreGameFocus();
              },
              child: Tooltip(
                message: 'Click to reset peak speed',
                child: _statChip(
                  'PEAK',
                  '${snap.peakSpeedPxPerSec.round()} px/s',
                  const Color(0xFF67E8F9),
                ),
              ),
            ),
            _statChip(
              'SURFACE',
              snap.isOnRaceTrack
                  ? 'ASPHALT'
                  : (game.config.quakeSkate.offTrackFrictionEnabled
                        ? 'GRASS (SLOW)'
                        : 'GRASS (NO DRAG)'),
              snap.isOnRaceTrack
                  ? const Color(0xFF4ADE80)
                  : (game.config.quakeSkate.offTrackFrictionEnabled
                        ? const Color(0xFFFB923C)
                        : const Color(0xFF67E8F9)),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _trackLayoutPill(
                  label: '20k ↑',
                  selected: snap.raceTrackLayout == RaceTrackLayout.vertical20k,
                  onTap: () {
                    game.switchRaceTrackLayout(RaceTrackLayout.vertical20k);
                    onRestoreGameFocus();
                  },
                ),
                const SizedBox(width: 4),
                _trackLayoutPill(
                  label: 'Circuit',
                  selected: snap.raceTrackLayout == RaceTrackLayout.circuit,
                  onTap: () {
                    game.switchRaceTrackLayout(RaceTrackLayout.circuit);
                    onRestoreGameFocus();
                  },
                ),
                const SizedBox(width: 6),
                _trackLayoutPill(
                  label: 'Start',
                  selected: false,
                  accent: const Color(0xFFFBBF24),
                  onTap: () {
                    game.resetHeroToTrackStart();
                    onRestoreGameFocus();
                  },
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (snap.room == RoomType.training) {
      return IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xCC11131A),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _statChip(
                'DUMMY DPS',
                snap.dummyDps.toStringAsFixed(1),
                const Color(0xFFFBBF24),
              ),
              const SizedBox(width: 14),
              _statChip(
                'REGEN (3s IDLE)',
                snap.dummyHp >= snap.dummyMaxHp
                    ? 'FULL'
                    : '${((1.0 - snap.dummyRegenProgress) * game.config.trainingRoom.dummyRegenDelaySeconds).toStringAsFixed(1)}s',
                const Color(0xFF38BDF8),
              ),
              if (snap.quakeSkateMode) ...[
                const SizedBox(width: 14),
                _statChip(
                  'SKATE SPEED',
                  '${snap.currentSpeedPxPerSec.round()} (${snap.speedRunMultiplier.toStringAsFixed(2)}x)',
                  const Color(0xFF34D399),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final hpScale =
        1.0 +
        snap.battleSpawnCount *
            (game.config.battleRoom.hpPercentPerSpawn / 100.0);
    final mins = (snap.battleElapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (snap.battleElapsedSeconds.floor() % 60).toString().padLeft(
      2,
      '0',
    );

    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xCC11131A),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF7F1D1D)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _statChip('TIME', '$mins:$secs', const Color(0xFFE2E8F0)),
            const SizedBox(width: 12),
            _statChip(
              'MONSTERS',
              '${snap.battleAliveMonsters}',
              const Color(0xFFF87171),
            ),
            const SizedBox(width: 12),
            _statChip('KILLS', '${snap.battleKills}', const Color(0xFF4ADE80)),
            const SizedBox(width: 12),
            _statChip(
              'NEXT SPAWN',
              '${snap.nextSpawnInSeconds.toStringAsFixed(1)}s',
              const Color(0xFFFBBF24),
            ),
            const SizedBox(width: 12),
            _statChip(
              'STRENGTH',
              'x${hpScale.toStringAsFixed(2)}',
              const Color(0xFFC084FC),
            ),
          ],
        ),
      ),
    );
  }

  Widget _trackLayoutPill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Color accent = const Color(0xFF34D399),
  }) {
    return InkWell(
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(5),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.28)
              : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(5),
          border: Border.all(
            color: selected ? accent : const Color(0xFF475569),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : const Color(0xFFCBD5E1),
            fontSize: 10.0,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _statChip(String label, String value, Color valueColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  Widget _buildZoomControl(HudSnapshot snap) {
    final zoomPct = (snap.cameraZoom * 100).round();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xCC11131A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _zoomStepButton(
            label: '-',
            tooltip: 'Zoom out (-5%)',
            onTap: () {
              game.zoomOut();
              onRestoreGameFocus();
            },
          ),
          InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(4),
            onTap: () {
              game.resetZoom();
              onRestoreGameFocus();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              child: Text(
                'ZOOM $zoomPct%',
                style: const TextStyle(
                  color: Color(0xFFE2E8F0),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          _zoomStepButton(
            label: '+',
            tooltip: 'Zoom in (+5%)',
            onTap: () {
              game.zoomIn();
              onRestoreGameFocus();
            },
          ),
        ],
      ),
    );
  }

  Widget _zoomStepButton({
    required String label,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(5),
        onTap: onTap,
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: const Color(0xFF475569)),
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRightControls(HudSnapshot snap) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xCC11131A),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF334155)),
            ),
            child: Text(
              _controlsHintText(snap.movementMode),
              style: const TextStyle(
                color: Color(0xFFCBD5E1),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        _buildQuakeSkateToggle(snap),
        _buildAlwaysRunToggle(snap),
        _buildZoomControl(snap),
        if (snap.room == RoomType.training || snap.room == RoomType.raceTrack)
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: isConfigOpen
                  ? const Color(0xFFD97706)
                  : const Color(0xFF1E293B),
              foregroundColor: Colors.white,
              side: BorderSide(
                color: isConfigOpen
                    ? const Color(0xFFFDE047)
                    : const Color(0xFFF59E0B),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            onPressed: onToggleConfig,
            icon: Icon(isConfigOpen ? Icons.close : Icons.tune, size: 16),
            label: Text(
              isConfigOpen ? 'Close Config' : 'Configure Mechanics',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }

  Widget _buildQuakeSkateToggle(HudSnapshot snap) {
    final active = snap.quakeSkateMode;
    return Tooltip(
      message: 'Toggle Quake 3 / Roller-Blade Movement (Hotkey: Space)',
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          game.toggleQuakeSkateMode();
          onRestoreGameFocus();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: active ? const Color(0x3310B981) : const Color(0xCC11131A),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? const Color(0xFF34D399) : const Color(0xFF334155),
              width: active ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.roller_skating,
                size: 14,
                color: active
                    ? const Color(0xFF34D399)
                    : const Color(0xFF94A3B8),
              ),
              const SizedBox(width: 5),
              Text(
                active ? '[SPACE] SKATE: ON' : '[SPACE] SKATE: OFF',
                style: TextStyle(
                  color: active
                      ? const Color(0xFF6EE7B7)
                      : const Color(0xFFCBD5E1),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAlwaysRunToggle(HudSnapshot snap) {
    final active = snap.alwaysRun;
    return Tooltip(
      message: 'Toggle Always Run (Hotkey: R)',
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          game.toggleAlwaysRun();
          onRestoreGameFocus();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: active ? const Color(0x3306B6D4) : const Color(0xCC11131A),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? const Color(0xFF22D3EE) : const Color(0xFF334155),
              width: active ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? Icons.directions_run : Icons.directions_walk,
                size: 14,
                color: active
                    ? const Color(0xFF67E8F9)
                    : const Color(0xFF94A3B8),
              ),
              const SizedBox(width: 5),
              Text(
                active ? '[R] RUN: ON' : '[R] RUN: OFF',
                style: TextStyle(
                  color: active
                      ? const Color(0xFF67E8F9)
                      : const Color(0xFFCBD5E1),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _controlsHintText(HeroMovementMode mode) {
    switch (mode) {
      case HeroMovementMode.instant8Way:
        return 'WASD: Move • Space: Skate • J/K/L: Atk • UIOP: Skills';
      case HeroMovementMode.smoothTurn:
        return 'WASD: Steer • Space: Skate • J/K/L: Atk • UIOP: Skills';
      case HeroMovementMode.tankSteer:
        return 'W/S: Move • A/D: Turn • Space: Skate • UIOP: Skills';
      case HeroMovementMode.momentumDrift:
        return 'WASD: Drift • Space: Skate • J/K/L: Atk • UIOP: Skills';
    }
  }

  Widget _buildMovementModeBadge(HeroMovementMode mode) {
    final (String shortLabel, Color fg, Color bg) = switch (mode) {
      HeroMovementMode.instant8Way => (
        '8-WAY',
        const Color(0xFF94A3B8),
        const Color(0xFF1E293B),
      ),
      HeroMovementMode.smoothTurn => (
        'SMOOTH ARROW',
        const Color(0xFF67E8F9),
        const Color(0x330891B2),
      ),
      HeroMovementMode.tankSteer => (
        'TANK STEER',
        const Color(0xFFFDE047),
        const Color(0x33CA8A04),
      ),
      HeroMovementMode.momentumDrift => (
        'DRIFT',
        const Color(0xFFC084FC),
        const Color(0x339333EA),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: fg.withValues(alpha: 0.65)),
      ),
      child: Text(
        shortLabel,
        style: TextStyle(color: fg, fontSize: 9.5, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _buildMovementBadge(MovementState state) {
    final (Color fg, Color bg) = switch (state) {
      MovementState.idle => (const Color(0xFF94A3B8), const Color(0xFF1E293B)),
      MovementState.walking => (
        const Color(0xFFCBD5E1),
        const Color(0xFF1E293B),
      ),
      MovementState.dashing => (
        const Color(0xFF93C5FD),
        const Color(0x333B82F6),
      ),
      MovementState.running => (
        const Color(0xFF67E8F9),
        const Color(0x3306B6D4),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: state == MovementState.dashing || state == MovementState.running
            ? Border.all(color: fg.withValues(alpha: 0.7))
            : null,
      ),
      child: Text(
        state.label.toUpperCase(),
        style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _buildPhaseTimelinePanel(HudSnapshot snap) {
    final total =
        snap.backDuration +
        snap.forwardDuration +
        snap.hitDuration +
        snap.returnDuration;
    final bFrac = total > 0 ? snap.backDuration / total : 0.25;
    final fFrac = total > 0 ? snap.forwardDuration / total : 0.25;
    final hFrac = total > 0 ? snap.hitDuration / total : 0.25;
    final rFrac = total > 0 ? snap.returnDuration / total : 0.25;

    final inComboHitWindow =
        snap.phase == AttackPhase.hit && snap.currentSwingDealtDamage;

    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xD90F131C),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: inComboHitWindow
                ? const Color(0xFFFDE047)
                : const Color(0xFF334155),
            width: inComboHitWindow ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      snap.comboCount > 0
                          ? 'COMBO HIT #${snap.comboCount + 1}'
                          : (snap.phase == AttackPhase.idle
                                ? 'READY'
                                : 'ATTACK #1'),
                      style: TextStyle(
                        color: snap.comboCount > 0
                            ? const Color(0xFF67E8F9)
                            : const Color(0xFFE2E8F0),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    _buildMovementModeBadge(snap.movementMode),
                    if (snap.quakeSkateMode)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x3310B981),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFF34D399)),
                        ),
                        child: Text(
                          'SKATE ${snap.currentSpeedPxPerSec.round()} px/s',
                          style: const TextStyle(
                            color: Color(0xFF6EE7B7),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      )
                    else
                      _buildMovementBadge(snap.movementState),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'SPEED ${snap.speedMultiplier.toStringAsFixed(2)}x',
                        style: const TextStyle(
                          color: Color(0xFFFBBF24),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (snap.bufferedAttacks.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x3322D3EE),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFF22D3EE)),
                        ),
                        child: Text(
                          'QUEUED: ${snap.bufferedAttacks.map((k) => k.keyChar).join(' › ')}',
                          style: const TextStyle(
                            color: Color(0xFFA5F3FC),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    if (snap.activeRepeatTotal > 1)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x4438BDF8),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFF38BDF8)),
                        ),
                        child: Text(
                          'FLURRY ${snap.activeRepeatIndex}/${snap.activeRepeatTotal}',
                          style: const TextStyle(
                            color: Color(0xFFBAE6FD),
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    if (snap.lastTriggeredComboMove != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x44F59E0B),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFFDE047)),
                        ),
                        child: Text(
                          '${snap.lastTriggeredComboMove!.name.toUpperCase()} (${snap.lastTriggeredComboMove!.sequenceCode})',
                          style: const TextStyle(
                            color: Color(0xFFFEF08A),
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      )
                    else if (snap.nextComboIsSpecial)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x44F59E0B),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFFBBF24)),
                        ),
                        child: const Text(
                          'COMBO NOW → 3RD SPECIAL!',
                          style: TextStyle(
                            color: Color(0xFFFEF08A),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
                Text(
                  inComboHitWindow
                      ? 'HIT CONNECTED — PRESS J, K, OR L TO COMBO!'
                      : (snap.feedback != CombatFeedback.none
                            ? snap.feedback.label
                            : 'Phase: ${snap.phase.label}'),
                  style: TextStyle(
                    color: inComboHitWindow
                        ? const Color(0xFFFDE047)
                        : _feedbackColor(snap.feedback),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            // Proportional 4-Phase Bar with isolated RepaintBoundary Playhead
            SizedBox(
              height: 22,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: Row(
                      children: [
                        _phaseBlock(
                          'Back ${(snap.backDuration * 1000).round()}ms',
                          (bFrac * 1000).round().clamp(1, 1000),
                          const Color(0xFF334155),
                          snap.phase == AttackPhase.backSwing,
                        ),
                        _phaseBlock(
                          'Fwd ${(snap.forwardDuration * 1000).round()}ms',
                          (fFrac * 1000).round().clamp(1, 1000),
                          const Color(0xFF0284C7),
                          snap.phase == AttackPhase.forwardSwing,
                        ),
                        _phaseBlock(
                          'HIT ${(snap.hitDuration * 1000).round()}ms',
                          (hFrac * 1000).round().clamp(1, 1000),
                          inComboHitWindow
                              ? const Color(0xFFEAB308)
                              : const Color(0xFF16A34A),
                          snap.phase == AttackPhase.hit,
                        ),
                        _phaseBlock(
                          'Ret ${(snap.returnDuration * 1000).round()}ms',
                          (rFrac * 1000).round().clamp(1, 1000),
                          const Color(0xFF475569),
                          snap.phase == AttackPhase.returnPhase,
                        ),
                      ],
                    ),
                  ),
                  if (snap.phase != AttackPhase.idle)
                    RepaintBoundary(
                      child: ValueListenableBuilder<double>(
                        valueListenable: game.swingProgressNotifier,
                        builder: (context, progress, _) {
                          return CustomPaint(
                            painter: _TimelinePlayheadPainter(progress),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _phaseBlock(String text, int flex, Color color, bool isActive) {
    return Expanded(
      flex: flex,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isActive ? color : color.withValues(alpha: 0.42),
          border: const Border(
            right: BorderSide(color: Color(0x66000000), width: 1),
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              text,
              style: TextStyle(
                color: isActive ? Colors.white : const Color(0xFFCBD5E1),
                fontSize: 10,
                fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _feedbackColor(CombatFeedback fb) {
    switch (fb) {
      case CombatFeedback.comboTriggered:
        return const Color(0xFF67E8F9);
      case CombatFeedback.comboMoveTriggered:
      case CombatFeedback.specialTriggered:
        return const Color(0xFFFDE047);
      case CombatFeedback.tooEarlyComboDropped:
      case CombatFeedback.windowMissed:
      case CombatFeedback.missedTargetReset:
        return const Color(0xFFF87171);
      case CombatFeedback.weaponSwitched:
        return const Color(0xFFC084FC);
      case CombatFeedback.none:
        return const Color(0xFF94A3B8);
    }
  }

  Widget _buildAbilitiesBar(HudSnapshot snap) {
    final ab = game.config.abilities;
    final isFireSet = snap.activeAbilitySet == AbilitySetType.fire;
    final canSwitchSet = snap.room == RoomType.training;

    final List<Widget> skillButtons;
    if (isFireSet) {
      // F1 Set: Fire Abilities
      final shieldCost = ab.fireShield.energyCost;
      final shieldStatus = snap.isFireShieldActive
          ? '${snap.fireShieldRemaining.round()} HP • ${snap.fireShieldDurationRemaining.toStringAsFixed(0)}s'
          : '${ab.fireShield.damagePerSecond.round()} DPS • ${ab.fireShield.absorbDamage.round()} HP';

      final chakramPhase = snap.controllableChakramPhase;
      final chakramIsFreeControl =
          chakramPhase == ChakramPhase.outbound ||
          chakramPhase == ChakramPhase.hovering;
      final chakramCost =
          chakramIsFreeControl ? 0.0 : ab.fireChakram.energyCost;
      final String chakramStatus;
      if (chakramPhase == ChakramPhase.outbound) {
        chakramStatus = 'PRESS I: STOP (5s)';
      } else if (chakramPhase == ChakramPhase.hovering) {
        chakramStatus =
            'RETURN (${snap.chakramHoverRemaining.toStringAsFixed(1)}s)';
      } else if (snap.activeChakramCount > 0) {
        chakramStatus = 'RETURNING • READY';
      } else {
        chakramStatus = '${ab.fireChakram.damagePerSecond.round()} DPS';
      }

      final chainCost = ab.fireChain.energyCost;
      final chainStatus = snap.fireSpiritActive
          ? 'HERO + SPIRIT!'
          : 'ROOT ${ab.fireChain.durationSeconds.toStringAsFixed(0)}s • ${ab.fireChain.damagePerSecond.round()} DPS';

      final spiritCost =
          snap.fireSpiritActive ? 0.0 : ab.fireSpirit.energyCost;
      final spiritStatus = snap.fireSpiritActive
          ? 'PRESS P: TELEPORT'
          : '${ab.fireSpirit.damagePerSecond.round()} DPS • BLINK';

      skillButtons = [
        _buildAbilitySlotButton(
          slot: AbilitySlot.fireShield,
          set: AbilitySetType.fire,
          cost: shieldCost,
          currentEnergy: snap.heroEnergy,
          statusText: shieldStatus,
          isHighlighted: snap.isFireShieldActive,
          accent: const Color(0xFFF97316),
        ),
        const SizedBox(width: 6),
        _buildAbilitySlotButton(
          slot: AbilitySlot.fireChakram,
          set: AbilitySetType.fire,
          cost: chakramCost,
          currentEnergy: snap.heroEnergy,
          statusText: chakramStatus,
          isHighlighted: chakramIsFreeControl,
          accent: const Color(0xFFFB923C),
        ),
        const SizedBox(width: 6),
        _buildAbilitySlotButton(
          slot: AbilitySlot.fireChain,
          set: AbilitySetType.fire,
          cost: chainCost,
          currentEnergy: snap.heroEnergy,
          statusText: chainStatus,
          isHighlighted: snap.fireSpiritActive,
          accent: const Color(0xFFEF4444),
        ),
        const SizedBox(width: 6),
        _buildAbilitySlotButton(
          slot: AbilitySlot.fireSpirit,
          set: AbilitySetType.fire,
          cost: spiritCost,
          currentEnergy: snap.heroEnergy,
          statusText: spiritStatus,
          isHighlighted: snap.fireSpiritActive,
          accent: const Color(0xFFFACC15),
        ),
      ];
    } else {
      // F2 Set: Sonic Redline Abilities
      final sonic = ab.sonicSet;

      final dashStatus = snap.isSonicMoving
          ? 'SONIC RUN • ${sonic.ultraSonicDash.holdEnergyCostPerSecond.toStringAsFixed(0)} EN/s'
          : '+${sonic.ultraSonicDash.redEnergyGain.round()} RED • HOLD: ${sonic.ultraSonicDash.holdRunSpeedMultiplier.toStringAsFixed(1)}x RUN';

      final clapStatus =
          '+${sonic.ultraSonicClap.redEnergyGain.round()} RED • +${sonic.ultraSonicClap.damageTakenBonusPercent.round()}% DMG (${sonic.ultraSonicClap.durationSeconds.toStringAsFixed(0)}s)';

      final armorStatus = snap.isKineticArmorActive
          ? '${snap.kineticArmorDamageReductionPercent.round()}% DR • ${snap.kineticArmorDurationRemaining.toStringAsFixed(0)}s'
          : 'UP TO ${sonic.kineticArmor.maxDamageReductionPercent.round()}% DR (${sonic.kineticArmor.durationSeconds.toStringAsFixed(0)}s)';

      final ocReq = sonic.overcharge.minRedEnergyRequired;
      final ocUnlocked =
          !snap.isOverchargeActive && snap.heroRedEnergy + 1e-6 >= ocReq;
      final String ocStatus;
      if (snap.isOverchargeActive) {
        ocStatus =
            'ACTIVE • 2x SPD (${snap.overchargeDurationRemaining.toStringAsFixed(0)}s)';
      } else if (ocUnlocked) {
        ocStatus = 'READY! 2x SPD (${sonic.overcharge.durationSeconds.toStringAsFixed(0)}s)';
      } else {
        ocStatus = 'NEED ${ocReq.round()} RED';
      }

      skillButtons = [
        _buildAbilitySlotButton(
          slot: AbilitySlot.fireShield,
          set: AbilitySetType.sonic,
          cost: sonic.ultraSonicDash.energyCost,
          currentEnergy: snap.heroEnergy,
          statusText: dashStatus,
          isHighlighted: snap.isSonicMoving,
          accent: const Color(0xFF38BDF8),
        ),
        const SizedBox(width: 6),
        _buildAbilitySlotButton(
          slot: AbilitySlot.fireChakram,
          set: AbilitySetType.sonic,
          cost: sonic.ultraSonicClap.energyCost,
          currentEnergy: snap.heroEnergy,
          statusText: clapStatus,
          isHighlighted: false,
          accent: const Color(0xFF22D3EE),
        ),
        const SizedBox(width: 6),
        _buildAbilitySlotButton(
          slot: AbilitySlot.fireChain,
          set: AbilitySetType.sonic,
          cost: sonic.kineticArmor.energyCost,
          currentEnergy: snap.heroEnergy,
          statusText: armorStatus,
          isHighlighted: snap.isKineticArmorActive,
          accent: const Color(0xFF818CF8),
        ),
        const SizedBox(width: 6),
        _buildAbilitySlotButton(
          slot: AbilitySlot.fireSpirit,
          set: AbilitySetType.sonic,
          cost: sonic.overcharge.energyCost,
          currentEnergy: snap.heroEnergy,
          statusText: ocStatus,
          isHighlighted: snap.isOverchargeActive || ocUnlocked,
          isAvailable: ocUnlocked,
          accent: const Color(0xFFEF4444),
        ),
      ];
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xD90F131C),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isFireSet
              ? const Color(0xFF475569)
              : const Color(0xFF0284C7),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildAbilitySetPill(
              set: AbilitySetType.fire,
              isActive: isFireSet,
              canSwitch: canSwitchSet,
            ),
            const SizedBox(width: 4),
            _buildAbilitySetPill(
              set: AbilitySetType.sonic,
              isActive: !isFireSet,
              canSwitch: canSwitchSet,
            ),
            const SizedBox(width: 8),
            ...skillButtons,
          ],
        ),
      ),
    );
  }

  Widget _buildAbilitySetPill({
    required AbilitySetType set,
    required bool isActive,
    required bool canSwitch,
  }) {
    final accent = set == AbilitySetType.fire
        ? const Color(0xFFF97316)
        : const Color(0xFF38BDF8);
    return Tooltip(
      message: canSwitch
          ? 'Switch to ${set.label} set (${set.keyLabel})'
          : 'Return to Training Room to switch ability sets',
      child: InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(6),
        onTap: () {
          game.switchAbilitySet(set);
          onRestoreGameFocus();
        },
        child: Opacity(
          opacity: isActive || canSwitch ? 1.0 : 0.45,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
            decoration: BoxDecoration(
              color: isActive
                  ? accent.withValues(alpha: 0.28)
                  : const Color(0xFF161B26),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: isActive ? accent : const Color(0xFF334155),
                width: isActive ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  set.keyLabel,
                  style: TextStyle(
                    color: isActive ? Colors.white : const Color(0xFF94A3B8),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  set.label.toUpperCase(),
                  style: TextStyle(
                    color: isActive ? accent : const Color(0xFF64748B),
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAbilitySlotButton({
    required AbilitySlot slot,
    required AbilitySetType set,
    required double cost,
    required double currentEnergy,
    required String statusText,
    required bool isHighlighted,
    required Color accent,
    bool isAvailable = true,
  }) {
    final canAfford = isAvailable && (cost <= 0 || currentEnergy + 1e-6 >= cost);
    final costLabel = cost <= 0 ? 'FREE' : '${cost.round()} EN';

    return InkWell(
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        game.triggerAbilityFromUi(slot);
        onRestoreGameFocus();
      },
      child: Opacity(
        opacity: canAfford ? 1.0 : 0.48,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: isHighlighted
                ? accent.withValues(alpha: 0.28)
                : const Color(0xFF161B26),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isHighlighted
                  ? const Color(0xFFFDE047)
                  : (canAfford
                        ? accent.withValues(alpha: 0.75)
                        : const Color(0xFF334155)),
              width: isHighlighted ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '[${slot.keyLabel}] ${slot.labelForSet(set)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: cost <= 0
                          ? const Color(0x334ADE80)
                          : const Color(0x330EA5E9),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      costLabel,
                      style: TextStyle(
                        color: cost <= 0
                            ? const Color(0xFF86EFAC)
                            : const Color(0xFF7DD3FC),
                        fontSize: 9.0,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 1),
              Text(
                statusText,
                style: TextStyle(
                  color: isHighlighted
                      ? const Color(0xFFFEF08A)
                      : const Color(0xFF94A3B8),
                  fontSize: 9.2,
                  fontWeight: isHighlighted ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeaponAndControlsBar(HudSnapshot snap) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xD90F131C),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final w in WeaponType.values)
            _buildWeaponButton(
              w,
              isActive: snap.activeWeapon == w,
              isQueued: snap.pendingWeapon == w,
            ),
          const SizedBox(width: 6),
          _buildAttackButton(
            label: '[J] Light',
            color: const Color(0xFF0EA5E9),
            onTap: () {
              game.triggerAttackFromUi(AttackKind.light);
              onRestoreGameFocus();
            },
          ),
          _buildAttackButton(
            label: '[K] Medium',
            color: const Color(0xFFF59E0B),
            onTap: () {
              game.triggerAttackFromUi(AttackKind.medium);
              onRestoreGameFocus();
            },
          ),
          _buildAttackButton(
            label: '[L] Strong',
            color: const Color(0xFFE11D48),
            onTap: () {
              game.triggerAttackFromUi(AttackKind.strong);
              onRestoreGameFocus();
            },
          ),
        ],
      ),
    );
  }

  Widget _buildWeaponButton(
    WeaponType weapon, {
    required bool isActive,
    required bool isQueued,
  }) {
    final accent = switch (weapon) {
      WeaponType.sword => const Color(0xFF38BDF8),
      WeaponType.hammer => const Color(0xFFF59E0B),
      WeaponType.spear => const Color(0xFF10B981),
    };

    return InkWell(
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(8),
      onTap: () {
        game.triggerWeaponSwitchFromUi(weapon);
        onRestoreGameFocus();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isActive
              ? accent.withValues(alpha: 0.24)
              : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive
                ? accent
                : (isQueued
                      ? const Color(0xFFFDE047)
                      : const Color(0xFF475569)),
            width: isActive ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '[${weapon.keyLabel}] ${weapon.label}',
                  style: TextStyle(
                    color: isActive ? Colors.white : const Color(0xFFCBD5E1),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (isQueued) ...[
                  const SizedBox(width: 6),
                  const Text(
                    'NEXT',
                    style: TextStyle(
                      color: Color(0xFFFDE047),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ],
            ),
            Text(
              weapon.summary,
              style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 9.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAttackButton({
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      canRequestFocus: false,
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.22),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _TimelinePlayheadPainter extends CustomPainter {
  const _TimelinePlayheadPainter(this.progress);

  final double progress;

  static final Paint _corePaint = Paint()..color = Colors.white;
  static final Paint _haloPaint = Paint()..color = const Color(0x66FFFFFF);

  @override
  void paint(Canvas canvas, Size size) {
    final x = (progress * (size.width - 3.0)).clamp(0.0, size.width - 3.0);
    canvas.drawRect(Rect.fromLTWH(x - 1.5, 0, 6.0, size.height), _haloPaint);
    canvas.drawRect(Rect.fromLTWH(x, 0, 3.0, size.height), _corePaint);
  }

  @override
  bool shouldRepaint(_TimelinePlayheadPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
