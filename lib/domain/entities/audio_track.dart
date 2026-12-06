import 'dart:math' as math;

/// What a user-added sound layer is for.
///
/// The kind decides three things and nothing else: whether the source loops to
/// fill the film ([music]), where the layer starts when it is added (music at
/// the top, the other two under the playhead), and the label the sheet shows.
enum AudioTrackKind { music, voiceover, sfx }

extension AudioTrackKindInfo on AudioTrackKind {
  /// Printable name used in the sheet, the toast and the timeline summary.
  String get label => switch (this) {
        AudioTrackKind.music => 'Music',
        AudioTrackKind.voiceover => 'Voiceover',
        AudioTrackKind.sfx => 'Sound effect',
      };

  /// Music is the only layer that repeats: a 30-second film with a 2-minute
  /// track should not go silent after two minutes.
  bool get loops => this == AudioTrackKind.music;

  /// Level a fresh layer starts at. Music sits under speech at half scale;
  /// a voiceover is the point of the recording, so it starts at full level.
  double get defaultGain => switch (this) {
        AudioTrackKind.music => 0.5,
        AudioTrackKind.voiceover => 1.0,
        AudioTrackKind.sfx => 0.9,
      };
}

/// One sound layer added on top of the clips' own audio.
///
/// Immutable and pure Dart like the rest of the domain, so the mix maths and
/// the clamping are unit-testable without a device. [path] is always a local
/// file the picker handed back; nothing here touches Firestore or Storage.
class AudioTrack {
  const AudioTrack({
    required this.id,
    required this.path,
    required this.kind,
    this.start = Duration.zero,
    this.gain = 1.0,
    this.length = Duration.zero,
    this.label = '',
  })  : assert(gain >= minGain && gain <= maxGain, 'gain is 0..1');

  /// Ceiling on a layer's level. 1.0 is the file as recorded: mixing above it
  /// clips the AAC encoder rather than making anything louder.
  static const double minGain = 0.0;
  static const double maxGain = 1.0;

  final String id;

  /// Absolute path of the audio file on this device.
  final String path;

  final AudioTrackKind kind;

  /// Where the layer starts on the timeline.
  final Duration start;

  /// Level, 0 = silent, 1 = untouched.
  final double gain;

  /// Length of the source file; [Duration.zero] when the probe failed. Only
  /// drives the timeline bar — FFmpeg trims to the film regardless.
  final Duration length;

  /// File name shown in the sheet.
  final String label;

  double get seconds => length.inMicroseconds / Duration.microsecondsPerSecond;

  bool get isAudible => gain > 0.001;

  /// Whether this layer is still worth sending to FFmpeg.
  bool get isMuted => !isAudible;

  /// End of the layer inside a film of [film]: a looping bed runs to the end, a
  /// one-shot stops at its own length, and nothing runs past the film.
  Duration endWithin(Duration film) {
    if (start >= film) return start;
    final Duration remaining = film - start;
    if (kind.loops || length <= Duration.zero) return film;
    return start + (length < remaining ? length : remaining);
  }

  /// Length of the bar to draw inside a film of [film].
  Duration lengthWithin(Duration film) {
    final Duration end = endWithin(film);
    final Duration from = start < film ? start : film;
    return end > from ? end - from : Duration.zero;
  }

  AudioTrack withGain(double value) => AudioTrack(
        id: id,
        path: path,
        kind: kind,
        start: start,
        gain: value.isNaN ? gain : value.clamp(minGain, maxGain).toDouble(),
        length: length,
        label: label,
      );

  /// Moves the layer, never before the first frame.
  AudioTrack startingAt(Duration position) => AudioTrack(
        id: id,
        path: path,
        kind: kind,
        start: position.isNegative ? Duration.zero : position,
        gain: gain,
        length: length,
        label: label,
      );

  AudioTrack copyWith({
    String? label,
    Duration? length,
  }) =>
      AudioTrack(
        id: id,
        path: path,
        kind: kind,
        start: start,
        gain: gain,
        length: length ?? this.length,
        label: label ?? this.label,
      );

  /// Start in milliseconds, the unit `adelay` takes.
  int get startMillis => math.max(0, start.inMilliseconds);

  @override
  bool operator ==(Object other) => other is AudioTrack && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'AudioTrack($id, ${kind.name}, '
      '${start.inMilliseconds}ms @${gain.toStringAsFixed(2)})';
}
