import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_session.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/media_information.dart';
import 'package:ffmpeg_kit_flutter_new_full/media_information_session.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';
import 'package:ffmpeg_kit_flutter_new_full/stream_information.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';

import '../video/ffmpeg_command_builder.dart';
import 'render_bridge.dart';

/// Mobile implementation: FFmpegKit, FFprobe, the app documents directory and
/// Firebase Storage downloads.
RenderBridge createRenderBridge() => _IoRenderBridge();

class _IoRenderBridge implements RenderBridge {
  @override
  bool get isAvailable => Platform.isAndroid || Platform.isIOS;

  @override
  String get hardwareEncoder {
    if (Platform.isAndroid) return VideoEncoders.android;
    if (Platform.isIOS) return VideoEncoders.ios;
    // Desktop runs exist only for development; MPEG-4 is always built in.
    return VideoEncoders.proxy;
  }

  @override
  FfmpegJob start(
    List<String> arguments, {
    required Duration expectedDuration,
    void Function(Duration consumed)? onProgress,
    void Function(String line)? onLog,
  }) {
    return _IoFfmpegJob(
      arguments,
      onProgress: onProgress,
      onLog: onLog,
    );
  }

  @override
  Future<Duration?> durationOf(String path) async {
    try {
      final MediaInformationSession session =
          await FFprobeKit.getMediaInformation(path);
      // FFprobe reports seconds as a decimal string ("12.345000"); it is not
      // always present for a corrupt file.
      final String? raw = session.getMediaInformation()?.getDuration();
      final double? seconds = double.tryParse(raw ?? '');
      if (seconds == null || seconds <= 0) return null;
      return Duration(microseconds: (seconds * 1e6).round());
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> hasAudio(String path) async {
    try {
      final MediaInformationSession session =
          await FFprobeKit.getMediaInformation(path);
      final MediaInformation? info = session.getMediaInformation();
      if (info == null) return false;
      return info.getStreams().any(
            (StreamInformation s) => s.getType() == 'audio',
          );
    } catch (_) {
      // A probe failure must never block an export: treat it as silent and let
      // the video render succeed without that clip's audio.
      return false;
    }
  }

  @override
  Future<String> exportPath(String fileName) async {
    final Directory docs = await getApplicationDocumentsDirectory();
    final Directory exports = Directory('${docs.path}/exports');
    if (!await exports.exists()) await exports.create(recursive: true);
    return '${exports.path}/$fileName';
  }

  @override
  Future<bool> isUsableFile(String path) async {
    final File file = File(path);
    if (!await file.exists()) return false;
    return await file.length() > 0;
  }

  @override
  Future<String> cachePath(String key, String extension) async {
    final Directory dir = await getTemporaryDirectory();
    final Directory cache = Directory('${dir.path}/cineforge');
    if (!await cache.exists()) await cache.create(recursive: true);
    final String safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return '${cache.path}/$safe$extension';
  }

  @override
  Future<String?> bundledAsset(String relativePath) async {
    if (relativePath.isEmpty) return null;
    try {
      final String localPath = await cachePath('asset_$relativePath', '');
      if (await isUsableFile(localPath)) return localPath;
      final bool unpacked = await _unpackBundled(relativePath, localPath);
      return unpacked ? localPath : null;
    } catch (error) {
      debugPrint('Bundled asset unavailable ($relativePath): $error');
      return null;
    }
  }

  @override
  Future<String> writeCacheFile(
    String key,
    String extension,
    String contents,
  ) async {
    final String path = await cachePath(key, extension);
    await File(path).writeAsString(contents, flush: true);
    return path;
  }

  @override
  Future<Map<String, String>> fetchTemplateAssets({
    required String manifestPath,
    required List<String> relativePaths,
  }) async {
    final Map<String, String> resolved = <String, String>{};
    if (relativePaths.isEmpty) return resolved;

    // `templates/<slug>/v<n>/manifest.json` → the folder its assets live in.
    final int slash = manifestPath.lastIndexOf('/');
    final String folder =
        slash > 0 ? manifestPath.substring(0, slash) : manifestPath;

    final Directory dir = await getTemporaryDirectory();
    final Directory root = Directory('${dir.path}/cineforge/assets');
    if (!await root.exists()) await root.create(recursive: true);

    for (final String relative in relativePaths) {
      try {
        final String localPath = '${root.path}/$relative';
        final File local = File(localPath);
        // Assets are immutable per manifest version, so a cached copy is
        // always current — no re-download on every preview.
        if (await local.exists() && await local.length() > 0) {
          resolved[relative] = localPath;
          continue;
        }

        // A LUT shipped inside the APK (`assets/luts/*.cube`) needs no bucket
        // and no download, so grading works on a project without Storage.
        if (await _unpackBundled(relative, localPath)) {
          resolved[relative] = localPath;
          continue;
        }

        final String remote = '$folder/$relative';
        final Directory parent = local.parent;
        if (!await parent.exists()) await parent.create(recursive: true);

        // `writeToFile` streams straight to disk instead of holding the whole
        // asset in memory; a LUT is small but music beds are not.
        await FirebaseStorage.instance.ref(remote).writeToFile(File(localPath));
        resolved[relative] = localPath;
      } catch (error) {
        // A missing LUT/SFX must degrade the render, not fail it.
        debugPrint('Template asset unavailable ($relative): $error');
      }
    }
    return resolved;
  }

  /// Copies an asset that ships inside the APK to the cache folder. Returns
  /// false when nothing is bundled under that path, which is the normal case
  /// for media that only lives in Storage.
  Future<bool> _unpackBundled(String relative, String localPath) async {
    try {
      final ByteData data = await rootBundle.load('assets/$relative');
      final File local = File(localPath);
      if (!await local.parent.exists()) {
        await local.parent.create(recursive: true);
      }
      await local.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// One FFmpegKit session, wrapped so the service sees a plain future.
class _IoFfmpegJob implements FfmpegJob {
  _IoFfmpegJob(
    this._arguments, {
    this.onProgress,
    this.onLog,
  }) {
    _start();
  }

  final List<String> _arguments;
  final void Function(Duration consumed)? onProgress;
  final void Function(String line)? onLog;

  final Completer<FfmpegRunResult> _done = Completer<FfmpegRunResult>();
  final StringBuffer _tail = StringBuffer();
  FFmpegSession? _session;
  bool _cancelRequested = false;

  @override
  Future<FfmpegRunResult> get result => _done.future;

  @override
  void cancel() {
    _cancelRequested = true;
    final FFmpegSession? session = _session;
    if (session == null) {
      // Cancelled before the session id arrived; the start callback checks
      // `_cancelRequested` and stops it as soon as it exists.
      return;
    }
    FFmpegKit.cancel(session.getSessionId());
  }

  Future<void> _start() async {
    // Arguments go through executeWithArgumentsAsync, never a command string:
    // file paths with spaces and quotes stay intact.
    final FFmpegSession session = await FFmpegKit.executeWithArgumentsAsync(
      _arguments,
      (FFmpegSession completed) async {
        final ReturnCode? code = await completed.getReturnCode();
        if (_done.isCompleted) return;
        _done.complete(
          FfmpegRunResult(
            success: ReturnCode.isSuccess(code) && !_cancelRequested,
            cancelled: ReturnCode.isCancel(code) || _cancelRequested,
            returnCode: code?.getValue(),
            log: _tail.toString(),
          ),
        );
      },
      (log) {
        final String message = log.getMessage();
        onLog?.call(message);
        // Keep only the tail: a 4K export can emit thousands of lines.
        if (_tail.length < 4000) _tail.writeln(message);
      },
      (statistics) {
        onProgress?.call(
          Duration(milliseconds: statistics.getTime()),
        );
      },
    );

    _session = session;
    if (_cancelRequested) FFmpegKit.cancel(session.getSessionId());
  }
}
