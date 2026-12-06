import '../../domain/entities/audio_track.dart';
import '../../domain/entities/editor_project.dart';
import '../../domain/entities/look.dart';
import '../../domain/entities/sticker_overlay.dart';
import '../../domain/entities/template_manifest.dart';
import '../../domain/entities/text_overlay.dart';
import '../../domain/entities/timeline_clip.dart';

/// A fully resolved FFmpeg invocation.
///
/// Arguments are kept as a list, not a shell string: FFmpegKit takes a list, so
/// nothing can be mangled by quoting. [toDisplayString] exists for logs and for
/// the "what will run" debug panel.
class FfmpegCommand {
  const FfmpegCommand(this.args);

  final List<String> args;

  String toDisplayString() => <String>['ffmpeg', ...args]
      .map((String a) => a.contains(' ') ? "'$a'" : a)
      .join(' ');

  @override
  String toString() => toDisplayString();
}

/// One sound effect placed at an absolute timeline position.
///
/// The manifest stores cues as "at clip N"; the screen resolves them to
/// milliseconds against the *current* edit, which is why this type exists
/// instead of passing `SfxCue` straight through.
class SfxTrack {
  const SfxTrack({
    required this.path,
    required this.atMillis,
    required this.gain,
  });

  final String path;
  final int atMillis;
  final double gain;
}

/// Hardware encoders only — never libx264/x265, which are the GPL parts the
/// FFmpeg build deliberately leaves out.
abstract final class VideoEncoders {
  static const String android = 'h264_mediacodec';
  static const String ios = 'h264_videotoolbox';

  /// Built-in MPEG-4 part 2 encoder: always present, no licensing question,
  /// and good enough for 540p proxies and the 3-second silent preview.
  static const String proxy = 'mpeg4';
}

class ExportRequest {
  const ExportRequest({
    required this.project,
    required this.outputPath,
    required this.encoder,
    this.assetPaths = const <String, String>{},
    this.clipHasAudio = const <bool>[],
    this.sfx = const <SfxTrack>[],
    this.fontPath,
    this.overlayTextPaths = const <String, String>{},
    this.stickerPaths = const <String, String>{},
  });

  final EditorProject project;

  /// Where the finished MP4 is written.
  final String outputPath;

  /// Encoder name — see [VideoEncoders].
  final String encoder;

  /// Manifest-relative path (`luts/kgf.cube`, `music/x.m4a`) → local file.
  /// The asset cache fills this in; a missing LUT simply skips grading.
  final Map<String, String> assetPaths;

  /// One entry per clip, from FFprobe. Missing entries count as "no audio", so
  /// a silent clip can never break the filtergraph.
  final List<bool> clipHasAudio;

  /// Pre-resolved sound-effect cues.
  final List<SfxTrack> sfx;

  /// Local path of the bundled .ttf that `drawtext` renders overlays with.
  /// Null means no font was unpacked, so text overlays cannot be burned in —
  /// [FfmpegCommandBuilder.buildExport] says so instead of silently dropping
  /// the user's text.
  final String? fontPath;

  /// Overlay id → cache file holding that overlay's text, used as `textfile=`.
  /// One file per overlay keeps the text verbatim: quotes, colons, `%` and
  /// newlines all survive, which no amount of filtergraph escaping manages.
  final Map<String, String> overlayTextPaths;

  /// Sticker id → cache file holding that sticker's PNG. The APK asset is
  /// unpacked into the cache first, because FFmpeg opens files, not assets.
  final Map<String, String> stickerPaths;
}

class PreviewRequest {
  const PreviewRequest({
    required this.project,
    required this.outputPath,
    this.assetPaths = const <String, String>{},
    this.maxSeconds = 3,
    this.height = 540,
    this.fontPath,
    this.overlayTextPaths = const <String, String>{},
    this.stickerPaths = const <String, String>{},
  });

  final EditorProject project;
  final String outputPath;
  final Map<String, String> assetPaths;

  /// The brief asks for a 3-second silent preview.
  final int maxSeconds;

  /// Proxy height; width follows the source aspect ratio.
  final int height;

  /// See [ExportRequest.fontPath].
  final String? fontPath;

  /// See [ExportRequest.overlayTextPaths].
  final Map<String, String> overlayTextPaths;

  /// See [ExportRequest.stickerPaths].
  final Map<String, String> stickerPaths;
}

/// Turns an [EditorProject] into FFmpeg arguments.
///
/// Pure Dart with no FFmpeg import: every filter string and every xfade offset
/// is unit-tested on a desktop CI runner, which is the only way to trust a
/// filtergraph you cannot execute on the build machine.
class FfmpegCommandBuilder {
  const FfmpegCommandBuilder();

  // ---------------------------------------------------------------------------
  // Export: trim + LUT + xfade + hardware encode
  // ---------------------------------------------------------------------------

  FfmpegCommand buildExport(ExportRequest request) {
    final EditorProject project = request.project;
    if (project.clips.isEmpty) {
      throw ArgumentError('Cannot render a project with no clips');
    }

    final List<String> args = <String>['-hide_banner', '-y'];

    // ---- Inputs -------------------------------------------------------------
    // `-ss` before `-i` gives a fast *and* accurate seek in modern FFmpeg,
    // because it decodes forward to the exact frame when re-encoding. `-t`
    // bounds the window so a long source is never read past the trim-out.
    for (final TimelineClip clip in project.clips) {
      args.addAll(<String>[
        '-ss',
        _seconds(clip.sourceStart),
        '-t',
        _seconds(clip.sourceDuration),
        '-i',
        clip.sourcePath,
      ]);
    }

    final String? lutPath =
        _asset(request.assetPaths, project.manifest.grade.lutPath);
    final String? musicPath = project.musicEnabled
        ? _asset(request.assetPaths, project.manifest.music?.file)
        : null;

    final int musicInput = project.clips.length;
    if (musicPath != null) {
      args.addAll(<String>['-stream_loop', '-1', '-i', musicPath]);
    }
    final int sfxBase = musicInput + (musicPath != null ? 1 : 0);
    for (final SfxTrack cue in request.sfx) {
      args.addAll(<String>['-i', cue.path]);
    }

    // ---- Sticker inputs -----------------------------------------------------
    // Each sticker is one still image, looped for the length of the film so the
    // overlay stream outlives its own window, and bounded by `-t` so an endless
    // loop can never make the muxer wait for the picture to end.
    final int stickerBase = sfxBase + request.sfx.length;
    for (final StickerOverlay sticker in project.stickers) {
      final String path = request.stickerPaths[sticker.id] ?? '';
      if (path.isEmpty) {
        throw ArgumentError(
          'Sticker ${sticker.id} has no local image: ${sticker.asset}',
        );
      }
      args.addAll(<String>[
        '-loop',
        '1',
        '-t',
        _num(project.durationSeconds),
        '-i',
        path,
      ]);
    }

    // ---- User audio layers --------------------------------------------------
    // Added after the picture inputs so every index computed above stays put.
    // A music bed loops for as long as the film needs it; a voiceover or an
    // effect plays once, and the mix trims it to what the film has left.
    final int userAudioBase = stickerBase + project.stickers.length;
    for (final AudioTrack track in project.audioTracks) {
      args.addAll(<String>[
        if (track.kind.loops) ...<String>['-stream_loop', '-1'],
        '-i',
        track.path,
      ]);
    }

    // ---- Picture ------------------------------------------------------------
    final ExportSettings export = project.export;
    final List<String> filters = <String>[];

    for (int i = 0; i < project.clips.length; i++) {
      filters.addAll(_clipFilters(
        inputIndex: i,
        clip: project.clips[i],
        fps: export.fps,
        width: export.width,
        height: export.height,
        lutPath: lutPath,
        grade: project.manifest.grade,
        label: 'v$i',
      ));
    }

    // Chain the transitions, each join with its own type and length. `offset`
    // is the moment on the *combined* output where that join's fade starts:
    // after k joins the output is already (sum - overlaps) long, so the next
    // fade begins its own overlap earlier.
    String videoLabel = 'v0';
    double combined = project.clips.first.seconds;
    for (int i = 1; i < project.clips.length; i++) {
      final double gap = _joinSeconds(project, i - 1);
      final double offset = combined - gap;
      filters.add(
        '[$videoLabel][v$i]xfade=transition='
        '${project.transitionTypeAtJoin(i - 1)}'
        ':duration=${_num(gap)}:offset=${_num(offset)}[x$i]',
      );
      videoLabel = 'x$i';
      combined = offset + project.clips[i].seconds;
    }
    // yuv420p for the encoder: some hardware encoders reject 4:4:4.
    filters.add('[$videoLabel]format=yuv420p[vbase]');
    // The look sits here, on the finished picture: once across a crossfade, and
    // under the text and stickers so captions keep their own colour.
    final String picture = _appendLook(
      filters: filters,
      input: 'vbase',
      project: project,
      assetPaths: request.assetPaths,
    );
    filters.addAll(
      _overlayChain(
        input: picture,
        output: 'vtext',
        overlays: project.visibleOverlays,
        fontPath: request.fontPath,
        textPaths: request.overlayTextPaths,
        frameHeight: export.height,
      ),
    );
    filters.addAll(
      _stickerChain(
        input: 'vtext',
        output: 'vout',
        stickers: project.stickers,
        stickerPaths: request.stickerPaths,
        inputBase: stickerBase,
      ),
    );

    // ---- Sound --------------------------------------------------------------
    // Keep each label next to the clip it came from: a clip with no audio is
    // skipped, and the two audio clips either side of it still have to crossfade
    // by the sum of the gaps in between.
    final List<({String label, int clipIndex})> dialogue =
        <({String label, int clipIndex})>[];
    for (int i = 0; i < project.clips.length; i++) {
      final bool hasAudio =
          i < request.clipHasAudio.length && request.clipHasAudio[i];
      if (!hasAudio) continue;

      final TimelineClip clip = project.clips[i];
      // atempo handles 0.5–2x per instance; atempoFactors() splits anything
      // wider into a chain so 4x becomes atempo=2,atempo=2.
      final String tempo = atempoFactors(clip.speed)
          .map((double f) => ',atempo=${_num(f)}')
          .join();
      filters.add(
        '[$i:a]asetpts=PTS-STARTPTS,atrim=0:${_seconds(clip.sourceDuration)}'
        '$tempo${clip.volume == 1.0 ? '' : ',volume=${_num(clip.volume)}'}'
        '[da$i]',
      );
      dialogue.add((label: 'da$i', clipIndex: i));
    }

    String? dialogueLabel;
    if (dialogue.length == 1) {
      dialogueLabel = dialogue.single.label;
    } else if (dialogue.length > 1) {
      // Crossfade the clips' audio over exactly the picture's overlap for those
      // joins, so dialogue and image stay in sync through every transition.
      String acc = dialogue.first.label;
      for (int i = 1; i < dialogue.length; i++) {
        double overlap = 0;
        for (int j = dialogue[i - 1].clipIndex; j < dialogue[i].clipIndex; j++) {
          overlap += _joinSeconds(project, j);
        }
        // acrossfade rejects d=0; a 10 ms merge is inaudible and keeps a pair of
        // touching audio clips in one chain.
        filters.add(
          '[$acc][${dialogue[i].label}]acrossfade='
          'd=${_num(overlap <= 0 ? 0.01 : overlap)}:c1=tri:c2=tri[ac$i]',
        );
        acc = 'ac$i';
      }
      dialogueLabel = acc;
    }

    String? audioLabel;
    if (musicPath != null) {
      final double gain = project.manifest.music?.gain ?? 0.35;
      filters.add(
        '[$musicInput:a]atrim=0:${_num(project.durationSeconds)},'
        'asetpts=PTS-STARTPTS,volume=${_num(gain)}[music]',
      );
      if (dialogueLabel != null) {
        final bool duck = project.manifest.music?.duckUnderDialogue ?? true;
        if (duck) {
          // Sidechain compression: dialogue pulls the music down automatically,
          // no keyframed volume automation needed.
          filters.add(
            '[music][$dialogueLabel]sidechaincompress=threshold=0.03:ratio=8'
            ':attack=20:release=400[ducked]',
          );
          filters.add(
            '[$dialogueLabel][ducked]amix=inputs=2:duration=first:normalize=0[mix]',
          );
        } else {
          filters.add(
            '[$dialogueLabel][music]amix=inputs=2:duration=first:normalize=0[mix]',
          );
        }
        audioLabel = 'mix';
      } else {
        audioLabel = 'music';
      }
    } else if (dialogueLabel != null) {
      filters.add('[$dialogueLabel]anull[mix]');
      audioLabel = 'mix';
    }

    // SFX go on top of everything. `adelay` takes one value per channel; both
    // mono and stereo sources are covered by passing the value twice.
    if (request.sfx.isNotEmpty) {
      final List<String> sfxLabels = <String>[];
      for (int i = 0; i < request.sfx.length; i++) {
        final SfxTrack cue = request.sfx[i];
        filters.add(
          '[${sfxBase + i}:a]volume=${_num(cue.gain)},'
          'adelay=${cue.atMillis}|${cue.atMillis}[sfx$i]',
        );
        sfxLabels.add('sfx$i');
      }
      final String head =
          audioLabel != null ? '[$audioLabel]' : '[${sfxLabels.first}]';
      final List<String> rest = audioLabel != null
          ? sfxLabels
          : sfxLabels.sublist(1);
      filters.add(
        '$head${rest.map((String l) => '[$l]').join()}'
        'amix=inputs=${rest.length + 1}:duration=first:normalize=0[aout]',
      );
      audioLabel = 'aout';
    }

    // ---- User layers --------------------------------------------------------
    // Everything audible lands in one final amix with the dialogue/SFX chain.
    // A music bed is side-chain compressed against the clips' own sound, so the
    // bed steps back under a line instead of burying it; a voiceover is not
    // ducked, because it is the thing being heard. Muted layers, and layers that
    // start after the last frame, are left out entirely.
    final List<String> layerLabels = <String>[];
    for (int i = 0; i < project.audioTracks.length; i++) {
      final AudioTrack track = project.audioTracks[i];
      if (!track.isAudible || track.start >= project.duration) continue;
      final double startSeconds =
          track.start.inMicroseconds / Duration.microsecondsPerSecond;
      final double remaining =
          (project.durationSeconds - startSeconds).clamp(0.01, double.infinity);
      final String delay = track.startMillis > 0
          ? ',adelay=${track.startMillis}|${track.startMillis}'
          : '';
      final int layer = layerLabels.length;
      filters.add(
        '[${userAudioBase + i}:a]atrim=0:${_num(remaining)},'
        'asetpts=PTS-STARTPTS,volume=${_num(track.gain)}$delay[ut$layer]',
      );
      String label = 'ut$layer';
      if (track.kind == AudioTrackKind.music && dialogueLabel != null) {
        filters.add(
          '[$label][$dialogueLabel]sidechaincompress=threshold=0.03:ratio=8'
          ':attack=20:release=400[utd$layer]',
        );
        label = 'utd$layer';
      }
      layerLabels.add(label);
    }
    if (layerLabels.isNotEmpty) {
      final String head =
          audioLabel != null ? '[$audioLabel]' : '[${layerLabels.first}]';
      final List<String> rest =
          audioLabel != null ? layerLabels : layerLabels.sublist(1);
      final String durationMode = audioLabel != null ? 'first' : 'longest';
      filters.add(
        '$head${rest.map((String l) => '[$l]').join()}'
        'amix=inputs=${rest.length + 1}:duration=$durationMode:normalize=0[aumix]',
      );
      audioLabel = 'aumix';
    }

    args.addAll(<String>['-filter_complex', filters.join(';')]);
    args.addAll(<String>['-map', '[vout]']);
    if (audioLabel != null) {
      args.addAll(<String>['-map', '[$audioLabel]']);
    } else {
      args.add('-an');
    }

    // ---- Encoding -----------------------------------------------------------
    args.addAll(<String>[
      '-c:v',
      request.encoder,
      '-b:v',
      '${export.videoBitrateKbps}k',
      '-r',
      '${export.fps}',
      '-pix_fmt',
      'yuv420p',
      // Faststart moves the moov atom to the front so the file can be previewed
      // before it is fully read.
      '-movflags',
      '+faststart',
    ]);

    if (audioLabel != null) {
      args.addAll(<String>[
        '-c:a',
        'aac',
        '-b:a',
        '${export.audioBitrateKbps}k',
        '-ar',
        '48000',
      ]);
    }

    // Hard cap on length: catches a music loop or an over-long trim rather than
    // producing a film longer than the timeline shows.
    args.addAll(<String>['-t', _num(project.durationSeconds)]);
    args.add(request.outputPath);
    return FfmpegCommand(args);
  }

  // ---------------------------------------------------------------------------
  // 3-second silent preview
  // ---------------------------------------------------------------------------

  /// Same filtergraph as the export — so the preview is truthful about the look
  /// and the transitions — at proxy resolution, without audio, capped at
  /// [PreviewRequest.maxSeconds].
  FfmpegCommand buildPreview(PreviewRequest request) {
    final EditorProject project = request.project;
    if (project.clips.isEmpty) {
      throw ArgumentError('Cannot preview a project with no clips');
    }

    final String? lutPath =
        _asset(request.assetPaths, project.manifest.grade.lutPath);

    final List<String> args = <String>['-hide_banner', '-y'];
    for (final TimelineClip clip in project.clips) {
      args.addAll(<String>[
        '-ss',
        _seconds(clip.sourceStart),
        '-t',
        _seconds(clip.sourceDuration),
        '-i',
        clip.sourcePath,
      ]);
    }

    final int stickerBase = project.clips.length;
    for (final StickerOverlay sticker in project.stickers) {
      final String path = request.stickerPaths[sticker.id] ?? '';
      if (path.isEmpty) {
        throw ArgumentError(
          'Sticker ${sticker.id} has no local image: ${sticker.asset}',
        );
      }
      args.addAll(<String>[
        '-loop',
        '1',
        '-t',
        _num(request.maxSeconds.toDouble()),
        '-i',
        path,
      ]);
    }

    final List<String> filters = <String>[];

    for (int i = 0; i < project.clips.length; i++) {
      filters.addAll(_clipFilters(
        inputIndex: i,
        clip: project.clips[i],
        fps: 30,
        width: null, // proxy: width follows the source aspect ratio
        height: request.height,
        lutPath: lutPath,
        grade: project.manifest.grade,
        label: 'v$i',
      ));
    }

    String videoLabel = 'v0';
    double combined = project.clips.first.seconds;
    for (int i = 1; i < project.clips.length; i++) {
      final double gap = _joinSeconds(project, i - 1);
      final double offset = combined - gap;
      filters.add(
        '[$videoLabel][v$i]xfade=transition='
        '${project.transitionTypeAtJoin(i - 1)}'
        ':duration=${_num(gap)}:offset=${_num(offset)}[x$i]',
      );
      videoLabel = 'x$i';
      combined = offset + project.clips[i].seconds;
    }
    filters.add('[$videoLabel]format=yuv420p[vbase]');
    final String picture = _appendLook(
      filters: filters,
      input: 'vbase',
      project: project,
      assetPaths: request.assetPaths,
    );
    filters.addAll(
      _overlayChain(
        input: picture,
        output: 'vtext',
        overlays: project.visibleOverlays,
        fontPath: request.fontPath,
        textPaths: request.overlayTextPaths,
        frameHeight: request.height,
      ),
    );
    filters.addAll(
      _stickerChain(
        input: 'vtext',
        output: 'vout',
        stickers: project.stickers,
        stickerPaths: request.stickerPaths,
        inputBase: stickerBase,
      ),
    );

    final double limit = project.durationSeconds
        .clamp(0.1, request.maxSeconds.toDouble())
        .toDouble();

    args.addAll(<String>['-filter_complex', filters.join(';')]);
    args.addAll(<String>[
      '-map',
      '[vout]',
      '-an',
      '-c:v',
      VideoEncoders.proxy,
      '-q:v',
      '5',
      '-r',
      '30',
      '-movflags',
      '+faststart',
      '-t',
      _num(limit),
      request.outputPath,
    ]);
    return FfmpegCommand(args);
  }

  // ---------------------------------------------------------------------------
  // Editor proxies and thumbnails
  // ---------------------------------------------------------------------------

  /// 540p editing proxy: the timeline scrubs this file, never the 4K source.
  FfmpegCommand buildProxy({required String input, required String output}) {
    return FfmpegCommand(<String>[
      '-hide_banner',
      '-y',
      '-i',
      input,
      '-vf',
      'scale=-2:540,setsar=1',
      '-c:v',
      VideoEncoders.proxy,
      '-q:v',
      '6',
      '-an',
      '-movflags',
      '+faststart',
      output,
    ]);
  }

  /// Single frame for the filmstrip drawn under each clip.
  FfmpegCommand buildThumbnail({
    required String input,
    required String output,
    Duration at = Duration.zero,
    int height = 180,
  }) {
    return FfmpegCommand(<String>[
      '-hide_banner',
      '-y',
      '-ss',
      _seconds(at),
      '-i',
      input,
      '-frames:v',
      '1',
      '-vf',
      'scale=-2:$height',
      '-q:v',
      '4',
      output,
    ]);
  }

  // ---------------------------------------------------------------------------
  // Building blocks
  // ---------------------------------------------------------------------------

  /// Per-clip video chain, as one or more filter strings ending in [label].
  ///
  /// Order: rotate → fit/crop → fps → grade → speed. Grading after scaling is
  /// resolution-independent and much cheaper on a phone than grading a 4K
  /// source. [width] null means "proxy": keep the source aspect ratio.
  List<String> _clipFilters({
    required int inputIndex,
    required TimelineClip clip,
    required int fps,
    required int? width,
    required int height,
    required String? lutPath,
    required GradeRule grade,
    required String label,
  }) {
    final List<String> chain = <String>[];

    // Rotation must happen before scaling so the target frame is filled.
    switch (clip.rotationQuarterTurns) {
      case 1:
        chain.add('transpose=1');
      case 2:
        chain.add('transpose=2,transpose=2');
      case 3:
        chain.add('transpose=2');
      default:
        break;
    }

    if (width == null) {
      chain.add('scale=-2:$height');
    } else {
      // `increase` + `crop` fills the frame and centre-crops the overflow: a
      // portrait phone clip becomes a full-frame cinematic shot instead of a
      // letterboxed stamp.
      chain.add(
        'scale=$width:$height:force_original_aspect_ratio=increase',
      );
      chain.add('crop=$width:$height');
    }
    chain.add('setsar=1');
    chain.add('fps=$fps');

    if (clip.isRetimed) chain.add('setpts=PTS/${_num(clip.speed)}');

    final List<String> filters = <String>[];

    if (lutPath == null) {
      chain.addAll(_eqFilters(grade));
      filters.add('[$inputIndex:v]${chain.join(',')}[$label]');
      return filters;
    }

    final double mix = grade.lutMix.clamp(0.0, 1.0);
    if (mix >= 0.999) {
      // Full strength: a single linear chain.
      chain.add('lut3d=file=${_escapeFilterPath(lutPath)}:interp=trilinear');
      chain.addAll(_eqFilters(grade));
      filters.add('[$inputIndex:v]${chain.join(',')}[$label]');
      return filters;
    }

    // Partial mix needs two branches, so the chain is split and blended per
    // pixel in yuv444p (no colour precision lost before the blend) and then
    // converted back to yuv420p for the encoder.
    chain.add('format=yuv444p');
    filters.add('[$inputIndex:v]${chain.join(',')}[base$inputIndex]');
    filters.add(
      '[base$inputIndex]split[orig$inputIndex][grade$inputIndex]',
    );
    filters.add(
      '[grade$inputIndex]lut3d=file=${_escapeFilterPath(lutPath)}'
      ':interp=trilinear[graded$inputIndex]',
    );
    filters.add(
      '[orig$inputIndex][graded$inputIndex]blend=all_expr='
      "'A*${_num(mix)}+B*(1-${_num(mix)})'[blend$label]",
    );
    filters.add(
      '[blend$label]${_eqFilters(grade).join(',')},format=yuv420p[$label]',
    );
    return filters;
  }

  List<String> _eqFilters(GradeRule grade) => <String>[
        'eq=contrast=${_num(grade.contrast)}:'
            'saturation=${_num(grade.saturation)}:'
            'brightness=${_num(grade.brightness)}',
        if (grade.vignette) 'vignette=PI/5',
      ];

  String? _asset(Map<String, String> assetPaths, String? relative) {
    if (relative == null || relative.isEmpty) return null;
    final String? local = assetPaths[relative];
    if (local == null || local.isEmpty) return null;
    return local;
  }

  // ---------------------------------------------------------------------------
  // Text overlays
  // ---------------------------------------------------------------------------

  /// Chains one `drawtext` per overlay after the picture is fully assembled.
  ///
  /// Overlays are burned in last, on the finished frame, which is what the
  /// monitor shows: text does not slide with a clip, it sits still on the film.
  /// With no overlays the chain is a single `null` pass, so the command stays
  /// exactly what it was before overlays existed.
  List<String> _overlayChain({
    required String input,
    required String output,
    required List<TextOverlay> overlays,
    required String? fontPath,
    required Map<String, String> textPaths,
    required int frameHeight,
  }) {
    if (overlays.isEmpty) {
      return <String>['[$input]null[$output]'];
    }
    if (fontPath == null || fontPath.isEmpty) {
      throw ArgumentError(
        'Text overlays need a font file; ExportRequest.fontPath was empty',
      );
    }

    final List<String> filters = <String>[];
    String current = input;
    for (int i = 0; i < overlays.length; i++) {
      final TextOverlay overlay = overlays[i];
      final String? textPath = textPaths[overlay.id];
      if (textPath == null || textPath.isEmpty) {
        throw ArgumentError(
          'No text file for overlay ${overlay.id}; every overlay needs an '
          'entry in ExportRequest.overlayTextPaths',
        );
      }
      final String next = i == overlays.length - 1 ? output : 'tx$i';
      filters.add(
        '[$current]${_drawtext(overlay, textPath, fontPath, frameHeight)}'
        '[$next]',
      );
      current = next;
    }
    return filters;
  }

  /// One `drawtext` filter, in the same geometry the monitor draws.
  ///
  /// The x/y expressions are wrapped in `max/min` so a line dragged to the edge
  /// stops at the frame instead of half-leaving it; the commas inside those
  /// expressions are escaped because `,` separates filters in a graph.
  String _drawtext(
    TextOverlay overlay,
    String textPath,
    String fontPath,
    int frameHeight,
  ) {
    final int fontSize =
        (frameHeight * overlay.sizeRatio).round().clamp(8, frameHeight);
    final int border = fontSize ~/ 16 < 2 ? 2 : fontSize ~/ 16;
    final String position =
        'x=max(0\\,min(w-text_w\\,w*${_num(overlay.x)}-text_w/2))'
        ':y=max(0\\,min(h-text_h\\,h*${_num(overlay.y)}-text_h/2))';

    return 'drawtext=fontfile=${_escapeFilterPath(fontPath)}'
        ':textfile=${_escapeFilterPath(textPath)}'
        // Expansion off: a title containing `%{pts}` must render those
        // characters, not evaluate them.
        ':expansion=none'
        ':fontcolor=${overlay.ffmpegColor}'
        ':fontsize=$fontSize'
        ':$position'
        '${overlay.outline ? ':borderw=$border:bordercolor=0x000000' : ''}'
        ":enable='between(t,${_num(overlay.start.inMilliseconds / 1000)}"
        ",${_num(overlay.end.inMilliseconds / 1000)})'";
  }

  /// Sticker layers, drawn above the text in the order the user added them.
  ///
  /// Each sticker is its own image input, so the size has to come from the
  /// frame, not from the file: `scale2ref` scales the sticker against the
  /// picture that carries it, `ref_w` being that picture's width. That keeps one
  /// filtergraph honest for both the 540p preview and a 1080p export, and it is
  /// the same fraction-of-width rule the monitor draws with.
  List<String> _stickerChain({
    required String input,
    required String output,
    required List<StickerOverlay> stickers,
    required Map<String, String> stickerPaths,
    required int inputBase,
  }) {
    if (stickers.isEmpty) {
      return <String>['[$input]null[$output]'];
    }

    final List<String> filters = <String>[];
    String current = input;
    for (int i = 0; i < stickers.length; i++) {
      final StickerOverlay sticker = stickers[i];
      final String path = stickerPaths[sticker.id] ?? '';
      if (path.isEmpty) {
        throw ArgumentError(
          'No image for sticker ${sticker.id}; every sticker needs an entry in '
          'ExportRequest.stickerPaths',
        );
      }
      final String scaled = 'sk$i';
      final String reference = 'skr$i';
      final String next = i == stickers.length - 1 ? output : 'st$i';

      filters.add(
        '[${inputBase + i}:v]format=rgba[raw$i];'
        '[raw$i][$current]scale2ref'
        '=w=ref_w*${_num(sticker.scaleRatio)}:h=ow*ih/iw'
        '[$scaled][$reference]',
      );
      filters.add(
        '[$reference][$scaled]overlay'
        '=x=max(0\\,min(main_w-overlay_w\\,main_w*${_num(sticker.x)}'
        '-overlay_w/2))'
        ':y=max(0\\,min(main_h-overlay_h\\,main_h*${_num(sticker.y)}'
        '-overlay_h/2))'
        ":enable='between(t,${_num(sticker.start.inMilliseconds / 1000)}"
        ",${_num(sticker.end.inMilliseconds / 1000)})'"
        '[$next]',
      );
      current = next;
    }
    return filters;
  }

  /// Appends the whole-film look stage and returns the label the layers above
  /// it should read.
  ///
  /// Returns [input] untouched when no look is on, so a film without one builds
  /// exactly the command it built before this feature existed.
  String _appendLook({
    required List<String> filters,
    required String input,
    required EditorProject project,
    required Map<String, String> assetPaths,
  }) {
    final Look? look = project.look;
    if (look == null || !look.isActive) return input;

    final String lutPath = _asset(assetPaths, look.preset.relativePath) ?? '';
    if (lutPath.isEmpty) {
      throw ArgumentError(
        'The ${look.preset.name} look has no LUT file; '
        'ExportRequest.assetPaths must carry ${look.preset.relativePath}',
      );
    }
    filters.addAll(_lookChain(
      input: input,
      output: 'vlook',
      lutPath: lutPath,
      intensity: look.intensity,
    ));
    return 'vlook';
  }

  /// The `lut3d` stage, plus the mix that turns the intensity slider into a
  /// blend between the ungarded frame and the graded one.
  ///
  /// The blend runs in 4:4:4 because `blend` needs both branches in the same
  /// pixel format and mixing chroma at 4:2:0 smears the edges; the frame goes
  /// back to 4:2:0 for the layers above.
  List<String> _lookChain({
    required String input,
    required String output,
    required String lutPath,
    required double intensity,
  }) {
    final double mix = intensity.clamp(0.0, 1.0).toDouble();
    final String lut = 'lut3d=file=${_escapeFilterPath(lutPath)}:interp=trilinear';

    if (mix >= 0.999) {
      return <String>['[$input]$lut[$output]'];
    }

    final String orig = 'lko';
    final String graded = 'lkg';
    final String mixed = 'lkb';
    return <String>[
      '[$input]format=yuv444p[lk$input]',
      '[lk$input]split[$orig$input][$graded$input]',
      '[$graded$input]$lut[lgr$input]',
      // A* is the untouched branch and B* the graded one, so mix=0.25 lets a
      // quarter of the look through — the number the slider shows.
      '[$orig$input][lgr$input]blend=all_expr='
          "'A*(1-${_num(mix)})+B*${_num(mix)}'[$mixed$input]",
      '[$mixed$input]format=yuv420p[$output]',
    ];
  }

  /// FFmpeg filter option values treat `:` and `\` as syntax, so a path with a
  /// colon (possible in an iOS sandbox path) must be escaped.
  String _escapeFilterPath(String path) =>
      path.replaceAll('\\', '\\\\').replaceAll(':', '\\:');

  /// Trims to at most three decimals and drops trailing zeros, so 0.5 becomes
  /// `0.5` rather than `0.500` — shorter commands, easier-to-read logs.
  static String _num(double value) {
    final String text = value.toStringAsFixed(3);
    if (!text.contains('.')) return text;
    return text
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  static String _seconds(Duration duration) =>
      _num(duration.inMicroseconds / Duration.microsecondsPerSecond);

  /// The overlap at one join, in seconds.
  ///
  /// `xfade` and `acrossfade` reject a zero duration, and a join can only be
  /// clamped to zero when a clip is shorter than 2 ms. Say so plainly instead of
  /// letting FFmpeg fail with an opaque filter error.
  static double _joinSeconds(EditorProject project, int joinIndex) {
    final double seconds = project.transitionAtJoin(joinIndex).inMicroseconds /
        Duration.microsecondsPerSecond;
    if (seconds <= 0) {
      throw ArgumentError(
        'Clip ${joinIndex + 1} is too short to cross-fade into clip '
        '${joinIndex + 2}',
      );
    }
    return seconds;
  }
}
