/// The render recipe behind a template — the file that makes a template
/// "data, not code".
///
/// Stored as JSON on Cloud Storage at `Template.manifestPath`. The render
/// engine (Part 4) turns this into an FFmpeg filtergraph; the editor UI reads
/// the same fields to pre-fill clip length, title text and music.
class TemplateManifest {
  const TemplateManifest({
    required this.version,
    required this.clips,
    required this.grade,
    required this.transition,
    required this.timing,
    required this.sfx,
    required this.title,
    required this.export,
    this.music,
  });

  final int version;
  final ClipRule clips;
  final GradeRule grade;
  final TransitionRule transition;
  final TimingRule timing;
  final List<SfxCue> sfx;
  final TitleRule title;
  final MusicRule? music;
  final ExportPreset export;

  factory TemplateManifest.fromJson(Map<String, dynamic> json) {
    return TemplateManifest(
      version: _int(json['version'], 1),
      clips: ClipRule.fromJson(_map(json['clips'])),
      grade: GradeRule.fromJson(_map(json['grade'])),
      transition: TransitionRule.fromJson(_map(json['transition'])),
      timing: TimingRule.fromJson(_map(json['timing'])),
      sfx: _list(json['sfx']).map((dynamic e) => SfxCue.fromJson(_map(e))).toList(),
      title: TitleRule.fromJson(_map(json['title'])),
      music: json['music'] == null ? null : MusicRule.fromJson(_map(json['music'])),
      export: ExportPreset.fromJson(_map(json['export'])),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        'clips': clips.toJson(),
        'grade': grade.toJson(),
        'transition': transition.toJson(),
        'timing': timing.toJson(),
        'sfx': sfx.map((SfxCue e) => e.toJson()).toList(),
        'title': title.toJson(),
        if (music != null) 'music': music!.toJson(),
        'export': export.toJson(),
      };
}

/// How many clips the template accepts and the hard cap per clip.
class ClipRule {
  const ClipRule({
    required this.min,
    required this.max,
    this.maxSecondsPerClip = 3.0,
  });

  final int min;
  final int max;
  final double maxSecondsPerClip;

  factory ClipRule.fromJson(Map<String, dynamic> json) => ClipRule(
        min: _int(json['min'], 3),
        max: _int(json['max'], 5),
        maxSecondsPerClip: _double(json['maxSecondsPerClip'], 3.0),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'min': min,
        'max': max,
        'maxSecondsPerClip': maxSecondsPerClip,
      };
}

/// Color grading: a 3D LUT plus the small CDL-style trims FFmpeg's `eq` filter
/// applies. [lutPath] is relative to the template asset folder, e.g.
/// `luts/kgf_action.cube`.
class GradeRule {
  const GradeRule({
    required this.contrast,
    required this.saturation,
    required this.brightness,
    required this.vignette,
    this.lutPath,
    this.lutMix = 1.0,
  });

  final String? lutPath;
  final double lutMix;
  final double contrast;
  final double saturation;
  final double brightness;
  final bool vignette;

  factory GradeRule.fromJson(Map<String, dynamic> json) => GradeRule(
        lutPath: json['lutPath'] as String?,
        lutMix: _double(json['lutMix'], 1.0),
        contrast: _double(json['contrast'], 1.0),
        saturation: _double(json['saturation'], 1.0),
        brightness: _double(json['brightness'], 0.0),
        vignette: json['vignette'] == true,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (lutPath != null) 'lutPath': lutPath,
        'lutMix': lutMix,
        'contrast': contrast,
        'saturation': saturation,
        'brightness': brightness,
        'vignette': vignette,
      };
}

/// Transition applied between every pair of clips.
class TransitionRule {
  const TransitionRule({required this.type, required this.duration});

  /// FFmpeg xfade transition name: fade, flash, wipeleft, circleopen, ...
  final String type;
  final double duration;

  factory TransitionRule.fromJson(Map<String, dynamic> json) => TransitionRule(
        type: (json['type'] as String?) ?? 'fade',
        duration: _double(json['duration'], 0.3),
      );

  Map<String, dynamic> toJson() =>
      <String, dynamic>{'type': type, 'duration': duration};
}

/// Pacing rules the editor applies when the template is first selected.
class TimingRule {
  const TimingRule({required this.speed, required this.beatPerClip});

  /// 1.0 = real time. 0.9 = slightly slow-motion, a common "cinematic" feel.
  final double speed;

  /// Clip length in seconds the auto-arranger tries to fit (music-beat aligned).
  final double beatPerClip;

  factory TimingRule.fromJson(Map<String, dynamic> json) => TimingRule(
        speed: _double(json['speed'], 1.0),
        beatPerClip: _double(json['beatPerClip'], 2.4),
      );

  Map<String, dynamic> toJson() =>
      <String, dynamic>{'speed': speed, 'beatPerClip': beatPerClip};
}

/// A sound effect fired at a clip boundary.
class SfxCue {
  const SfxCue({
    required this.file,
    required this.atClip,
    required this.gain,
    this.offsetSeconds = 0.0,
  });

  /// Path relative to the template asset folder, e.g. `sfx/whoosh_01.m4a`.
  final String file;

  /// 1-based clip index after which the cue fires.
  final int atClip;

  /// Linear gain, 0..1. Above 0.5 usually buries the dialogue.
  final double gain;

  final double offsetSeconds;

  factory SfxCue.fromJson(Map<String, dynamic> json) => SfxCue(
        file: (json['file'] as String?) ?? '',
        atClip: _int(json['atClip'], 1),
        gain: _double(json['gain'], 0.35),
        offsetSeconds: _double(json['offsetSeconds'], 0.0),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'file': file,
        'atClip': atClip,
        'gain': gain,
        'offsetSeconds': offsetSeconds,
      };
}

/// Title card / lower third style.
class TitleRule {
  const TitleRule({
    required this.styleId,
    required this.defaultText,
    this.fontSizeRatio = 0.075,
    this.position = TitlePosition.lowerThird,
  });

  /// Key into the app's title style table (fonts/sizes/animation per id).
  final String styleId;
  final String defaultText;

  /// Font size as a fraction of video height (0.075 ≈ 81px on 1080p).
  final double fontSizeRatio;

  final TitlePosition position;

  factory TitleRule.fromJson(Map<String, dynamic> json) => TitleRule(
        styleId: (json['styleId'] as String?) ?? 'bold_condensed',
        defaultText: (json['defaultText'] as String?) ?? '',
        fontSizeRatio: _double(json['fontSizeRatio'], 0.075),
        position: TitlePosition.parse(json['position'] as String?),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'styleId': styleId,
        'defaultText': defaultText,
        'fontSizeRatio': fontSizeRatio,
        'position': position.name,
      };
}

enum TitlePosition {
  top,
  center,
  lowerThird;

  static TitlePosition parse(String? raw) {
    for (final TitlePosition p in values) {
      if (p.name == raw) return p;
    }
    return lowerThird;
  }
}

/// Background music bed.
class MusicRule {
  const MusicRule({
    required this.file,
    required this.gain,
    this.duckUnderDialogue = true,
  });

  final String file;
  final double gain;
  final bool duckUnderDialogue;

  factory MusicRule.fromJson(Map<String, dynamic> json) => MusicRule(
        file: (json['file'] as String?) ?? '',
        gain: _double(json['gain'], 0.5),
        duckUnderDialogue: json['duckUnderDialogue'] != false,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'file': file,
        'gain': gain,
        'duckUnderDialogue': duckUnderDialogue,
      };
}

/// Export target. `bitrateKbps` is used because hardware encoders on Android
/// (MediaCodec) and iOS (VideoToolbox) are rate-controlled, not CRF-based.
class ExportPreset {
  const ExportPreset({
    required this.width,
    required this.height,
    required this.fps,
    required this.bitrateKbps,
    required this.audioBitrateKbps,
  });

  final int width;
  final int height;
  final int fps;
  final int bitrateKbps;
  final int audioBitrateKbps;

  factory ExportPreset.fromJson(Map<String, dynamic> json) => ExportPreset(
        width: _int(json['width'], 1920),
        height: _int(json['height'], 1080),
        fps: _int(json['fps'], 30),
        bitrateKbps: _int(json['bitrateKbps'], 12000),
        audioBitrateKbps: _int(json['audioBitrateKbps'], 192),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'width': width,
        'height': height,
        'fps': fps,
        'bitrateKbps': bitrateKbps,
        'audioBitrateKbps': audioBitrateKbps,
      };
}

// ---------------------------------------------------------------------------
// Lenient JSON helpers: a manifest edited by a human in the CMS should degrade
// instead of throwing when a field is missing or written as a string.
// ---------------------------------------------------------------------------

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<dynamic> _list(dynamic value) => value is List ? value : <dynamic>[];

int _int(dynamic value, int fallback) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? fallback;
}

double _double(dynamic value, double fallback) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}') ?? fallback;
}
