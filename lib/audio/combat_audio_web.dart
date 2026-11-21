import 'dart:js_interop';

import 'package:flutter/services.dart';

import 'combat_audio.dart';

@JS('combatAudioLoadSwing')
external void _jsLoadSwing(JSUint8Array bytes);

@JS('combatAudioLoadHit')
external void _jsLoadHit(JSUint8Array bytes);

@JS('combatAudioUnlock')
external void _jsUnlock();

@JS('combatAudioPlaySwing')
external void _jsPlaySwing(JSNumber durationSeconds);

@JS('combatAudioPlayHit')
external void _jsPlayHit();

@JS('combatAudioStopSwing')
external void _jsStopSwing();

class _WebCombatAudioEngine implements CombatAudioEngine {
  bool _initialized = false;

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final results = await Future.wait([
        rootBundle.load('assets/swing.mp3'),
        rootBundle.load('assets/hit.mp3'),
      ]);
      final swingData = results[0];
      final hitData = results[1];
      final swingBytes = Uint8List.fromList(
        swingData.buffer.asUint8List(
          swingData.offsetInBytes,
          swingData.lengthInBytes,
        ),
      );
      final hitBytes = Uint8List.fromList(
        hitData.buffer.asUint8List(
          hitData.offsetInBytes,
          hitData.lengthInBytes,
        ),
      );
      _jsLoadSwing(swingBytes.toJS);
      _jsLoadHit(hitBytes.toJS);
    } catch (_) {
      // Never crash gameplay if audio decoding/loading fails in a headless environment.
    }
  }

  @override
  void unlock() {
    try {
      _jsUnlock();
    } catch (_) {}
  }

  @override
  void playSwing({required double durationSeconds}) {
    if (durationSeconds <= 0) return;
    try {
      _jsPlaySwing(durationSeconds.toJS);
    } catch (_) {}
  }

  @override
  void playHit() {
    try {
      _jsPlayHit();
    } catch (_) {}
  }

  @override
  void stopSwing() {
    try {
      _jsStopSwing();
    } catch (_) {}
  }
}

CombatAudioEngine createPlatformCombatAudio() => _WebCombatAudioEngine();
