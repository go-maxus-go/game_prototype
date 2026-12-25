import 'dart:ui' as ui;

import 'package:flame/game.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'config/game_config.dart';
import 'game/combat_game.dart';
import 'ui/hud_overlay.dart';
import 'ui/training_config_panel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    // Work around a Flutter Web startup/hot-restart race where a buffered
    // SystemChannels.keyEvent raw message drains before the first KeyData
    // arrives and locks KeyEventManager._transitMode to rawKeyData, crashing
    // subsequent Web KeyData events. Sending the documented (0, 0) empty probe
    // sets transitMode to keyDataThenRawKeyData with zero side effects.
    // ignore: deprecated_member_use
    ServicesBinding.instance.keyEventManager.handleKeyData(
      const ui.KeyData(
        timeStamp: Duration.zero,
        type: ui.KeyEventType.down,
        physical: 0,
        logical: 0,
        character: null,
        synthesized: false,
      ),
    );
  }
  String yamlText;
  GameConfig initialConfig;
  try {
    yamlText = await rootBundle.loadString('assets/config/default_config.yaml');
    initialConfig = GameConfig.fromYamlString(yamlText);
  } catch (_) {
    initialConfig = GameConfig.defaults();
    yamlText = initialConfig.toYamlString();
  }
  runApp(
    CombatPrototypeApp(
      initialConfig: initialConfig,
      defaultYamlSource: yamlText,
    ),
  );
}

class CombatPrototypeApp extends StatelessWidget {
  const CombatPrototypeApp({
    super.key,
    required this.initialConfig,
    required this.defaultYamlSource,
  });

  final GameConfig initialConfig;
  final String defaultYamlSource;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Diablo-Style 2D Combat Prototype',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true)
          .copyWith(scaffoldBackgroundColor: const Color(0xFF090A0F)),
      home: GameScreen(
        initialConfig: initialConfig,
        defaultYamlSource: defaultYamlSource,
      ),
    );
  }
}

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.initialConfig,
    required this.defaultYamlSource,
  });

  final GameConfig initialConfig;
  final String defaultYamlSource;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late final CombatPrototypeGame _game;
  late GameConfig _config;
  final FocusNode _gameFocusNode = FocusNode();
  bool _isConfigOpen = false;

  @override
  void initState() {
    super.initState();
    _config = widget.initialConfig;
    _game = CombatPrototypeGame(
      initialConfig: _config,
      initialYamlSource: widget.defaultYamlSource,
    );
    _game.hudNotifier.addListener(_onHudTick);
  }

  void _onHudTick() {
    // Auto-close Training Room config panel if hero steps into the Battle Room portal
    if (_isConfigOpen && _game.hudNotifier.value.room == RoomType.battle) {
      setState(() {
        _isConfigOpen = false;
        _config = _game.config;
      });
      _game.setTextInputCaptured(false);
      _restoreGameFocus();
      return;
    }
    // Keep TrainingConfigPanel synced with live hotkey toggles (e.g. R for Always Run)
    if (!identical(_config, _game.config)) {
      setState(() {
        _config = _game.config;
      });
    }
  }

  void _restoreGameFocus() {
    _game.setTextInputCaptured(false);
    if (!_gameFocusNode.hasFocus) {
      _gameFocusNode.requestFocus();
    }
  }

  @override
  void dispose() {
    _game.hudNotifier.removeListener(_onHudTick);
    _gameFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _restoreGameFocus(),
            child: RepaintBoundary(
              child: GameWidget(
              game: _game,
              focusNode: _gameFocusNode,
              autofocus: true,
              loadingBuilder: (context) => const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Color(0xFFFBBF24)),
                    SizedBox(height: 14),
                    Text(
                      'Loading Sanctum & Sprites...',
                      style: TextStyle(
                        color: Color(0xFFE2E8F0),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              ),
            ),
          ),
          RepaintBoundary(
            child: GameHudOverlay(
            game: _game,
            isConfigOpen: _isConfigOpen,
            onRestoreGameFocus: _restoreGameFocus,
            onToggleConfig: () {
              setState(() {
                _isConfigOpen = !_isConfigOpen;
              });
              if (!_isConfigOpen) {
                _restoreGameFocus();
              }
            },
            ),
          ),
          if (_isConfigOpen)
            TrainingConfigPanel(
              config: _config,
              defaultYamlSource: widget.defaultYamlSource,
              onConfigUpdated: (updated) {
                setState(() {
                  _config = updated;
                });
                _game.applyNewConfig(updated);
                if (!_game.textInputCaptured) {
                  _restoreGameFocus();
                }
              },
              onTextFocusChanged: (focused) {
                _game.setTextInputCaptured(focused);
                if (!focused) {
                  _restoreGameFocus();
                }
              },
              onClose: () {
                setState(() {
                  _isConfigOpen = false;
                });
                _restoreGameFocus();
              },
            ),
        ],
      ),
    );
  }
}
