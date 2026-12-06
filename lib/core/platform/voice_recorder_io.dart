import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'voice_recorder.dart';

/// Phone implementation: the `record` plugin, mono AAC in the app cache.
///
/// AAC-LC at 44.1 kHz keeps a two-minute take around 2 MB, and every Android
/// and iOS device can both record it and decode it in the FFmpeg export.
VoiceRecorder createVoiceRecorder() => MicrophoneVoiceRecorder();

class MicrophoneVoiceRecorder implements VoiceRecorder {
  MicrophoneVoiceRecorder({AudioRecorder? recorder})
      : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;
  String? _path;

  @override
  Future<bool> hasPermission({bool request = true}) =>
      _recorder.hasPermission(request: request);

  @override
  Future<void> start() async {
    final Directory dir = await getTemporaryDirectory();
    final String path =
        '${dir.path}/voiceover_${DateTime.now().microsecondsSinceEpoch}.m4a';
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 128000,
        sampleRate: 44100,
        numChannels: 1,
      ),
      path: path,
    );
    _path = path;
  }

  @override
  Future<String?> stop() async {
    final String? path = await _recorder.stop();
    final String? taken = path ?? _path;
    _path = null;
    if (taken == null) return null;
    final File file = File(taken);
    // A tap-and-stop with no audio in it produces a zero-byte file; the sheet
    // asks for another take instead of adding a silent layer.
    if (!file.existsSync() || file.lengthSync() == 0) return null;
    return taken;
  }

  @override
  Future<void> cancel() async {
    final String? path = _path;
    _path = null;
    await _recorder.cancel();
    if (path == null) return;
    final File file = File(path);
    if (file.existsSync()) file.deleteSync();
  }

  @override
  Future<void> dispose() => _recorder.dispose();
}
