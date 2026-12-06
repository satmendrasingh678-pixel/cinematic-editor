import 'dart:async';

import 'render_bridge.dart';

/// Web/desktop stub.
///
/// The app ships to Android and iOS; the web build exists so the UI can be
/// reviewed in a browser. There is no FFmpeg there, so every render entry point
/// reports that clearly instead of crashing at import time.
RenderBridge createRenderBridge() => _UnsupportedRenderBridge();

class _UnsupportedRenderBridge implements RenderBridge {
  @override
  bool get isAvailable => false;

  @override
  String get hardwareEncoder => 'none';

  @override
  FfmpegJob start(
    List<String> arguments, {
    required Duration expectedDuration,
    void Function(Duration consumed)? onProgress,
    void Function(String line)? onLog,
  }) {
    throw UnsupportedError('Video rendering needs an Android or iOS device');
  }

  @override
  Future<Duration?> durationOf(String path) async => null;

  @override
  Future<bool> hasAudio(String path) async => false;

  @override
  Future<String> exportPath(String fileName) async {
    throw UnsupportedError('Video rendering needs an Android or iOS device');
  }

  @override
  Future<bool> isUsableFile(String path) async => false;

  @override
  Future<String> cachePath(String key, String extension) async {
    throw UnsupportedError('Video rendering needs an Android or iOS device');
  }

  @override
  Future<String?> bundledAsset(String relativePath) async => null;

  @override
  Future<String> writeCacheFile(
    String key,
    String extension,
    String contents,
  ) async =>
      throw UnsupportedError('Video rendering needs an Android or iOS device');

  @override
  Future<Map<String, String>> fetchTemplateAssets({
    required String manifestPath,
    required List<String> relativePaths,
  }) async =>
      <String, String>{};
}
