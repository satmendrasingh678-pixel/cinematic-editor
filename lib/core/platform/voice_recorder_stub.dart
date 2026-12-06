import 'voice_recorder.dart';

/// Web/desktop stub: there is no microphone capture in the preview build, so
/// the record button says so instead of failing at import time.
VoiceRecorder createVoiceRecorder() => _UnsupportedVoiceRecorder();

class _UnsupportedVoiceRecorder implements VoiceRecorder {
  @override
  Future<bool> hasPermission({bool request = true}) async => false;

  @override
  Future<void> start() async {
    throw UnsupportedError('Voiceover recording needs an Android or iOS phone');
  }

  @override
  Future<String?> stop() async => null;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async {}
}
