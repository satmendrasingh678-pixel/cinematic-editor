import 'dart:async';
import 'dart:math' as math;

import '../../domain/entities/editor_project.dart';
import '../../domain/entities/look.dart';
import '../../domain/entities/sticker_overlay.dart';
import '../../domain/entities/template_manifest.dart';
import '../../domain/entities/text_overlay.dart';
import '../../domain/entities/timeline_clip.dart';
import '../platform/render_bridge.dart';
import 'ffmpeg_command_builder.dart';

/// Where a render currently is. The export sheet shows [phase] as the headline
/// and [fraction] as the bar, so a long 4K export never looks stuck.
enum RenderPhase {
  /// Downloading the LUT/music/SFX, probing clips for audio.
  preparing,

  /// FFmpeg is encoding; [RenderProgress.consumed] advances here.
  rendering,

  /// Flushing the file and checking it is not empty.
  finalizing,
}

class RenderProgress {
  const RenderProgress({
    required this.phase,
    required this.fraction,
    required this.consumed,
    required this.total,
    this.message = '',
  });

  final RenderPhase phase;

  /// 0..1. Derived from FFmpeg's own `-progress` statistics, not a timer.
  final double fraction;
  final Duration consumed;
  final Duration total;
  final String message;

  int get percent => (fraction.clamp(0, 1) * 100).round();
}

class RenderCancelled implements Exception {
  const RenderCancelled();

  @override
  String toString() => 'RenderCancelled';
}

/// A render that failed for a real reason — message for the user, [log] for the
/// report. Keeping the tail of FFmpeg's output turns "export failed" into
/// something diagnosable.
class RenderException implements Exception {
  const RenderException(this.message, {this.log = ''});

  final String message;
  final String log;

  @override
  String toString() => 'RenderException($message)';
}

/// Handle for an in-flight render: await [done], or call [cancel].
class RenderTask {
  RenderTask({
    required this.outputPath,
    required this.done,
    required this.cancel,
  });

  final String outputPath;
  final Future<String> done;
  final Future<void> Function() cancel;
}

/// Part 4: the render engine.
///
/// Responsibilities, in the order a render runs:
/// 1. resolve the template's LUT/music/SFX to local files,
/// 2. probe every clip for audio (a silent clip must not break the graph),
/// 3. build the FFmpeg command (trim → LUT → xfade → 1080p60 hardware encode),
/// 4. run it, reporting progress from FFmpeg's statistics,
/// 5. verify the output file is non-empty.
///
/// All the filter maths lives in [FfmpegCommandBuilder] so it can be tested
/// without a device; this class only orchestrates.
class VideoRenderService {
  VideoRenderService({
    RenderBridge? bridge,
    FfmpegCommandBuilder? builder,
  })  : _bridge = bridge ?? createRenderBridge(),
        _builder = builder ?? const FfmpegCommandBuilder();

  final RenderBridge _bridge;
  final FfmpegCommandBuilder _builder;

  /// The font that overlays are drawn with. It is bundled under `fonts:` in
  /// pubspec, so `rootBundle` can reach it; FFmpeg needs the unpacked copy.
  static const String overlayFontAsset = 'fonts/Inter.ttf';

  String? _overlayFontPath;
  bool _overlayFontResolved = false;

  /// False on web/desktop: the UI shows "rendering is phone-only" instead of a
  /// button that cannot work.
  bool get isSupported => _bridge.isAvailable;

  /// `h264_mediacodec` on Android, `h264_videotoolbox` on iOS.
  String get hardwareEncoder => _bridge.hardwareEncoder;

  /// Export the project to an MP4.
  ///
  /// [onProgress] is called with preparing, then with each FFmpeg statistics
  /// tick, then once with finalizing.
  Future<RenderTask> startExport(
    ExportRequest request, {
    void Function(RenderProgress progress)? onProgress,
  }) async {
    final EditorProject project = request.project;
    final double totalSeconds = project.durationSeconds;
    final Duration total = project.duration;

    onProgress?.call(
      RenderProgress(
        phase: RenderPhase.preparing,
        fraction: 0,
        consumed: Duration.zero,
        total: total,
        message: 'Preparing clips',
      ),
    );

    // Probe in parallel: FFprobe is an external process, so N clips would cost
    // N round trips even though they are independent.
    final Map<String, String> assets = await _resolveAssets(project);
    final List<bool> hasAudio = await Future.wait(
      project.clips.map((TimelineClip c) => _bridge.hasAudio(c.sourcePath)),
    );

    final String outputPath = request.outputPath;
    final List<SfxTrack> sfx = resolveSfx(project, assets);
    final String? fontPath = await _overlayFont(project);
    final Map<String, String> overlayTexts = await _overlayTexts(project);
    final Map<String, String> stickers = await _stickerPaths(project);

    final FfmpegCommand command = _builder.buildExport(
      ExportRequest(
        project: project,
        outputPath: outputPath,
        encoder: request.encoder.isEmpty ? hardwareEncoder : request.encoder,
        assetPaths: assets,
        clipHasAudio: hasAudio,
        sfx: sfx,
        fontPath: fontPath,
        overlayTextPaths: overlayTexts,
        stickerPaths: stickers,
      ),
    );

    return _run(
      command: command,
      outputPath: outputPath,
      total: Duration(microseconds: (totalSeconds * 1e6).round()),
      onProgress: onProgress,
      failureMessage: 'Export failed',
    );
  }

  /// The 3-second silent look check used by the preview screen and by "Play" in
  /// the editor. Capped at [PreviewRequest.maxSeconds].
  Future<RenderTask> startPreview(
    PreviewRequest request, {
    void Function(RenderProgress progress)? onProgress,
  }) async {
    final EditorProject project = request.project;
    final Map<String, String> assets = await _resolveAssets(project);
    final String? fontPath = await _overlayFont(project);
    final Map<String, String> overlayTexts = await _overlayTexts(project);
    final Map<String, String> stickers = await _stickerPaths(project);

    final FfmpegCommand command = _builder.buildPreview(
      PreviewRequest(
        project: project,
        outputPath: request.outputPath,
        assetPaths: assets,
        maxSeconds: request.maxSeconds,
        height: request.height,
        fontPath: fontPath,
        overlayTextPaths: overlayTexts,
        stickerPaths: stickers,
      ),
    );

    final double seconds = math.min(project.durationSeconds, request.maxSeconds.toDouble());

    return _run(
      command: command,
      outputPath: request.outputPath,
      total: Duration(microseconds: (seconds * 1e6).round()),
      onProgress: onProgress,
      failureMessage: 'Preview failed',
    );
  }

  /// Length of a media file. Null when the probe fails, so the picker can fall
  /// back to a placeholder length instead of refusing the import.
  Future<Duration?> durationOf(String path) => _bridge.durationOf(path);

  /// Absolute path for a new export inside the app documents folder.
  Future<String> exportPath(String fileName) => _bridge.exportPath(fileName);

  /// Writable cache file for a derived render (preview, proxy, thumbnail).
  Future<String> cacheFile(String key, String extension) =>
      _bridge.cachePath(key, extension);

  /// 540p proxy used by the timeline for smooth scrubbing. The result is cached
  /// under [cacheKey]; a second call returns the same file.
  Future<String> ensureProxy({
    required String sourcePath,
    required String cacheKey,
  }) async {
    final String output = await _bridge.cachePath('proxy_$cacheKey', '.mp4');
    if (await _bridge.isUsableFile(output)) return output;

    final FfmpegCommand command =
        _builder.buildProxy(input: sourcePath, output: output);
    final FfmpegRunResult result = await _bridge.start(
      command.args,
      expectedDuration: Duration.zero,
    ).result;
    if (!result.success) {
      throw RenderException('Could not prepare a proxy', log: result.log);
    }
    return output;
  }

  /// A single still for the filmstrip. Failures are silent by design: a missing
  /// thumbnail draws a gradient instead of interrupting the edit.
  Future<String?> thumbnailFor({
    required String sourcePath,
    required Duration at,
    required String cacheKey,
  }) async {
    final String output = await _bridge.cachePath(
      'thumb_${cacheKey}_${at.inMilliseconds}',
      '.jpg',
    );
    if (await _bridge.isUsableFile(output)) return output;

    final FfmpegCommand command = _builder.buildThumbnail(
      input: sourcePath,
      output: output,
      at: at,
    );
    final FfmpegRunResult result =
        await _bridge.start(command.args, expectedDuration: Duration.zero).result;
    return result.success ? output : null;
  }

  /// Absolute timeline positions for the manifest's SFX cues.
  ///
  /// The manifest says "cue after clip 3"; that has to become milliseconds
  /// against the current edit, including transition overlap, or the effect
  /// lands late.
  List<SfxTrack> resolveSfx(EditorProject project, Map<String, String> assets) {
    final List<SfxTrack> tracks = <SfxTrack>[];
    for (final SfxCue cue in project.manifest.sfx) {
      final String? local = assets[cue.file];
      if (local == null || local.isEmpty) continue;

      final int index = cue.atClip - 1;
      if (index < 0 || index >= project.clips.length) continue;

      final int at = project.clipStartAt(index).inMilliseconds +
          (cue.offsetSeconds * 1000).round();
      if (at < 0) continue;
      tracks.add(SfxTrack(path: local, atMillis: at, gain: cue.gain));
    }
    return tracks;
  }

  Future<Map<String, String>> _resolveAssets(EditorProject project) async {
    final TemplateManifest manifest = project.manifest;
    final List<String> relative = <String>[
      if (manifest.grade.lutPath case final String lut when lut.isNotEmpty) lut,
      if (project.musicEnabled && manifest.music != null) manifest.music!.file,
      for (final SfxCue cue in manifest.sfx) cue.file,
    ];

    final Map<String, String> assets = <String, String>{};
    if (relative.isNotEmpty) {
      assets.addAll(await _bridge.fetchTemplateAssets(
        manifestPath: project.template.manifestPath,
        relativePaths: relative,
      ));
    }

    // The user's look comes from the app bundle, never from the template
    // folder: it is our own LUT, and a look the user picked on the monitor must
    // not quietly drop out of the file they share.
    final Look? look = project.look;
    if (look != null && look.isActive) {
      final String? lut = await _bridge.bundledAsset(look.preset.assetPath);
      if (lut == null) {
        throw RenderException(
          'The ${look.preset.name} look is missing from this build '
          '(${look.preset.assetPath}). Nothing was exported.',
        );
      }
      assets[look.preset.relativePath] = lut;
    }
    return assets;
  }

  /// The .ttf `drawtext` renders overlays with, unpacked once per app run.
  ///
  /// Resolved only when the project has text: a project without overlays must
  /// not pay for a file copy, and must still export on a build where the font
  /// asset is missing.
  /// One cache file per overlay, holding its text exactly as typed.
  ///
  /// `drawtext`'s `textfile` option is the only way to get a quote, a colon or a
  /// `%` into a burned-in caption intact — inline `text=` needs escaping at two
  /// parser levels and silently drops characters.
  Future<Map<String, String>> _overlayTexts(EditorProject project) async {
    final List<TextOverlay> overlays = project.visibleOverlays;
    if (overlays.isEmpty) return const <String, String>{};

    final Map<String, String> paths = <String, String>{};
    for (final TextOverlay overlay in overlays) {
      try {
        paths[overlay.id] = await _bridge.writeCacheFile(
          'text_${overlay.id}',
          '.txt',
          overlay.text,
        );
      } catch (error) {
        throw RenderException(
          'Could not prepare the text overlay for rendering: $error',
        );
      }
    }
    return paths;
  }

  /// Unpacks every sticker actually used by the project and maps sticker id to
  /// that cache file. Two stickers of the same art share one unpacked file.
  Future<Map<String, String>> _stickerPaths(EditorProject project) async {
    if (project.stickers.isEmpty) return const <String, String>{};

    final Map<String, String> byAsset = <String, String>{};
    final Map<String, String> paths = <String, String>{};
    for (final StickerOverlay sticker in project.stickers) {
      final String? existing = byAsset[sticker.asset];
      if (existing != null) {
        paths[sticker.id] = existing;
        continue;
      }
      final String? unpacked = await _bridge.bundledAsset(sticker.asset);
      if (unpacked == null) {
        // Same rule as text: a sticker the user placed and saw on the monitor
        // must not vanish from the file they share.
        throw RenderException(
          'Sticker art is missing from this build (${sticker.asset}). '
          'Nothing was exported.',
        );
      }
      byAsset[sticker.asset] = unpacked;
      paths[sticker.id] = unpacked;
    }
    return paths;
  }

  Future<String?> _overlayFont(EditorProject project) async {    if (project.visibleOverlays.isEmpty) return null;
    if (_overlayFontResolved) return _overlayFontPath;
    _overlayFontResolved = true;
    _overlayFontPath = await _bridge.bundledAsset(overlayFontAsset);
    if (_overlayFontPath == null) {
      // Silently dropping the text would be the worst outcome: the user typed
      // it, saw it on the monitor, and it is missing from the file they share.
      throw const RenderException(
        'Text needs the bundled Inter font, which is missing from this build. '
        'Nothing was exported.',
      );
    }
    return _overlayFontPath;
  }

  RenderTask _run({
    required FfmpegCommand command,
    required String outputPath,
    required Duration total,
    required String failureMessage,
    void Function(RenderProgress progress)? onProgress,
  }) {
    final int totalMicros = math.max(1, total.inMicroseconds);

    final FfmpegJob job = _bridge.start(
      command.args,
      expectedDuration: total,
      onProgress: (Duration consumed) {
        onProgress?.call(
          RenderProgress(
            phase: RenderPhase.rendering,
            fraction: (consumed.inMicroseconds / totalMicros).clamp(0.0, 1.0),
            consumed: consumed,
            total: total,
          ),
        );
      },
    );

    final Future<String> done = () async {
      final FfmpegRunResult result = await job.result;
      if (result.cancelled) {
        onProgress?.call(
          RenderProgress(
            phase: RenderPhase.finalizing,
            fraction: 0,
            consumed: Duration.zero,
            total: total,
            message: 'Cancelled',
          ),
        );
        throw const RenderCancelled();
      }
      if (!result.success) {
        throw RenderException(failureMessage, log: result.log);
      }

      onProgress?.call(
        RenderProgress(
          phase: RenderPhase.finalizing,
          fraction: 1,
          consumed: total,
          total: total,
          message: 'Finalising',
        ),
      );

      // A zero-byte file can still exit 0 (e.g. a killed hardware encoder), so
      // the success path checks the file itself.
      if (!await _bridge.isUsableFile(outputPath)) {
        throw RenderException(
          '$failureMessage — the output file is empty',
          log: result.log,
        );
      }
      return outputPath;
    }();

    return RenderTask(
      outputPath: outputPath,
      done: done,
      cancel: () async => job.cancel(),
    );
  }
}
