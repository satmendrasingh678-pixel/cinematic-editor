/// One bundled sticker burned over the finished film.
///
/// The geometry rule is the same as [TextOverlay]'s, for the same reason: [x]
/// and [y] are fractions of the frame, and [scaleRatio] is the sticker's width
/// as a fraction of frame *width*. A sticker therefore sits in the same place
/// and at the same size on the 540p monitor and in the 1080p export.
class StickerOverlay {
  const StickerOverlay({
    required this.id,
    required this.asset,
    required this.start,
    required this.end,
    this.x = 0.5,
    this.y = 0.5,
    this.scaleRatio = 0.3,
  });

  /// Below this the sticker reads as a smudge on a phone screen.
  static const double minScaleRatio = 0.08;

  /// Above this it covers most of the frame and looks like a mistake.
  static const double maxScaleRatio = 1.0;

  /// The three sizes the sheet offers, as fractions of frame width.
  static const List<double> presetScales = <double>[0.18, 0.3, 0.5];

  /// The shortest window the sheet will create, so a stray tap cannot write a
  /// sticker that is never on screen for a frame.
  static const Duration minDuration = Duration(milliseconds: 500);

  final String id;

  /// Bundled asset path, e.g. `assets/stickers/star.png`.
  final String asset;

  /// First frame the sticker is on screen. Inclusive.
  final Duration start;

  /// First frame the sticker is gone again. Exclusive.
  final Duration end;

  /// Centre of the sticker: 0 = left edge, 1 = right edge.
  final double x;

  /// Centre of the sticker: 0 = top edge, 1 = bottom edge.
  final double y;

  /// Sticker width as a fraction of frame width.
  final double scaleRatio;

  Duration get duration => end - start;

  bool visibleAt(Duration position) => position >= start && position < end;

  StickerOverlay copyWith({
    String? id,
    String? asset,
    Duration? start,
    Duration? end,
    double? x,
    double? y,
    double? scaleRatio,
  }) {
    return StickerOverlay(
      id: id ?? this.id,
      asset: asset ?? this.asset,
      start: start ?? this.start,
      end: end ?? this.end,
      x: x ?? this.x,
      y: y ?? this.y,
      scaleRatio: scaleRatio ?? this.scaleRatio,
    );
  }

  /// Drag from the monitor. Clamped to the frame so a sticker can always be
  /// grabbed again on a small screen.
  StickerOverlay movedTo(double nextX, double nextY) => copyWith(
        x: nextX.clamp(0.0, 1.0).toDouble(),
        y: nextY.clamp(0.0, 1.0).toDouble(),
      );

  /// Pinch from the monitor or a preset button. Clamped to a size that still
  /// reads as a sticker.
  StickerOverlay scaledTo(double nextScale) => copyWith(
        scaleRatio:
            nextScale.clamp(minScaleRatio, maxScaleRatio).toDouble(),
      );

  /// Move the sticker in time, keeping its length. [limit] is the project
  /// duration: the window never runs past the last frame.
  StickerOverlay retimed(Duration nextStart, Duration limit) {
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
    return other is StickerOverlay &&
        other.id == id &&
        other.asset == asset &&
        other.start == start &&
        other.end == end &&
        other.x == x &&
        other.y == y &&
        other.scaleRatio == scaleRatio;
  }

  @override
  int get hashCode =>
      Object.hash(id, asset, start, end, x, y, scaleRatio);
}

/// One entry in the sticker picker.
class StickerAsset {
  const StickerAsset({required this.asset, required this.label});

  final String asset;
  final String label;
}

/// The stickers shipped in the APK. Order here is the order of the picker.
const List<StickerAsset> bundledStickers = <StickerAsset>[
  StickerAsset(asset: 'assets/stickers/star.png', label: 'Star'),
  StickerAsset(asset: 'assets/stickers/heart.png', label: 'Heart'),
  StickerAsset(asset: 'assets/stickers/sparkle.png', label: 'Sparkle'),
  StickerAsset(asset: 'assets/stickers/fire.png', label: 'Fire'),
  StickerAsset(asset: 'assets/stickers/arrow.png', label: 'Arrow'),
  StickerAsset(asset: 'assets/stickers/smiley.png', label: 'Smiley'),
  StickerAsset(asset: 'assets/stickers/bolt.png', label: 'Bolt'),
  StickerAsset(asset: 'assets/stickers/badge.png', label: 'Burst'),
];
