import 'dart:math' as math;

import 'look.dart';
import 'template.dart';
import 'template_manifest.dart';
import 'sticker_overlay.dart';
import 'text_overlay.dart';
import 'timeline_clip.dart';

/// Export target. Kept separate from [ExportPreset] (which is what the template
/// ships) because the user may override it: the brief promises 1080p and 4K at
/// up to 60 fps, so both live here as presets.
class ExportSettings {
  const ExportSettings({
    required this.width,
    required this.height,
    required this.fps,
    required this.videoBitrateKbps,
    required this.audioBitrateKbps,
  });

  /// The default the brief asks for: 1080p60.
  static const ExportSettings hd1080p60 = ExportSettings(
    width: 1920,
    height: 1080,
    fps: 60,
    videoBitrateKbps: 20000,
    audioBitrateKbps: 192,
  );

  static const ExportSettings hd1080p30 = ExportSettings(
    width: 1920,
    height: 1080,
    fps: 30,
    videoBitrateKbps: 14000,
    audioBitrateKbps: 192,
  );

  static const ExportSettings uhd4k60 = ExportSettings(
    width: 3840,
    height: 2160,
    fps: 60,
    videoBitrateKbps: 65000,
    audioBitrateKbps: 256,
  );

  static const ExportSettings uhd4k30 = ExportSettings(
    width: 3840,
    height: 2160,
    fps: 30,
    videoBitrateKbps: 45000,
    audioBitrateKbps: 256,
  );

  static const List<ExportSettings> presets = <ExportSettings>[
    hd1080p60,
    hd1080p30,
    uhd4k60,
    uhd4k30,
  ];

  final int width;
  final int height;
  final int fps;
  final int videoBitrateKbps;
  final int audioBitrateKbps;

  /// Starts from the template's own preset so a template can ship a look tuned
  /// for a specific frame rate, then the user may switch.
  factory ExportSettings.fromPreset(ExportPreset preset) => ExportSettings(
        width: preset.width,
        height: preset.height,
        fps: preset.fps,
        videoBitrateKbps: preset.bitrateKbps,
        audioBitrateKbps: preset.audioBitrateKbps,
      );

  String get label => '${height}p$fps';

  bool get is4K => height >= 2160;

  @override
  bool operator ==(Object other) =>
      other is ExportSettings &&
      other.width == width &&
      other.height == height &&
      other.fps == fps &&
      other.videoBitrateKbps == videoBitrateKbps;

  @override
  int get hashCode => Object.hash(width, height, fps, videoBitrateKbps);
}

/// The editable document the timeline screen works on.
///
/// It is immutable: every toolbar action returns a new project, so undo can be
/// added later by keeping a stack of these values. Everything that FFmpeg needs
/// (clip windows, speed, rotation, grade, transition, export target) is already
/// resolved here — the command builder does no guesswork.
class EditorProject {
  const EditorProject({
    required this.id,
    required this.template,
    required this.manifest,
    required this.clips,
    this.titleText = '',
    this.musicEnabled = true,
    this.export = ExportSettings.hd1080p60,
    this.overlays = const <TextOverlay>[],
    this.stickers = const <StickerOverlay>[],
    this.look,
  });

  final String id;
  final Template template;
  final TemplateManifest manifest;
  final List<TimelineClip> clips;

  /// Text layers burned over the picture, in draw order (last on top).
  ///
  /// Blank overlays are kept in the document while the sheet is open and
  /// filtered out of both the monitor and the filtergraph, so an overlay being
  /// typed into never flickers into the render.
  final List<TextOverlay> overlays;

  /// Sticker layers burned over the picture, drawn above the text.
  ///
  /// Separate from [overlays] rather than a variant of it: a sticker is an
  /// image input in the filtergraph, text is a `drawtext` option group, and
  /// mixing them in one list would make the builder branch on type for no gain.
  final List<StickerOverlay> stickers;

  /// The cinematic LUT the user picked for the whole film, or null for the
  /// template's own grade only.
  ///
  /// One grade over the finished picture rather than per clip: it keeps the
  /// look identical either side of a crossfade, and a two-clip film does not pay
  /// for the LUT twice.
  final Look? look;

  /// Text burned in by the template's title rule. Empty = no title card.
  final String titleText;

  /// Whether the template's music bed is mixed in. SFX cues always play.
  final bool musicEnabled;

  final ExportSettings export;

  /// Crossfade length actually used between clips.
  ///
  /// The manifest asks for e.g. 0.3 s, but a 0.3 s xfade between 0.2 s clips is
  /// invalid FFmpeg (offset must stay positive). Clamping to half of the
  /// shortest clip keeps every command valid and keeps the editor's total
  /// duration honest.
  Duration get transitionDuration {
    if (clips.length < 2) return Duration.zero;
    final int shortest = clips
        .map((TimelineClip c) => c.duration.inMilliseconds)
        .reduce(math.min);
    final int requested =
        (manifest.transition.duration * 1000).round();
    final int clamped = math.min(requested, shortest ~/ 2);
    return Duration(milliseconds: math.max(0, clamped));
  }

  /// Length of the finished film, with overlapping transitions subtracted.
  Duration get duration =>
      timelineDuration(clips, transition: transitionDuration);

  double get durationSeconds =>
      duration.inMicroseconds / Duration.microsecondsPerSecond;

  bool get hasClips => clips.isNotEmpty;

  bool get isEmpty => clips.isEmpty;

  /// Whether the clip count satisfies the template's documented range. The
  /// editor warns but still lets the user export (a 2-clip teaser is a normal
  /// thing to want); the preview screen enforces the minimum before handing
  /// over.
  bool get isWithinClipRange =>
      clips.length >= manifest.clips.min && clips.length <= manifest.clips.max;

  /// Timeline start of clip [index], transitions included.
  Duration clipStartAt(int index) {
    if (index <= 0) return Duration.zero;
    int micros = 0;
    for (int i = 0; i < index; i++) {
      micros += clips[i].duration.inMicroseconds;
    }
    return Duration(
      microseconds: math.max(
        0,
        micros - index * transitionDuration.inMicroseconds,
      ),
    );
  }

  /// Index of the clip under [position], or -1 when past the end.
  int clipIndexAt(Duration position) {
    for (int i = clips.length - 1; i >= 0; i--) {
      if (position >= clipStartAt(i)) return i;
    }
    return -1;
  }

  /// Which clip is visible under the playhead and where inside it.
  (int index, Duration offset)? locate(Duration position) {
    final int index = clipIndexAt(position);
    if (index < 0) return null;
    return (index, position - clipStartAt(index));
  }

  EditorProject copyWith({
    List<TimelineClip>? clips,
    String? titleText,
    bool? musicEnabled,
    ExportSettings? export,
    List<TextOverlay>? overlays,
    List<StickerOverlay>? stickers,
    Look? look,
    bool clearLook = false,
  }) {
    return EditorProject(
      id: id,
      template: template,
      manifest: manifest,
      clips: clips ?? this.clips,
      titleText: titleText ?? this.titleText,
      musicEnabled: musicEnabled ?? this.musicEnabled,
      export: export ?? this.export,
      overlays: overlays ?? this.overlays,
      stickers: stickers ?? this.stickers,
      look: clearLook ? null : (look ?? this.look),
    );
  }

  /// Picks a look, or drops back to the template grade with null.
  EditorProject withLook(Look? look) =>
      copyWith(look: look, clearLook: look == null);

  /// Only the strength changes; the preset is kept. Returns the same project
  /// when no look is picked, so a stray slider tick cannot invent one.
  EditorProject withLookIntensity(double intensity) {
    final Look? current = look;
    if (current == null) return this;
    return copyWith(look: current.withIntensity(intensity));
  }

  /// Overlays that actually have text, in draw order. This is what the monitor
  /// draws and what the export burns in.
  List<TextOverlay> get visibleOverlays =>
      overlays.where((TextOverlay o) => !o.isBlank).toList();

  /// Overlays on screen at [position], oldest first so the newest sits on top.
  List<TextOverlay> overlaysAt(Duration position) =>
      visibleOverlays.where((TextOverlay o) => o.visibleAt(position)).toList();

  TextOverlay? overlayById(String id) {
    for (final TextOverlay overlay in overlays) {
      if (overlay.id == id) return overlay;
    }
    return null;
  }

  EditorProject addOverlay(TextOverlay overlay) =>
      copyWith(overlays: <TextOverlay>[...overlays, overlay]);

  /// Replaces the overlay with the same id. Returns the same project when the
  /// id is unknown, so callers can detect a no-op by identity.
  EditorProject updateOverlay(TextOverlay overlay) {
    if (overlayById(overlay.id) == null) return this;
    return copyWith(
      overlays: overlays
          .map((TextOverlay item) => item.id == overlay.id ? overlay : item)
          .toList(),
    );
  }

  EditorProject removeOverlay(String overlayId) => copyWith(
        overlays: overlays.where((TextOverlay o) => o.id != overlayId).toList(),
      );

  /// Stickers on screen at [position], oldest first so the newest sits on top.
  List<StickerOverlay> stickersAt(Duration position) => stickers
      .where((StickerOverlay s) => s.visibleAt(position))
      .toList();

  StickerOverlay? stickerById(String id) {
    for (final StickerOverlay sticker in stickers) {
      if (sticker.id == id) return sticker;
    }
    return null;
  }

  EditorProject addSticker(StickerOverlay sticker) =>
      copyWith(stickers: <StickerOverlay>[...stickers, sticker]);

  /// Replaces the sticker with the same id, keeping document identity when the
  /// id is unknown.
  EditorProject updateSticker(StickerOverlay sticker) {
    if (stickerById(sticker.id) == null) return this;
    return copyWith(
      stickers: stickers
          .map((StickerOverlay item) =>
              item.id == sticker.id ? sticker : item)
          .toList(),
    );
  }

  EditorProject removeSticker(String stickerId) => copyWith(
        stickers:
            stickers.where((StickerOverlay s) => s.id != stickerId).toList(),
      );

  /// Splits the clip under the playhead. Returns the same project when the cut
  /// would leave a sliver, so callers can compare identity to detect a no-op.
  EditorProject splitAt(Duration position, {required String newId}) {
    final (int index, Duration offset)? hit = locate(position);
    if (hit == null) return this;

    final (TimelineClip, TimelineClip)? parts =
        clips[hit.$1].splitAt(hit.$2, newId: newId);
    if (parts == null) return this;

    final List<TimelineClip> next = <TimelineClip>[...clips]
      ..removeAt(hit.$1)
      ..insertAll(hit.$1, <TimelineClip>[parts.$1, parts.$2]);
    return copyWith(clips: next);
  }

  EditorProject removeClip(String clipId) => copyWith(
        clips: clips.where((TimelineClip c) => c.id != clipId).toList(),
      );

  EditorProject updateClip(String clipId, TimelineClip Function(TimelineClip) change) =>
      copyWith(
        clips: clips
            .map((TimelineClip c) => c.id == clipId ? change(c) : c)
            .toList(),
      );

  /// Moves a clip one slot left (-1) or right (+1).
  EditorProject moveClip(String clipId, int delta) {
    final int from = clips.indexWhere((TimelineClip c) => c.id == clipId);
    if (from < 0) return this;
    final int to = from + delta;
    if (to < 0 || to >= clips.length) return this;
    final List<TimelineClip> next = <TimelineClip>[...clips];
    final TimelineClip moved = next.removeAt(from);
    next.insert(to, moved);
    return copyWith(clips: next);
  }
}
