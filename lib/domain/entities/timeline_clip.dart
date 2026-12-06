import 'dart:math' as math;

/// One block on the editor timeline.
///
/// A clip always points at a *local* file (a gallery import or a proxy); the
/// timeline never talks to Firestore or Storage directly. All trimming is
/// expressed in source time, so changing [speed] never loses frames: the
/// original window [sourceStart]..[sourceEnd] is the single source of truth.
///
/// The class is immutable and pure Dart, which is what makes the split/trim
/// maths unit-testable without a device.
class TimelineClip {
  const TimelineClip({
    required this.id,
    required this.sourcePath,
    required this.sourceStart,
    required this.sourceEnd,
    this.speed = 1.0,
    this.rotationQuarterTurns = 0,
    this.label = '',
    this.volume = 1.0,
  })  : assert(speed > 0, 'speed must be positive'),
        assert(rotationQuarterTurns >= 0 && rotationQuarterTurns < 4),
        assert(volume >= minVolume && volume <= maxVolume, 'volume is 0..2');

  /// Smallest window the UI allows. Below this a split produces a block the
  /// user cannot grab, and FFmpeg refuses zero-length input.
  static const Duration minDuration = Duration(milliseconds: 300);

  /// Speed is clamped to this range: [atempo] handles 0.5–2.0 natively and the
  /// chain below supports the rest, but anything beyond 0.25–4.0 is unusable.
  static const double minSpeed = 0.25;
  static const double maxSpeed = 4.0;

  /// Level of the clip's own sound. 1.0 is the file as recorded; below it the
  /// clip steps back under music, above it a quiet take is brought up.
  static const double minVolume = 0.0;
  static const double maxVolume = 2.0;

  final String id;

  /// Absolute path of the imported file on this device.
  final String sourcePath;

  /// Trim-in point inside the source file.
  final Duration sourceStart;

  /// Trim-out point inside the source file (exclusive).
  final Duration sourceEnd;

  /// Playback rate applied on top of the trimmed window.
  final double speed;

  /// 0 = upright, 1 = 90° clockwise, 2 = 180°, 3 = 270°.
  final int rotationQuarterTurns;

  /// Optional per-clip caption burned by the render engine.
  final String label;

  /// Level of the clip's own sound, 0 (silent) to 2 (100% louder).
  final double volume;

  /// Length of the source window, before [speed] is applied.
  Duration get sourceDuration => sourceEnd - sourceStart;

  /// Length this clip occupies on the timeline (source window ÷ speed).
  Duration get duration => Duration(
        microseconds: (sourceDuration.inMicroseconds / speed).round(),
      );

  double get seconds => duration.inMicroseconds / Duration.microsecondsPerSecond;

  /// Maps a timeline offset inside this clip back to a source timestamp — the
  /// editor monitor needs this to seek while the user scrubs.
  Duration sourceTimeFor(Duration offset) {
    final int clamped =
        offset.inMicroseconds.clamp(0, duration.inMicroseconds);
    return sourceStart +
        Duration(
          microseconds: (clamped * speed).round(),
        );
  }

  TimelineClip copyWith({
    String? id,
    String? sourcePath,
    Duration? sourceStart,
    Duration? sourceEnd,
    double? speed,
    int? rotationQuarterTurns,
    String? label,
    double? volume,
  }) {
    return TimelineClip(
      id: id ?? this.id,
      sourcePath: sourcePath ?? this.sourcePath,
      sourceStart: sourceStart ?? this.sourceStart,
      sourceEnd: sourceEnd ?? this.sourceEnd,
      speed: speed ?? this.speed,
      rotationQuarterTurns: rotationQuarterTurns ?? this.rotationQuarterTurns,
      label: label ?? this.label,
      volume: volume ?? this.volume,
    );
  }

  /// Splits this clip at [offset] (measured on the timeline) into two clips.
  ///
  /// Returns `null` when either side would be shorter than [minDuration] —
  /// the caller shows "too short to split" instead of creating an unusable
  /// sliver. The right half gets a fresh id supplied by [newId].
  (TimelineClip, TimelineClip)? splitAt(Duration offset, {required String newId}) {
    // Convert timeline time to source time, then keep the cut on a frame-safe
    // boundary: the source window is what FFmpeg trims, so cutting here is
    // exact regardless of speed.
    final Duration cut = sourceTimeFor(offset);
    final Duration leftWindow = cut - sourceStart;
    final Duration rightWindow = sourceEnd - cut;

    if (leftWindow < minDuration || rightWindow < minDuration) return null;

    return (
      copyWith(sourceEnd: cut),
      copyWith(id: newId, sourceStart: cut),
    );
  }

  /// Sets the trim window, clamped to the source file and to [minDuration].
  /// Pass [sourceEnd] to trim the tail, [sourceStart] to trim the head.
  TimelineClip trimmed({Duration? sourceStart, Duration? sourceEnd}) {
    Duration start = sourceStart ?? this.sourceStart;
    Duration end = sourceEnd ?? this.sourceEnd;

    if (start < Duration.zero) start = Duration.zero;
    if (end <= start + minDuration) end = start + minDuration;

    return copyWith(sourceStart: start, sourceEnd: end);
  }

  /// Sets the playback rate, clamped to [minSpeed]..[maxSpeed].
  TimelineClip withSpeed(double value) =>
      copyWith(speed: value.clamp(minSpeed, maxSpeed).toDouble());

  /// Sets this clip's own level, clamped to [minVolume]..[maxVolume].
  TimelineClip withVolume(double value) => copyWith(
        volume: value.isNaN
            ? volume
            : value.clamp(minVolume, maxVolume).toDouble(),
      );

  /// True when the user pulled this clip's sound to zero.
  bool get isMuted => volume <= 0.001;

  TimelineClip rotateClockwise() =>
      copyWith(rotationQuarterTurns: (rotationQuarterTurns + 1) % 4);

  /// Whether this clip needs a `transpose` filter at all.
  bool get isRotated => rotationQuarterTurns != 0;

  /// True when the clip is not in its natural 1x forward state — the export
  /// sheet shows a "modified" marker from this.
  bool get isRetimed => (speed - 1.0).abs() > 0.001;

  @override
  bool operator ==(Object other) => other is TimelineClip && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'TimelineClip($id, ${sourceStart.inMilliseconds}–${sourceEnd.inMilliseconds}ms @${speed}x)';
}

/// Builds the `atempo` chain needed for an arbitrary [speed].
///
/// FFmpeg's `atempo` accepts 0.5–2.0 per instance, so 4x becomes
/// `atempo=2.0,atempo=2.0` and 0.25x becomes `atempo=0.5,atempo=0.5`.
/// The export builder and the tests share this function so the maths lives in
/// exactly one place.
List<double> atempoFactors(double speed) {
  final double target = speed.clamp(TimelineClip.minSpeed, TimelineClip.maxSpeed);
  final List<double> factors = <double>[];

  if ((target - 1.0).abs() < 0.001) return factors;

  double remaining = target;
  while (remaining > 2.0) {
    factors.add(2.0);
    remaining /= 2.0;
  }
  while (remaining < 0.5) {
    factors.add(0.5);
    remaining /= 0.5;
  }
  if ((remaining - 1.0).abs() > 0.001) factors.add(remaining);
  // Guard against floating-point drift such as 1.0000001.
  return factors.map((double f) => double.parse(f.toStringAsFixed(4))).toList();
}

/// Frame-accurate duration rounding used by the renderer: a clip of 2.5 s at
/// 30 fps must be described as 75 frames, not 74.99.
Duration roundToFrames(Duration duration, int fps) {
  if (fps <= 0) return duration;
  final int frames = (duration.inMicroseconds / Duration.microsecondsPerSecond * fps)
      .round()
      .clamp(1, 1 << 31);
  return Duration(microseconds: frames * Duration.microsecondsPerSecond ~/ fps);
}

/// Convenience for tests and the painter: total length of a clip list with
/// crossfade overlaps removed.
Duration timelineDuration(
  List<TimelineClip> clips, {
  required Duration transition,
}) {
  if (clips.isEmpty) return Duration.zero;
  final int sum = clips.fold<int>(0, (int a, TimelineClip c) => a + c.duration.inMicroseconds);
  final int overlap = math.max(0, clips.length - 1) * transition.inMicroseconds;
  return Duration(microseconds: math.max(0, sum - overlap));
}
