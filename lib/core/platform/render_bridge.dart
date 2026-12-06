import 'dart:async';

export 'render_bridge_stub.dart'
    if (dart.library.io) 'render_bridge_io.dart';

/// Outcome of one FFmpeg run.
class FfmpegRunResult {
  const FfmpegRunResult({
    required this.success,
    required this.cancelled,
    this.returnCode,
    this.log = '',
  });

  final bool success;
  final bool cancelled;
  final int? returnCode;

  /// Tail of FFmpeg's stderr — shown in the failure sheet so a user can report
  /// a real error instead of "something went wrong".
  final String log;
}

/// A running FFmpeg session. Cancelling is cooperative: the bridge asks
/// FFmpegKit to stop and the future completes with `cancelled: true`.
abstract class FfmpegJob {
  Future<FfmpegRunResult> get result;

  void cancel();
}

/// Everything the render pipeline needs from the device, behind one seam.
///
/// The app also builds for web (used as a design preview), where there is no
/// FFmpeg and no writable documents folder: the conditional export picks the
/// stub there, so the UI still compiles and can honestly say rendering is
/// phone-only instead of failing to build.
abstract class RenderBridge {
  bool get isAvailable;

  /// Hardware H.264 encoder for this platform (MediaCodec / VideoToolbox).
  String get hardwareEncoder;

  FfmpegJob start(
    List<String> arguments, {
    required Duration expectedDuration,
    void Function(Duration consumed)? onProgress,
    void Function(String line)? onLog,
  });

  /// Length of a media file, from FFprobe metadata. Null when the probe
  /// fails, so callers can fall back to a placeholder instead of blocking.
  Future<Duration?> durationOf(String path);

  /// Whether the file has at least one audio stream. Probed before the export
  /// so the filtergraph never references an audio stream that does not exist.
  Future<bool> hasAudio(String path);

  /// Absolute path for a new export, inside the app's documents directory.
  Future<String> exportPath(String fileName);

  /// True when [path] exists and is not empty (a zero-byte render is a failure
  /// that FFmpeg can still report as success).
  Future<bool> isUsableFile(String path);

  /// Downloads the template assets referenced by a manifest and returns
  /// `manifest-relative path → local file`. Missing assets are omitted, which
  /// makes the renderer fall back to the un-graded look.
  Future<Map<String, String>> fetchTemplateAssets({
    required String manifestPath,
    required List<String> relativePaths,
  });

  /// Writable cache path for a derived file (proxy, preview, thumbnail).
  Future<String> cachePath(String key, String extension);

  /// Unpacks an asset that ships inside the app (a LUT under `assets/luts`, the
  /// bundled `.ttf`) into the cache and returns its local path.
  ///
  /// Null when nothing is bundled under [relativePath] — the caller decides
  /// whether that is a degradation (no LUT) or an error (no font to draw text
  /// with). FFmpeg needs a real file path; `rootBundle` keys are not readable
  /// by it.
  Future<String?> bundledAsset(String relativePath);

  /// Writes [contents] to a cache file and returns its path.
  ///
  /// Used for overlay text, which is handed to `drawtext` as `textfile=`: user
  /// text must reach the render verbatim, and every attempt to escape quotes,
  /// colons and percent signs inside a filtergraph eventually mangles it.
  Future<String> writeCacheFile(
    String key,
    String extension,
    String contents,
  );
}

