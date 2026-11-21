import 'package:material_ui/material_ui.dart';

import '../combat/combat_controller.dart';
import '../combat/movement_controller.dart';
import '../config/game_config.dart';
import '../game/combat_game.dart';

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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Top Row: Room & HP | Stats | Controls & Config Toggle
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      runSpacing: 8,
                      spacing: 8,
                      children: [
                        _buildHeroAndRoomCard(snap),
                        _buildRoomTelemetryCard(snap),
                        _buildRightControls(snap),
                      ],
                    ),
                    if (snap.bannerMessage != null) ...[
                      const SizedBox(height: 10),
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
                    const Spacer(),
                    // Bottom Center: Live 4-phase Combo Timeline + Weapon Bar
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 700),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildPhaseTimelinePanel(snap),
                            const SizedBox(height: 8),
                            _buildWeaponAndControlsBar(snap),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                // Left-side Hit Timing Log (Training Room only)
                if (snap.room == RoomType.training)
                  Positioned(
                    left: 0,
                    top: 64,
                    bottom: 180,
                    child: _buildTrainingHitLogPanel(snap),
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
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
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
            'Press J/K during HIT phase to combo. Pressing early cancels attack!',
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
                '${item.weapon.label} ${item.kind == AttackKind.fast ? 'J' : 'K'}',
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

  Widget _buildHeroAndRoomCard(HudSnapshot snap) {
    final hpRatio = snap.heroMaxHp <= 0
        ? 0.0
        : (snap.heroHp / snap.heroMaxHp).clamp(0.0, 1.0);
    final isBattle = snap.room == RoomType.battle;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xD911131A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isBattle ? const Color(0xFF991B1B) : const Color(0xFF334155),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isBattle
                  ? const Color(0x33EF4444)
                  : const Color(0x3338BDF8),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              snap.room.label.toUpperCase(),
              style: TextStyle(
                color: isBattle
                    ? const Color(0xFFFCA5A5)
                    : const Color(0xFF7DD3FC),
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
              Text(
                'HERO HP  ${snap.heroHp.toStringAsFixed(0)} / ${snap.heroMaxHp.toStringAsFixed(0)}',
                style: const TextStyle(
                  color: Color(0xFFE2E8F0),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                width: 135,
                height: 8,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: hpRatio,
                    backgroundColor: const Color(0xFF1E293B),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      hpRatio > 0.35
                          ? const Color(0xFFDC2626)
                          : const Color(0xFFF97316),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 10),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: isBattle
                  ? const Color(0xFF7DD3FC)
                  : const Color(0xFFFCA5A5),
              backgroundColor: const Color(0xFF1E293B),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () {
              game.teleportToRoom(
                isBattle ? RoomType.training : RoomType.battle,
              );
              onRestoreGameFocus();
            },
            icon: const Icon(Icons.blur_circular, size: 15),
            label: Text(
              isBattle ? 'To Training' : 'To Battle Pit',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRoomTelemetryCard(HudSnapshot snap) {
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
            child: const Text(
              'WASD: Walk • 2x WASD: Dash/Run • J/K: Attack • 1/2/3: Weapon • +/-: Zoom',
              style: TextStyle(
                color: Color(0xFFCBD5E1),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        _buildZoomControl(snap),
        if (snap.room == RoomType.training)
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
                    if (snap.nextComboIsSpecial)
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
                      ? 'HIT CONNECTED — PRESS J OR K TO COMBO!'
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
            // Proportional 4-Phase Bar with Live Playhead
            LayoutBuilder(
              builder: (context, constraints) {
                final barW = constraints.maxWidth;
                return SizedBox(
                  height: 22,
                  child: Stack(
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
                        Positioned(
                          left: (snap.totalSwingProgress * (barW - 3)).clamp(
                            0.0,
                            barW - 3,
                          ),
                          top: 0,
                          bottom: 0,
                          child: Container(
                            width: 3,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              boxShadow: const [
                                BoxShadow(color: Colors.white, blurRadius: 6),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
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
            label: '[J] Fast',
            color: const Color(0xFF0EA5E9),
            onTap: () {
              game.triggerAttackFromUi(AttackKind.fast);
              onRestoreGameFocus();
            },
          ),
          _buildAttackButton(
            label: '[K] Strong (1.5x)',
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
