export 'voice_recorder_stub.dart'
    if (dart.library.io) 'voice_recorder_io.dart';

/// Microphone capture for the voiceover tool, behind one seam.
///
/// Same shape as [RenderBridge]: the app also builds for web as a design
/// preview, where there is no microphone API (and no `dart:io`), so the
/// conditional export picks a stub that reports the limit instead of breaking
/// the build. Tests override the provider with a fake, so no plugin is loaded.
abstract class VoiceRecorder {
  /// Whether the OS grants microphone access. Asks for it when [request] is
  /// true, which is what the record button wants on first use.
  Future<bool> hasPermission({bool request = true});

  /// Starts capturing into a new file in the app cache.
  Future<void> start();

  /// Stops and returns the local path of the recording, or null when nothing
  /// usable was captured.
  Future<String?> stop();

  /// Stops and throws the take away — used when the sheet is dismissed.
  Future<void> cancel();

  Future<void> dispose();
}
