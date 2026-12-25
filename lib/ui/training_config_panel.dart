import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../config/game_config.dart';

class TrainingConfigPanel extends StatefulWidget {
  const TrainingConfigPanel({
    super.key,
    required this.config,
    required this.defaultYamlSource,
    required this.onConfigUpdated,
    required this.onTextFocusChanged,
    required this.onClose,
  });

  final GameConfig config;
  final String defaultYamlSource;
  final ValueChanged<GameConfig> onConfigUpdated;
  final ValueChanged<bool> onTextFocusChanged;
  final VoidCallback onClose;

  @override
  State<TrainingConfigPanel> createState() => _TrainingConfigPanelState();
}

class _TrainingConfigPanelState extends State<TrainingConfigPanel>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final TextEditingController _yamlController;
  final FocusNode _yamlFocusNode = FocusNode();

  WeaponType _selectedWeapon = WeaponType.sword;
  String? _yamlStatusMessage;
  bool _yamlStatusIsError = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _yamlController = TextEditingController(text: widget.config.toYamlString());
    _yamlFocusNode.addListener(() {
      widget.onTextFocusChanged(_yamlFocusNode.hasFocus);
    });
    _tabController.addListener(() {
      if (_tabController.index == 1 && !_yamlFocusNode.hasFocus) {
        // Keep YAML synced with any slider edits made on Tab 0
        _yamlController.text = widget.config.toYamlString();
      } else if (_tabController.index == 0 && _yamlFocusNode.hasFocus) {
        _yamlFocusNode.unfocus();
      }
    });
  }

  @override
  void didUpdateWidget(covariant TrainingConfigPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_yamlFocusNode.hasFocus && oldWidget.config != widget.config) {
      _yamlController.text = widget.config.toYamlString();
    }
  }

  @override
  void dispose() {
    if (_yamlFocusNode.hasFocus) {
      widget.onTextFocusChanged(false);
    }
    _yamlFocusNode.dispose();
    _yamlController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _emitSliderConfig(GameConfig updated) {
    widget.onConfigUpdated(updated);
    if (!_yamlFocusNode.hasFocus) {
      _yamlController.text = updated.toYamlString();
    }
  }

  void _applyYamlText() {
    try {
      final parsed = GameConfig.fromYamlString(
        _yamlController.text,
        fallback: widget.config,
      );
      widget.onConfigUpdated(parsed);
      _yamlFocusNode.unfocus();
      setState(() {
        _yamlStatusIsError = false;
        _yamlStatusMessage =
            'YAML applied! Click game or press WASD/J/K/L to test.';
      });
    } catch (e) {
      setState(() {
        _yamlStatusIsError = true;
        _yamlStatusMessage = 'YAML Error: $e';
      });
    }
  }

  void _resetDefaults() {
    final defaults = GameConfig.fromYamlString(widget.defaultYamlSource);
    _yamlController.text = defaults.toYamlString();
    _yamlFocusNode.unfocus();
    widget.onConfigUpdated(defaults);
    setState(() {
      _yamlStatusIsError = false;
      _yamlStatusMessage = 'Reset all parameters to defaults.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final panelW = (screenW * 0.38).clamp(340.0, 470.0);

    return Align(
      alignment: Alignment.centerRight,
      child: SafeArea(
        child: Container(
          width: panelW,
          margin: const EdgeInsets.only(top: 62, bottom: 12, right: 12),
          decoration: BoxDecoration(
            color: const Color(0xF210131C),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF475569), width: 1.2),
            boxShadow: const [
              BoxShadow(
                color: Color(0xAA000000),
                blurRadius: 20,
                offset: Offset(-4, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
                child: Row(
                  children: [
                    const Icon(Icons.tune, color: Color(0xFFFBBF24), size: 18),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Training Room — Combat Config',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _resetDefaults,
                      child: const Text(
                        'Reset',
                        style: TextStyle(
                          color: Color(0xFFF87171),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.close,
                        color: Color(0xFF94A3B8),
                        size: 18,
                      ),
                      tooltip: 'Close panel',
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),
              TabBar(
                controller: _tabController,
                indicatorColor: const Color(0xFFFBBF24),
                labelColor: const Color(0xFFFDE047),
                unselectedLabelColor: const Color(0xFF94A3B8),
                labelStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
                tabs: const [
                  Tab(text: 'Quick Tune (Live)'),
                  Tab(text: 'YAML Config File'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [_buildSlidersTab(), _buildYamlEditorTab()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlidersTab() {
    final cfg = widget.config;
    final weaponCfg = cfg.weaponFor(_selectedWeapon);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _sectionCard(
          title: 'Physics Movement (Mass / Force / Friction / Circle Cheat)',
          accent: const Color(0xFF34D399),
          children: [
            _sliderRow(
              label: 'Regular Run Speed (Instant Combat Speed)',
              valueText: '${cfg.hero.runSpeed.round()} px/s',
              value: cfg.hero.runSpeed.clamp(100.0, 1000.0),
              min: 100.0,
              max: 1000.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  hero: cfg.hero.copyWith(runSpeed: v.roundToDouble()),
                ),
              ),
            ),
            _sliderRow(
              label: 'Momentum Threshold (x Run Speed -> Physics)',
              valueText:
                  '${cfg.movement.sprintThresholdMultiplier.toStringAsFixed(2)}x (${(cfg.hero.runSpeed * cfg.movement.sprintThresholdMultiplier).round()} px/s)',
              value: cfg.movement.sprintThresholdMultiplier.clamp(1.0, 2.5),
              min: 1.0,
              max: 2.5,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(sprintThresholdMultiplier: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Sprint Ramp Time (1.0x -> Threshold)',
              valueText: cfg.movement.sprintRampSeconds <= 0.05
                  ? 'INSTANT (0.0s)'
                  : '${cfg.movement.sprintRampSeconds.toStringAsFixed(2)}s',
              value: cfg.movement.sprintRampSeconds.clamp(0.0, 4.0),
              min: 0.0,
              max: 4.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(sprintRampSeconds: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Hero Mass (m)',
              valueText: '${cfg.movement.heroMass.round()} kg',
              value: cfg.movement.heroMass.clamp(5.0, 300.0),
              min: 5.0,
              max: 300.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(heroMass: v.roundToDouble()),
                ),
              ),
            ),
            _sliderRow(
              label: 'Hero Force (F -> a = F / m)',
              valueText:
                  '${cfg.movement.heroForce.round()} N (${cfg.movement.linearAccelerationPxPerSec2.round()} px/s²)',
              value: cfg.movement.heroForce.clamp(50.0, 10000.0),
              min: 50.0,
              max: 10000.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(
                    heroForce: v.roundToDouble(),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Hero Radius (Min Pivot Radius & Hitbox)',
              valueText: '${cfg.hero.hitboxRadius.round()} px',
              value: cfg.hero.hitboxRadius.clamp(6.0, 150.0),
              min: 6.0,
              max: 150.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  hero: cfg.hero.copyWith(hitboxRadius: v.roundToDouble()),
                ),
              ),
            ),
            _sliderRow(
              label: 'Friction Coefficient (mu -> R_min = v² / mu·g)',
              valueText:
                  '${cfg.movement.frictionCoefficient.toStringAsFixed(2)} (${(cfg.movement.frictionCoefficient * 981.0).round()} px/s²)',
              value: cfg.movement.frictionCoefficient.clamp(0.0, 10.0),
              min: 0.0,
              max: 10.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(frictionCoefficient: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Cheating Coefficient (Circle Extra Accel = mu × c × g)',
              valueText:
                  '${cfg.movement.cheatAccelerationCoefficient.toStringAsFixed(2)} (+${(cfg.movement.frictionCoefficient * cfg.movement.cheatAccelerationCoefficient * 981.0).round()} px/s²)',
              value: cfg.movement.cheatAccelerationCoefficient.clamp(0.0, 5.0),
              min: 0.0,
              max: 5.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(
                    cheatAccelerationCoefficient: v,
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Linear Excess Drag (Above Run Speed)',
              valueText:
                  '${cfg.movement.linearExcessDragPerSecond.toStringAsFixed(2)} /s',
              value: cfg.movement.linearExcessDragPerSecond.clamp(0.0, 5.0),
              min: 0.0,
              max: 5.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(
                    linearExcessDragPerSecond: v,
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Full-Accel Turn Angle (Anti-Spam; >= angle = max)',
              valueText: cfg.movement.turnCommitFullDegrees <= 0.1
                  ? 'OFF (0°)'
                  : '${cfg.movement.turnCommitFullDegrees.round()}°',
              value: cfg.movement.turnCommitFullDegrees.clamp(0.0, 120.0),
              min: 0.0,
              max: 120.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(
                    turnCommitFullDegrees: v.roundToDouble(),
                  ),
                ),
              ),
            ),
            if (cfg.movement.turnCommitFullDegrees > 0.1)
              _sliderRow(
                label: 'Anti-Spam Ramp Steepness (Higher = Less Spam Gain)',
                valueText: cfg.movement.turnCommitRampExponent.toStringAsFixed(
                  2,
                ),
                value: cfg.movement.turnCommitRampExponent.clamp(0.0, 5.0),
                min: 0.0,
                max: 5.0,
                onChanged: (v) => _emitSliderConfig(
                  cfg.copyWith(
                    movement: cfg.movement.copyWith(turnCommitRampExponent: v),
                  ),
                ),
              ),
            _sliderRow(
              label: 'Opposite-Direction Brake (× Friction mu·g)',
              valueText:
                  '${cfg.movement.oppositeBrakeMultiplier.toStringAsFixed(2)}x (${(cfg.movement.frictionCoefficient * cfg.movement.oppositeBrakeMultiplier * 981.0).round()} px/s²)',
              value: cfg.movement.oppositeBrakeMultiplier.clamp(0.0, 5.0),
              min: 0.0,
              max: 5.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(oppositeBrakeMultiplier: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'No-Input Friction Stop (× Friction mu·g)',
              valueText:
                  '${cfg.movement.noInputBrakeMultiplier.toStringAsFixed(2)}x (${(cfg.movement.frictionCoefficient * cfg.movement.noInputBrakeMultiplier * 981.0).round()} px/s²)',
              value: cfg.movement.noInputBrakeMultiplier.clamp(0.0, 5.0),
              min: 0.0,
              max: 5.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(noInputBrakeMultiplier: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Max Speed Cap (× Run Speed)',
              valueText:
                  '${cfg.movement.maxSpeedRunMultiplier.toStringAsFixed(1)}x (${(cfg.hero.runSpeed * cfg.movement.maxSpeedRunMultiplier).round()} px/s)',
              value: cfg.movement.maxSpeedRunMultiplier.clamp(1.0, 20.0),
              min: 1.0,
              max: 20.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(maxSpeedRunMultiplier: v),
                ),
              ),
            ),
            const Divider(color: Color(0xFF334155), height: 14),
            _checkboxRow(
              label: 'Keep high momentum during attacks',
              description: cfg.hero.keepMomentumDuringAttacks
                  ? 'Checked: Preserves traversal speed above Run Speed while attacking (drive-by slashes)'
                  : 'Unchecked: Attacking drops excess speed so close-quarters combat stays precise',
              value: cfg.hero.keepMomentumDuringAttacks,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  hero: cfg.hero.copyWith(keepMomentumDuringAttacks: v),
                ),
              ),
            ),
            _checkboxRow(
              label: 'Move during attacks & combos',
              description: cfg.hero.walkDuringAttacks
                  ? 'Checked: Hero can move at Run Speed while attacking and comboing'
                  : 'Unchecked: Movement is locked during attacks (unless Keep Momentum is checked)',
              value: cfg.hero.walkDuringAttacks,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(hero: cfg.hero.copyWith(walkDuringAttacks: v)),
              ),
            ),
            _checkboxRow(
              label: 'Dash attacks (WASD + J/K/L)',
              description: cfg.hero.allowDashAttacks
                  ? 'Checked: Attacking while holding movement (e.g. W + J) dashes forward'
                  : 'Unchecked: Disables attack-dash lunge (WASD + J/K/L attacks without dashing)',
              value: cfg.hero.allowDashAttacks,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(hero: cfg.hero.copyWith(allowDashAttacks: v)),
              ),
            ),
            const Divider(color: Color(0xFF334155), height: 14),
            _checkboxRow(
              label: 'Green Grass Friction (Race Track)',
              description: cfg.movement.offTrackFrictionEnabled
                  ? 'Checked: Running off-track onto green grass slows you down'
                  : 'Unchecked: Green grass friction disabled (full speed off-track)',
              value: cfg.movement.offTrackFrictionEnabled,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  movement: cfg.movement.copyWith(offTrackFrictionEnabled: v),
                ),
              ),
            ),
            if (cfg.movement.offTrackFrictionEnabled)
              _sliderRow(
                label: 'Off-Track Grass Drag (Race Track)',
                valueText:
                    '${cfg.movement.offTrackDragPerSecond.toStringAsFixed(1)}/s',
                value: cfg.movement.offTrackDragPerSecond.clamp(0.0, 10.0),
                min: 0.0,
                max: 10.0,
                onChanged: (v) => _emitSliderConfig(
                  cfg.copyWith(
                    movement: cfg.movement.copyWith(offTrackDragPerSecond: v),
                  ),
                ),
              ),
            Row(
              children: [
                for (final layout in RaceTrackLayout.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: ChoiceChip(
                        label: Text(layout.label),
                        selected: cfg.raceTrack.layout == layout,
                        selectedColor: const Color(0xFF047857),
                        backgroundColor: const Color(0xFF1E293B),
                        labelStyle: TextStyle(
                          color: cfg.raceTrack.layout == layout
                              ? Colors.white
                              : const Color(0xFFCBD5E1),
                          fontWeight: FontWeight.w700,
                          fontSize: 11.0,
                        ),
                        onSelected: (_) => _emitSliderConfig(
                          cfg.copyWith(
                            raceTrack: cfg.raceTrack.copyWith(layout: layout),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            _sliderRow(
              label: 'Race Track Road Half-Width',
              valueText:
                  '${cfg.raceTrack.trackHalfWidth.round()} px (${(cfg.raceTrack.trackHalfWidth * 2).round()} px wide)',
              value: cfg.raceTrack.trackHalfWidth.clamp(75.0, 240.0),
              min: 75.0,
              max: 240.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  raceTrack: cfg.raceTrack.copyWith(
                    trackHalfWidth: v.roundToDouble(),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _sectionCard(
          title: 'F1 Energy & Fire Abilities (U / I / O / P)',
          accent: const Color(0xFFF97316),
          children: [
            _sliderRow(
              label: 'Max Energy',
              valueText: cfg.abilities.maxEnergy.toStringAsFixed(0),
              value: cfg.abilities.maxEnergy.clamp(20.0, 300.0),
              min: 20.0,
              max: 300.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(maxEnergy: v.roundToDouble()),
                ),
              ),
            ),
            _sliderRow(
              label: 'Energy Regen / sec',
              valueText: '${cfg.abilities.energyRegenPerSecond.toStringAsFixed(1)}/s',
              value: cfg.abilities.energyRegenPerSecond.clamp(0.0, 20.0),
              min: 0.0,
              max: 20.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(energyRegenPerSecond: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Energy Restored On Kill',
              valueText: '+${cfg.abilities.energyOnKill.toStringAsFixed(0)}',
              value: cfg.abilities.energyOnKill.clamp(0.0, 50.0),
              min: 0.0,
              max: 50.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(energyOnKill: v.roundToDouble()),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Fire Chakram Mana Cost',
              valueText: '${cfg.abilities.fireChakram.energyCost.round()} EN',
              value: cfg.abilities.fireChakram.energyCost.clamp(0.0, 100.0),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireChakram: cfg.abilities.fireChakram.copyWith(
                      energyCost: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Fire Chakram Damage (% Max HP/s)',
              valueText:
                  '${cfg.abilities.fireChakram.damageMaxHpPercentPerSecond.toStringAsFixed(1)}%/s',
              value: cfg.abilities.fireChakram.damageMaxHpPercentPerSecond
                  .clamp(0.0, 50.0),
              min: 0.0,
              max: 50.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireChakram: cfg.abilities.fireChakram.copyWith(
                      damageMaxHpPercentPerSecond: v,
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Fire Chakram Ensnared (% Max HP/s)',
              valueText:
                  '${cfg.abilities.fireChakram.ensnaredDamageMaxHpPercentPerSecond.toStringAsFixed(1)}%/s',
              value: cfg
                  .abilities
                  .fireChakram
                  .ensnaredDamageMaxHpPercentPerSecond
                  .clamp(0.0, 100.0),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireChakram: cfg.abilities.fireChakram.copyWith(
                      ensnaredDamageMaxHpPercentPerSecond: v,
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[I] Fire Spirit Mana Cost',
              valueText: '${cfg.abilities.fireSpirit.energyCost.round()} EN',
              value: cfg.abilities.fireSpirit.energyCost.clamp(0.0, 100.0),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireSpirit: cfg.abilities.fireSpirit.copyWith(
                      energyCost: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[I] Fire Spirit Damage (DPS)',
              valueText: '${cfg.abilities.fireSpirit.damagePerSecond.round()} DPS',
              value: cfg.abilities.fireSpirit.damagePerSecond.clamp(0.0, 300.0),
              min: 0.0,
              max: 300.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireSpirit: cfg.abilities.fireSpirit.copyWith(
                      damagePerSecond: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[O] Fire Ensnare Mana Cost',
              valueText: '${cfg.abilities.fireChain.energyCost.round()} EN',
              value: cfg.abilities.fireChain.energyCost.clamp(0.0, 100.0),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireChain: cfg.abilities.fireChain.copyWith(
                      energyCost: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[O] Fire Ensnare Damage (DPS)',
              valueText:
                  '${cfg.abilities.fireChain.damagePerSecond.round()} DPS • ${cfg.abilities.fireChain.durationSeconds.toStringAsFixed(1)}s',
              value: cfg.abilities.fireChain.damagePerSecond.clamp(0.0, 300.0),
              min: 0.0,
              max: 300.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireChain: cfg.abilities.fireChain.copyWith(
                      damagePerSecond: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[P] Fire Shield Mana Cost',
              valueText: '${cfg.abilities.fireShield.energyCost.round()} EN',
              value: cfg.abilities.fireShield.energyCost.clamp(0.0, 100.0),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireShield: cfg.abilities.fireShield.copyWith(
                      energyCost: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[P] Fire Shield Damage (DPS)',
              valueText:
                  '${cfg.abilities.fireShield.damagePerSecond.round()} DPS • ${cfg.abilities.fireShield.durationSeconds.round()}s',
              value: cfg.abilities.fireShield.damagePerSecond.clamp(0.0, 200.0),
              min: 0.0,
              max: 200.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireShield: cfg.abilities.fireShield.copyWith(
                      damagePerSecond: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[P] Fire Shield Absorb Barrier',
              valueText: '${cfg.abilities.fireShield.absorbDamage.round()} HP',
              value: cfg.abilities.fireShield.absorbDamage.clamp(50.0, 1000.0),
              min: 50.0,
              max: 1000.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    fireShield: cfg.abilities.fireShield.copyWith(
                      absorbDamage: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _sectionCard(
          title: 'F2 Sonic Redline Abilities (U / I / O / P)',
          accent: const Color(0xFFEF4444),
          children: [
            _sliderRow(
              label: 'Redline Decay / sec',
              valueText:
                  '${cfg.abilities.sonicSet.redEnergyDecayPerSecond.toStringAsFixed(2)}/s',
              value: cfg.abilities.sonicSet.redEnergyDecayPerSecond.clamp(
                0.0,
                5.0,
              ),
              min: 0.0,
              max: 5.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      redEnergyDecayPerSecond: v,
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Sonic Dash Mana Cost',
              valueText:
                  '${cfg.abilities.sonicSet.ultraSonicDash.energyCost.round()} EN',
              value: cfg.abilities.sonicSet.ultraSonicDash.energyCost.clamp(
                0.0,
                100.0,
              ),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicDash: cfg.abilities.sonicSet.ultraSonicDash
                          .copyWith(energyCost: v.roundToDouble()),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Sonic Dash Speed (Press U)',
              valueText:
                  '${cfg.abilities.sonicSet.ultraSonicDash.dashSpeedMultiplier.toStringAsFixed(2)}x (${((cfg.hero.dashDistance / (cfg.hero.dashDuration > 0.01 ? cfg.hero.dashDuration : 0.01)) * cfg.abilities.sonicSet.ultraSonicDash.dashSpeedMultiplier).round()} px/s)',
              value: cfg.abilities.sonicSet.ultraSonicDash.dashSpeedMultiplier
                  .clamp(0.5, 12.0),
              min: 0.5,
              max: 12.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicDash: cfg.abilities.sonicSet.ultraSonicDash
                          .copyWith(dashSpeedMultiplier: v),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Sonic Dash Distance (Press U)',
              valueText:
                  '${cfg.abilities.sonicSet.ultraSonicDash.dashDistanceMultiplier.toStringAsFixed(2)}x (${(cfg.hero.dashDistance * cfg.abilities.sonicSet.ultraSonicDash.dashDistanceMultiplier).round()} px)',
              value: cfg
                  .abilities
                  .sonicSet
                  .ultraSonicDash
                  .dashDistanceMultiplier
                  .clamp(0.5, 5.0),
              min: 0.5,
              max: 5.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicDash: cfg.abilities.sonicSet.ultraSonicDash
                          .copyWith(dashDistanceMultiplier: v),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Sonic Dash Redline Gain',
              valueText:
                  '+${cfg.abilities.sonicSet.ultraSonicDash.redEnergyGain.toStringAsFixed(1)} RED',
              value: cfg.abilities.sonicSet.ultraSonicDash.redEnergyGain.clamp(
                0.0,
                30.0,
              ),
              min: 0.0,
              max: 30.0,
              divisions: 60,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicDash: cfg.abilities.sonicSet.ultraSonicDash
                          .copyWith(redEnergyGain: v),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Hold Sonic Run Speed (Hold U)',
              valueText:
                  '${cfg.abilities.sonicSet.ultraSonicDash.holdRunSpeedMultiplier.toStringAsFixed(2)}x (${(cfg.hero.runSpeed * cfg.abilities.sonicSet.ultraSonicDash.holdRunSpeedMultiplier).round()} px/s)',
              value: cfg
                  .abilities
                  .sonicSet
                  .ultraSonicDash
                  .holdRunSpeedMultiplier
                  .clamp(1.0, 6.0),
              min: 1.0,
              max: 6.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicDash: cfg.abilities.sonicSet.ultraSonicDash
                          .copyWith(holdRunSpeedMultiplier: v),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Hold Sonic Run Turn Rate (Hold U)',
              valueText:
                  '${cfg.abilities.sonicSet.ultraSonicDash.holdTurnRateDegreesPerSecond.round()}°/s',
              value: cfg.abilities.sonicSet.ultraSonicDash
                  .holdTurnRateDegreesPerSecond
                  .clamp(45.0, 360.0),
              min: 45.0,
              max: 360.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicDash: cfg.abilities.sonicSet.ultraSonicDash
                          .copyWith(
                            holdTurnRateDegreesPerSecond: v.roundToDouble(),
                          ),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[U] Hold Sonic Run Energy / sec',
              valueText:
                  '${cfg.abilities.sonicSet.ultraSonicDash.holdEnergyCostPerSecond.toStringAsFixed(2)} EN/s',
              value: cfg.abilities.sonicSet.ultraSonicDash
                  .holdEnergyCostPerSecond
                  .clamp(0.0, 10.0),
              min: 0.0,
              max: 10.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicDash: cfg.abilities.sonicSet.ultraSonicDash
                          .copyWith(holdEnergyCostPerSecond: v),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[I] Sonic Clap Mana Cost',
              valueText:
                  '${cfg.abilities.sonicSet.ultraSonicClap.energyCost.round()} EN',
              value: cfg.abilities.sonicSet.ultraSonicClap.energyCost.clamp(
                0.0,
                100.0,
              ),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicClap: cfg.abilities.sonicSet.ultraSonicClap
                          .copyWith(energyCost: v.roundToDouble()),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[I] Sonic Clap Redline Gain',
              valueText:
                  '+${cfg.abilities.sonicSet.ultraSonicClap.redEnergyGain.toStringAsFixed(1)} RED',
              value: cfg.abilities.sonicSet.ultraSonicClap.redEnergyGain.clamp(
                0.0,
                30.0,
              ),
              min: 0.0,
              max: 30.0,
              divisions: 60,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicClap: cfg.abilities.sonicSet.ultraSonicClap
                          .copyWith(redEnergyGain: v),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[I] Sonic Clap Disorient Bonus DMG',
              valueText:
                  '+${cfg.abilities.sonicSet.ultraSonicClap.damageTakenBonusPercent.round()}% (${cfg.abilities.sonicSet.ultraSonicClap.durationSeconds.toStringAsFixed(1)}s)',
              value: cfg.abilities.sonicSet.ultraSonicClap
                  .damageTakenBonusPercent
                  .clamp(0.0, 150.0),
              min: 0.0,
              max: 150.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      ultraSonicClap: cfg.abilities.sonicSet.ultraSonicClap
                          .copyWith(damageTakenBonusPercent: v.roundToDouble()),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[O] Kinetic Armor Mana Cost',
              valueText:
                  '${cfg.abilities.sonicSet.kineticArmor.energyCost.round()} EN',
              value: cfg.abilities.sonicSet.kineticArmor.energyCost.clamp(
                0.0,
                100.0,
              ),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      kineticArmor: cfg.abilities.sonicSet.kineticArmor
                          .copyWith(energyCost: v.roundToDouble()),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[O] Kinetic Armor Redline / Hit',
              valueText:
                  '+${cfg.abilities.sonicSet.kineticArmor.redEnergyOnHit.toStringAsFixed(1)} RED',
              value: cfg.abilities.sonicSet.kineticArmor.redEnergyOnHit.clamp(
                0.0,
                20.0,
              ),
              min: 0.0,
              max: 20.0,
              divisions: 40,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      kineticArmor: cfg.abilities.sonicSet.kineticArmor
                          .copyWith(redEnergyOnHit: v),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[O] Kinetic Armor Redline / Dash Bump',
              valueText:
                  '+${cfg.abilities.sonicSet.kineticArmor.redEnergyOnDashBump.toStringAsFixed(1)} RED',
              value: cfg.abilities.sonicSet.kineticArmor.redEnergyOnDashBump
                  .clamp(0.0, 20.0),
              min: 0.0,
              max: 20.0,
              divisions: 40,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      kineticArmor: cfg.abilities.sonicSet.kineticArmor
                          .copyWith(redEnergyOnDashBump: v),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[O] Kinetic Armor Max DR (at 100 Red)',
              valueText:
                  '${cfg.abilities.sonicSet.kineticArmor.maxDamageReductionPercent.round()}% (${cfg.abilities.sonicSet.kineticArmor.durationSeconds.round()}s)',
              value: cfg.abilities.sonicSet.kineticArmor
                  .maxDamageReductionPercent
                  .clamp(10.0, 95.0),
              min: 10.0,
              max: 95.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      kineticArmor: cfg.abilities.sonicSet.kineticArmor
                          .copyWith(
                            maxDamageReductionPercent: v.roundToDouble(),
                          ),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[P] Overcharge Mana Cost',
              valueText:
                  '${cfg.abilities.sonicSet.overcharge.energyCost.round()} EN',
              value: cfg.abilities.sonicSet.overcharge.energyCost.clamp(
                0.0,
                100.0,
              ),
              min: 0.0,
              max: 100.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      overcharge: cfg.abilities.sonicSet.overcharge.copyWith(
                        energyCost: v.roundToDouble(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: '[P] Overcharge Speed Bonus / Duration',
              valueText:
                  '+${cfg.abilities.sonicSet.overcharge.moveSpeedBonusPercent.round()}% (${cfg.abilities.sonicSet.overcharge.durationSeconds.round()}s)',
              value: cfg.abilities.sonicSet.overcharge.moveSpeedBonusPercent
                  .clamp(20.0, 200.0),
              min: 20.0,
              max: 200.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  abilities: cfg.abilities.copyWith(
                    sonicSet: cfg.abilities.sonicSet.copyWith(
                      overcharge: cfg.abilities.sonicSet.overcharge.copyWith(
                        moveSpeedBonusPercent: v.roundToDouble(),
                        attackSpeedBonusPercent: v.roundToDouble(),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _sectionCard(
          title: 'Global Combo Mechanics',
          accent: const Color(0xFF38BDF8),
          children: [
            _sliderRow(
              label: 'Combo Speed Increase / Hit',
              valueText:
                  '+${cfg.combo.speedIncreasePercent.toStringAsFixed(1)}%',
              value: cfg.combo.speedIncreasePercent,
              min: 0.0,
              max: 60.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  combo: cfg.combo.copyWith(speedIncreasePercent: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Weapon Special Every Nth Combo Hit',
              valueText: 'Every #${cfg.combo.specialEveryNthHit}',
              value: cfg.combo.specialEveryNthHit.toDouble(),
              min: 2,
              max: 6,
              divisions: 4,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  combo: cfg.combo.copyWith(specialEveryNthHit: v.round()),
                ),
              ),
            ),
            _checkboxRow(
              label: 'Skip return animation on combo',
              description: cfg.combo.skipReturnOnCombo
                  ? 'Checked: Skips Return phase and starts next combo hit right after Hit'
                  : 'Unchecked: Plays full attack animation (including Return) before next combo hit',
              value: cfg.combo.skipReturnOnCombo,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  combo: cfg.combo.copyWith(skipReturnOnCombo: v),
                ),
              ),
            ),
            _checkboxRow(
              label: 'Buffer predefined weapon combos early',
              description: cfg.combo.allowEarlyComboBuffer
                  ? 'Checked: Predefined weapon combos can be dialed early; non-combo keys require Hit-window timing'
                  : 'Unchecked: Strict Hit-window timing required for every attack',
              value: cfg.combo.allowEarlyComboBuffer,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  combo: cfg.combo.copyWith(allowEarlyComboBuffer: v),
                ),
              ),
            ),
            _checkboxRow(
              label: 'Cancel hit on early press',
              description: cfg.combo.cancelHitOnEarlyPress
                  ? 'Checked: Cancels current attack and restarts from frame 0 on non-combo early press'
                  : 'Unchecked: Ignores non-combo early input, proceeds with hit, and breaks combo',
              value: cfg.combo.cancelHitOnEarlyPress,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  combo: cfg.combo.copyWith(cancelHitOnEarlyPress: v),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Weapon selector segmented buttons
        Row(
          children: [
            for (final w in WeaponType.values)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ChoiceChip(
                    label: Text('[${w.keyLabel}] ${w.label}'),
                    selected: _selectedWeapon == w,
                    selectedColor: const Color(0xFF0284C7),
                    backgroundColor: const Color(0xFF1E293B),
                    labelStyle: TextStyle(
                      color: _selectedWeapon == w
                          ? Colors.white
                          : const Color(0xFFCBD5E1),
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                    onSelected: (_) => setState(() => _selectedWeapon = w),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _sectionCard(
          title: '${weaponCfg.type.label} — Geometry & 3rd-Hit Special',
          accent: const Color(0xFFFBBF24),
          children: [
            _sliderRow(
              label: 'Attack Range',
              valueText: '${weaponCfg.range.toStringAsFixed(0)} px',
              value: weaponCfg.range.clamp(30.0, 320.0),
              min: 30.0,
              max: 320.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.withWeapon(weaponCfg.copyWith(range: v)),
              ),
            ),
            _sliderRow(
              label: 'Attack Cone Angle',
              valueText: '${weaponCfg.angleDegrees.toStringAsFixed(0)}°',
              value: weaponCfg.angleDegrees.clamp(15.0, 360.0),
              min: 15.0,
              max: 360.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.withWeapon(weaponCfg.copyWith(angleDegrees: v)),
              ),
            ),
            if (weaponCfg.type == WeaponType.sword)
              _sliderRow(
                label: '3rd-Hit 360° Spin Radius',
                valueText:
                    '${weaponCfg.specialSpinRange.toStringAsFixed(0)} px',
                value: weaponCfg.specialSpinRange.clamp(40.0, 300.0),
                min: 40.0,
                max: 300.0,
                onChanged: (v) => _emitSliderConfig(
                  cfg.withWeapon(weaponCfg.copyWith(specialSpinRange: v)),
                ),
              ),
            if (weaponCfg.type == WeaponType.hammer)
              _sliderRow(
                label: '3rd-Hit Ground Stun Duration',
                valueText:
                    '${weaponCfg.specialStunDurationSeconds.toStringAsFixed(2)}s',
                value: weaponCfg.specialStunDurationSeconds.clamp(0.2, 5.0),
                min: 0.2,
                max: 5.0,
                onChanged: (v) => _emitSliderConfig(
                  cfg.withWeapon(
                    weaponCfg.copyWith(specialStunDurationSeconds: v),
                  ),
                ),
              ),
            if (weaponCfg.type == WeaponType.spear) ...[
              _sliderRow(
                label: '3rd-Hit Range Multiplier',
                valueText:
                    '${weaponCfg.specialRangeMultiplier.toStringAsFixed(2)}x',
                value: weaponCfg.specialRangeMultiplier.clamp(1.0, 2.5),
                min: 1.0,
                max: 2.5,
                onChanged: (v) => _emitSliderConfig(
                  cfg.withWeapon(weaponCfg.copyWith(specialRangeMultiplier: v)),
                ),
              ),
              _sliderRow(
                label: '3rd-Hit Pushback Distance',
                valueText:
                    '${weaponCfg.specialKnockbackDistance.toStringAsFixed(0)} px',
                value: weaponCfg.specialKnockbackDistance.clamp(0.0, 260.0),
                min: 0.0,
                max: 260.0,
                onChanged: (v) => _emitSliderConfig(
                  cfg.withWeapon(
                    weaponCfg.copyWith(specialKnockbackDistance: v),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        _buildAttackEditorCard(
          title: '${weaponCfg.type.label} — Light Attack (Key J)',
          accent: const Color(0xFF0EA5E9),
          atk: weaponCfg.lightAttack,
          onChanged: (updatedAtk) => _emitSliderConfig(
            cfg.withWeapon(weaponCfg.copyWith(lightAttack: updatedAtk)),
          ),
        ),
        const SizedBox(height: 10),
        _buildAttackEditorCard(
          title: '${weaponCfg.type.label} — Medium Attack (Key K)',
          accent: const Color(0xFFF59E0B),
          atk: weaponCfg.mediumAttack,
          headerTrailing: TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () {
              final l = weaponCfg.lightAttack;
              _emitSliderConfig(
                cfg.withWeapon(
                  weaponCfg.copyWith(
                    mediumAttack: weaponCfg.mediumAttack.copyWith(
                      backSwing: l.backSwing * 1.25,
                      forwardSwing: l.forwardSwing * 1.25,
                      hit: l.hit * 1.25,
                      returnPhase: l.returnPhase * 1.25,
                      damage: l.damage * 1.25,
                    ),
                  ),
                ),
              );
            },
            child: const Text(
              'Set 1.25x Light',
              style: TextStyle(
                color: Color(0xFFFDE047),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          onChanged: (updatedAtk) => _emitSliderConfig(
            cfg.withWeapon(weaponCfg.copyWith(mediumAttack: updatedAtk)),
          ),
        ),
        const SizedBox(height: 10),
        _buildAttackEditorCard(
          title: '${weaponCfg.type.label} — Strong Attack (Key L)',
          accent: const Color(0xFFF43F5E),
          atk: weaponCfg.strongAttack,
          headerTrailing: TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () {
              final l = weaponCfg.lightAttack;
              _emitSliderConfig(
                cfg.withWeapon(
                  weaponCfg.copyWith(
                    strongAttack: weaponCfg.strongAttack.copyWith(
                      backSwing: l.backSwing * 1.5,
                      forwardSwing: l.forwardSwing * 1.5,
                      hit: l.hit * 1.5,
                      returnPhase: l.returnPhase * 1.5,
                      damage: l.damage * 1.5,
                    ),
                  ),
                ),
              );
            },
            child: const Text(
              'Set 1.5x Light',
              style: TextStyle(
                color: Color(0xFFFDA4AF),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          onChanged: (updatedAtk) => _emitSliderConfig(
            cfg.withWeapon(weaponCfg.copyWith(strongAttack: updatedAtk)),
          ),
        ),
        const SizedBox(height: 10),
        _sectionCard(
          title: 'Hero HP, Dummy & Battle Monsters',
          accent: const Color(0xFFA855F7),
          children: [
            _sliderRow(
              label: 'Hero Max HP',
              valueText: cfg.hero.maxHp.toStringAsFixed(0),
              value: cfg.hero.maxHp.clamp(50.0, 1000.0),
              min: 50.0,
              max: 1000.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(hero: cfg.hero.copyWith(maxHp: v)),
              ),
            ),
            _sliderRow(
              label: 'Dummy Regen Delay',
              valueText:
                  '${cfg.trainingRoom.dummyRegenDelaySeconds.toStringAsFixed(1)}s',
              value: cfg.trainingRoom.dummyRegenDelaySeconds.clamp(0.5, 10.0),
              min: 0.5,
              max: 10.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  trainingRoom: cfg.trainingRoom.copyWith(
                    dummyRegenDelaySeconds: v,
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Battle Room Size (x Camera)',
              valueText:
                  '${cfg.battleRoom.cameraSizeMultiplier.toStringAsFixed(2)}x',
              value: cfg.battleRoom.cameraSizeMultiplier.clamp(1.0, 6.0),
              min: 1.0,
              max: 6.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(cameraSizeMultiplier: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Battle Spawn Interval',
              valueText:
                  '${cfg.battleRoom.spawnIntervalSeconds.toStringAsFixed(1)}s',
              value: cfg.battleRoom.spawnIntervalSeconds.clamp(1.0, 15.0),
              min: 1.0,
              max: 15.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(spawnIntervalSeconds: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Monsters Per Spawn (Start)',
              valueText: '${cfg.battleRoom.baseMonstersPerSpawn}',
              value: cfg.battleRoom.baseMonstersPerSpawn
                  .toDouble()
                  .clamp(1.0, 10.0),
              min: 1.0,
              max: 10.0,
              divisions: 9,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    baseMonstersPerSpawn: v.round(),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Add Extra Monsters Every',
              valueText: cfg.battleRoom.extraMonsterIntervalSeconds <= 0.0
                  ? 'OFF'
                  : '${cfg.battleRoom.extraMonsterIntervalSeconds.round()}s (${(cfg.battleRoom.extraMonsterIntervalSeconds / 60.0).toStringAsFixed(1)}m)',
              value: cfg.battleRoom.extraMonsterIntervalSeconds.clamp(
                0.0,
                300.0,
              ),
              min: 0.0,
              max: 300.0,
              divisions: 30,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    extraMonsterIntervalSeconds: v.roundToDouble(),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Extra Monsters Added / Step',
              valueText: '+${cfg.battleRoom.extraMonstersPerInterval}',
              value: cfg.battleRoom.extraMonstersPerInterval
                  .toDouble()
                  .clamp(0.0, 5.0),
              min: 0.0,
              max: 5.0,
              divisions: 5,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    extraMonstersPerInterval: v.round(),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Max Active Monsters',
              valueText: '${cfg.battleRoom.maxActiveMonsters}',
              value: cfg.battleRoom.maxActiveMonsters
                  .toDouble()
                  .clamp(5.0, 100.0),
              min: 5.0,
              max: 100.0,
              divisions: 19,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    maxActiveMonsters: v.round(),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Monster Drop Chance',
              valueText:
                  '${(cfg.battleRoom.monsterDropChance * 100).round()}%',
              value: cfg.battleRoom.monsterDropChance.clamp(0.0, 1.0),
              min: 0.0,
              max: 1.0,
              divisions: 20,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(monsterDropChance: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Drop Split (Heal / Energy)',
              valueText:
                  '${cfg.battleRoom.healDropSharePercent.round()}% Heal / ${cfg.battleRoom.energyDropSharePercent.round()}% EN',
              value: cfg.battleRoom.healDropSharePercent.clamp(0.0, 100.0),
              min: 0.0,
              max: 100.0,
              divisions: 20,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(healDropSharePercent: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Health Drop Heal (% Max HP)',
              valueText:
                  '${cfg.battleRoom.healthPackHealPercent.round()}%',
              value: cfg.battleRoom.healthPackHealPercent.clamp(5.0, 100.0),
              min: 5.0,
              max: 100.0,
              divisions: 19,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(healthPackHealPercent: v),
                ),
              ),
            ),
            _sliderRow(
              label: 'Energy Drop Restore (% Max Energy)',
              valueText:
                  '${cfg.battleRoom.energyPackRestorePercent.round()}%',
              value: cfg.battleRoom.energyPackRestorePercent.clamp(5.0, 100.0),
              min: 5.0,
              max: 100.0,
              divisions: 19,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    energyPackRestorePercent: v,
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Melee Monster Base HP',
              valueText: cfg.battleRoom.meleeMonster.maxHp.toStringAsFixed(0),
              value: cfg.battleRoom.meleeMonster.maxHp.clamp(20.0, 500.0),
              min: 20.0,
              max: 500.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    meleeMonster: cfg.battleRoom.meleeMonster.copyWith(
                      maxHp: v,
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Ranged Attack Distance (Screen Fraction)',
              valueText:
                  '${(cfg.battleRoom.rangedMonster.attackRangeScreenFraction * 100).round()}% screen',
              value: cfg.battleRoom.rangedMonster.attackRangeScreenFraction
                  .clamp(0.15, 1.0),
              min: 0.15,
              max: 1.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    rangedMonster: cfg.battleRoom.rangedMonster.copyWith(
                      attackRangeScreenFraction: v,
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Stone Max Travel Range (Screen Fraction)',
              valueText:
                  '${(cfg.battleRoom.rangedMonster.projectileMaxRangeScreenFraction * 100).round()}% screen',
              value: cfg
                  .battleRoom
                  .rangedMonster
                  .projectileMaxRangeScreenFraction
                  .clamp(0.15, 1.2),
              min: 0.15,
              max: 1.2,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    rangedMonster: cfg.battleRoom.rangedMonster.copyWith(
                      projectileMaxRangeScreenFraction: v,
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Stone Projectile Speed',
              valueText:
                  '${cfg.battleRoom.rangedMonster.projectileSpeed.round()} px/s',
              value: cfg.battleRoom.rangedMonster.projectileSpeed.clamp(
                150.0,
                1200.0,
              ),
              min: 150.0,
              max: 1200.0,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    rangedMonster: cfg.battleRoom.rangedMonster.copyWith(
                      projectileSpeed: v.roundToDouble(),
                    ),
                  ),
                ),
              ),
            ),
            _sliderRow(
              label: 'Ranged Retreat Trigger (% of Throw Range)',
              valueText:
                  '${(cfg.battleRoom.rangedMonster.retreatTriggerFraction * 100).round()}%',
              value: cfg.battleRoom.rangedMonster.retreatTriggerFraction.clamp(
                0.0,
                0.85,
              ),
              min: 0.0,
              max: 0.85,
              onChanged: (v) => _emitSliderConfig(
                cfg.copyWith(
                  battleRoom: cfg.battleRoom.copyWith(
                    rangedMonster: cfg.battleRoom.rangedMonster.copyWith(
                      retreatTriggerFraction: v,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAttackEditorCard({
    required String title,
    required Color accent,
    required AttackPhaseConfig atk,
    required ValueChanged<AttackPhaseConfig> onChanged,
    Widget? headerTrailing,
  }) {
    return _sectionCard(
      title: title,
      accent: accent,
      trailing: headerTrailing,
      children: [
        _sliderRow(
          label: '1. Back Swing',
          valueText: '${(atk.backSwing * 1000).round()} ms',
          value: atk.backSwing.clamp(0.02, 0.80),
          min: 0.02,
          max: 0.80,
          onChanged: (v) => onChanged(atk.copyWith(backSwing: v)),
        ),
        _sliderRow(
          label: '2. Forward Swing',
          valueText: '${(atk.forwardSwing * 1000).round()} ms',
          value: atk.forwardSwing.clamp(0.02, 0.80),
          min: 0.02,
          max: 0.80,
          onChanged: (v) => onChanged(atk.copyWith(forwardSwing: v)),
        ),
        _sliderRow(
          label: '3. Hit (Combo Window)',
          valueText: '${(atk.hit * 1000).round()} ms',
          value: atk.hit.clamp(0.03, 0.80),
          min: 0.03,
          max: 0.80,
          onChanged: (v) => onChanged(atk.copyWith(hit: v)),
        ),
        _sliderRow(
          label: '4. Return',
          valueText: '${(atk.returnPhase * 1000).round()} ms',
          value: atk.returnPhase.clamp(0.02, 0.80),
          min: 0.02,
          max: 0.80,
          onChanged: (v) => onChanged(atk.copyWith(returnPhase: v)),
        ),
        _sliderRow(
          label: 'Attack Dash Distance',
          valueText: '${atk.dashDistance.toStringAsFixed(0)} px',
          value: atk.dashDistance.clamp(0.0, 420.0),
          min: 0.0,
          max: 420.0,
          onChanged: (v) => onChanged(atk.copyWith(dashDistance: v)),
        ),
        _sliderRow(
          label: 'Base Damage',
          valueText: atk.damage.toStringAsFixed(1),
          value: atk.damage.clamp(1.0, 200.0),
          min: 1.0,
          max: 200.0,
          onChanged: (v) => onChanged(atk.copyWith(damage: v)),
        ),
      ],
    );
  }

  Widget _buildYamlEditorTab() {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Edit any movement, weapon, combo, hero, dummy, or monster parameter in YAML below, then click "Save & Apply YAML" (or press Ctrl+S).',
            style: TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          if (_yamlStatusMessage != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _yamlStatusIsError
                    ? const Color(0x33EF4444)
                    : const Color(0x3322C55E),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _yamlStatusIsError
                      ? const Color(0xFFEF4444)
                      : const Color(0xFF22C55E),
                ),
              ),
              child: Text(
                _yamlStatusMessage!,
                style: TextStyle(
                  color: _yamlStatusIsError
                      ? const Color(0xFFFCA5A5)
                      : const Color(0xFF86EFAC),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.keyS, control: true):
                    _applyYamlText,
                const SingleActivator(LogicalKeyboardKey.keyS, meta: true):
                    _applyYamlText,
              },
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF090B10),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFF334155)),
                ),
                child: TextField(
                  controller: _yamlController,
                  focusNode: _yamlFocusNode,
                  maxLines: null,
                  expands: true,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: Color(0xFFE2E8F0),
                    height: 1.38,
                  ),
                  decoration: const InputDecoration(
                    contentPadding: EdgeInsets.all(10),
                    border: InputBorder.none,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF16A34A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _applyYamlText,
                  icon: const Icon(Icons.check_circle_outline, size: 17),
                  label: const Text(
                    'Save & Apply YAML',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required Color accent,
    required List<Widget> children,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF161B26),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
  }

  Widget _checkboxRow({
    required String label,
    required String description,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 2),
      child: InkWell(
        onTap: () => onChanged(!value),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 20,
                width: 20,
                child: Checkbox(
                  value: value,
                  activeColor: const Color(0xFF38BDF8),
                  checkColor: Colors.black,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (v) {
                    if (v != null) onChanged(v);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 10.0,
                        fontWeight: FontWeight.w500,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    int? divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                valueText,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 3.0,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12.0),
              activeTrackColor: const Color(0xFF38BDF8),
              inactiveTrackColor: const Color(0xFF334155),
              thumbColor: Colors.white,
            ),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
