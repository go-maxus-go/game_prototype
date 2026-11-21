import 'combat_audio.dart';

class _NoopCombatAudioEngine implements CombatAudioEngine {
  @override
  Future<void> initialize() async {}

  @override
  void unlock() {}

  @override
  void playSwing({required double durationSeconds}) {}

  @override
  void playHit() {}

  @override
  void stopSwing() {}
}

CombatAudioEngine createPlatformCombatAudio() => _NoopCombatAudioEngine();
