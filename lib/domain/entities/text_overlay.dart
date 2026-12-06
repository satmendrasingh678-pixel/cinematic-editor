/// One piece of text burned over the finished film.
///
/// Geometry is stored against the *frame*, never against the screen: [x] and
/// [y] are fractions of frame width and height, and [sizeRatio] is a fraction
/// of frame height. The same overlay therefore lands in the same place at 540p
/// on the monitor and at 1080p in the export, on any phone.
class TextOverlay {
  const TextOverlay({
    required this.id,
    required this.text,
    required this.start,
    required this.end,
    this.x = 0.5,
    this.y = 0.82,
    this.color = 0xFFFFFFFF,
    this.sizeRatio = 0.085,
    this.outline = true,
  });

  /// Below this the glyphs stop being legible over moving footage.
  static const double minSizeRatio = 0.045;

  /// Above this a short word spans the whole frame and looks like a mistake.
  static const double maxSizeRatio = 0.2;

  /// The shortest overlay the sheet will create, so a stray tap cannot write
  /// text that is never on screen for a frame.
  static const Duration minDuration = Duration(milliseconds: 500);

  final String id;
  final String text;

  /// First frame the text is on screen. Inclusive.
  final Duration start;

  /// First frame the text is gone again. Exclusive.
  final Duration end;

  /// Centre of the text box: 0 = left edge, 1 = right edge.
  final double x;

  /// Centre of the text box: 0 = top edge, 1 = bottom edge.
  final double y;

  /// 0xAARRGGBB, the same packing as `Color.value`.
  final int color;

  /// Glyph height as a fraction of frame height.
  final double sizeRatio;

  /// Black stroke behind the glyphs. On by default: white text over a bright
  /// sky is unreadable without one.
  final bool outline;

  Duration get duration => end - start;

  bool get isBlank => text.trim().isEmpty;

  bool visibleAt(Duration position) => position >= start && position < end;

  /// `#RRGGBB` for swatches and labels. Alpha is dropped: an overlay is never
  /// faded, so the colour the user picks is the colour that renders.
  String get hexColor =>
      '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// `0xRRGGBB`, the form `drawtext`'s `fontcolor` option accepts.
  String get ffmpegColor =>
      '0x${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  TextOverlay copyWith({
    String? id,
    String? text,
    Duration? start,
    Duration? end,
    double? x,
    double? y,
    int? color,
    double? sizeRatio,
    bool? outline,
  }) {
    return TextOverlay(
      id: id ?? this.id,
      text: text ?? this.text,
      start: start ?? this.start,
      end: end ?? this.end,
      x: x ?? this.x,
      y: y ?? this.y,
      color: color ?? this.color,
      sizeRatio: sizeRatio ?? this.sizeRatio,
      outline: outline ?? this.outline,
    );
  }

  /// Drag from the monitor. Clamped to the frame: text dragged past the edge
  /// would be impossible to grab again on a small screen.
  TextOverlay movedTo(double nextX, double nextY) => copyWith(
        x: nextX.clamp(0.0, 1.0).toDouble(),
        y: nextY.clamp(0.0, 1.0).toDouble(),
      );

  /// Move the overlay in time, keeping its length. [limit] is the project
  /// duration: the window never runs past the last frame.
  TextOverlay retimed(Duration nextStart, Duration limit) {
    final Duration length = duration < minDuration ? minDuration : duration;
    final Duration clampedStart = nextStart < Duration.zero
        ? Duration.zero
        : (nextStart > limit ? limit : nextStart);
    Duration nextEnd = clampedStart + length;
    if (nextEnd > limit) nextEnd = limit;
    if (nextEnd - clampedStart < minDuration) {
      nextEnd = clampedStart + minDuration;
    }
    return copyWith(start: clampedStart, end: nextEnd);
  }

  @override
  bool operator ==(Object other) {
    return other is TextOverlay &&
        other.id == id &&
        other.text == text &&
        other.start == start &&
        other.end == end &&
        other.x == x &&
        other.y == y &&
        other.color == color &&
        other.sizeRatio == sizeRatio &&
        other.outline == outline;
  }

  @override
  int get hashCode => Object.hash(
        id,
        text,
        start,
        end,
        x,
        y,
        color,
        sizeRatio,
        outline,
      );

  @override
  String toString() =>
      'TextOverlay($id, "$text", $start→$end, $hexColor at ${x.toStringAsFixed(2)},${y.toStringAsFixed(2)})';
}
