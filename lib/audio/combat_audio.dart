import 'combat_audio_stub.dart'
    if (dart.library.js_interop) 'combat_audio_web.dart'
    as impl;

/// Audio engine for combat sound effects (`swing.mp3` and `hit.mp3`).
abstract class CombatAudioEngine {
  /// Loads and decodes combat sound assets. Safe to call multiple times.
  Future<void> initialize();

  /// Unlocks audio output on user gesture (required by browser autoplay policy).
  void unlock();

  /// Plays `swing.mp3` fully across [durationSeconds] (faster or slower)
  /// while preserving the original pitch.
  void playSwing({required double durationSeconds});

  /// Plays `hit.mp3` when the hero strikes an enemy.
  void playHit();

  /// Stops any currently playing swing sound (e.g., on room transition).
  void stopSwing();
}

CombatAudioEngine createCombatAudioEngine() => impl.createPlatformCombatAudio();
