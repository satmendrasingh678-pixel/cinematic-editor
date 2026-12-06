import 'dart:math' as math;

import 'clip_transition.dart';
import 'look.dart';
import 'template.dart';
import 'template_manifest.dart';
import 'sticker_overlay.dart';
import 'text_overlay.dart';
import 'audio_track.dart';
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
    this.transitions = const <ClipTransition>[],
    this.audioTracks = const <AudioTrack>[],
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

  /// Per-gap transition overrides, keyed by the clip on the left of the join.
  ///
  /// Empty means every join uses the template's transition; a gap the user has
  /// touched appears here and wins for that join only.
  final List<ClipTransition> transitions;

  /// Sound layers the user added over the clips: a music bed, voiceovers and
  /// one-shot effects, each with its own start and level.
  ///
  /// Kept in one list rather than three fields because the mix is one chain:
  /// the builder walks this list in order and the sheet groups it by kind.
  final List<AudioTrack> audioTracks;

  /// Text burned in by the template's title rule. Empty = no title card.
  final String titleText;

  /// Whether the template's music bed is mixed in. SFX cues always play.
  final bool musicEnabled;

  final ExportSettings export;

  /// The template's own transition length, clamped so a short clip pair cannot
  /// ask for an invalid `xfade`.
  ///
  /// Kept for the manifest's default: every join resolves through
  /// [transitionAtJoin], which prefers the gap's override and applies the same
  /// clamp against that pair of clips.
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

  /// Number of joins — the gaps a transition can live in.
  int get joinCount => math.max(0, clips.length - 1);

  /// The user's override for the join after clip [index], if any.
  ClipTransition? transitionOverrideAt(int index) {
    if (index < 0 || index >= joinCount) return null;
    final String left = clips[index].id;
    for (final ClipTransition transition in transitions) {
      if (transition.leftClipId == left) return transition;
    }
    return null;
  }

  /// The `xfade` type for the join after clip [index]: the gap's own choice, or
  /// the template's, folded onto a filter this app can render.
  String transitionTypeAtJoin(int index) {
    if (index < 0 || index >= joinCount) return 'fade';
    return canonicalTransitionType(
      transitionOverrideAt(index)?.type ?? manifest.transition.type,
    );
  }

  /// Overlap used at the join after clip [index], clamped to half of the shorter
  /// neighbour so FFmpeg's `offset` stays positive.
  Duration transitionAtJoin(int index) {
    if (index < 0 || index >= joinCount) return Duration.zero;
    final int shortest = math.min(
      clips[index].duration.inMilliseconds,
      clips[index + 1].duration.inMilliseconds,
    );
    final double requested = transitionOverrideAt(index)?.seconds ??
        manifest.transition.duration;
    final int millis = (requested * 1000).round();
    return Duration(milliseconds: math.max(0, math.min(millis, shortest ~/ 2)));
  }

  /// Length of the finished film, with each join's own overlap subtracted.
  Duration get duration {
    if (clips.isEmpty) return Duration.zero;
    int micros = clips.fold<int>(
      0,
      (int total, TimelineClip clip) => total + clip.duration.inMicroseconds,
    );
    for (int i = 0; i < joinCount; i++) {
      micros -= transitionAtJoin(i).inMicroseconds;
    }
    return Duration(microseconds: math.max(0, micros));
  }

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

  /// Timeline start of clip [index], each earlier join's overlap removed.
  Duration clipStartAt(int index) {
    if (index <= 0) return Duration.zero;
    int micros = 0;
    for (int i = 0; i < index; i++) {
      micros += clips[i].duration.inMicroseconds - transitionAtJoin(i).inMicroseconds;
    }
    return Duration(microseconds: math.max(0, micros));
  }

  /// Middle of the overlap at the join after clip [index] — where the timeline
  /// puts its transition marker, and what a tap there opens.
  Duration joinCenterAt(int index) {
    if (index < 0 || index >= joinCount) return Duration.zero;
    final int leftEnd =
        clipStartAt(index).inMicroseconds + clips[index].duration.inMicroseconds;
    final int rightStart = clipStartAt(index + 1).inMicroseconds;
    return Duration(microseconds: (leftEnd + rightStart) ~/ 2);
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
    List<ClipTransition>? transitions,
    List<AudioTrack>? audioTracks,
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
      transitions: transitions ?? this.transitions,
      audioTracks: audioTracks ?? this.audioTracks,
    );
  }

  /// Audio layers of one kind, in the order they were added.
  List<AudioTrack> audioTracksOf(AudioTrackKind kind) =>
      audioTracks.where((AudioTrack t) => t.kind == kind).toList();

  AudioTrack? audioTrackById(String id) {
    for (final AudioTrack track in audioTracks) {
      if (track.id == id) return track;
    }
    return null;
  }

  /// Appends a layer. A track with the same id replaces the existing one, so
  /// adding after a duration probe updates rather than duplicates.
  EditorProject addAudioTrack(AudioTrack track) => copyWith(
        audioTracks: <AudioTrack>[
          for (final AudioTrack existing in audioTracks)
            if (existing.id != track.id) existing,
          track,
        ],
      );

  /// Replaces the layer with the same id. Returns this project when the id is
  /// unknown, so a stale sheet cannot invent a track.
  EditorProject updateAudioTrack(AudioTrack track) {
    if (audioTrackById(track.id) == null) return this;
    return copyWith(
      audioTracks: <AudioTrack>[
        for (final AudioTrack existing in audioTracks)
          existing.id == track.id ? track : existing,
      ],
    );
  }

  EditorProject removeAudioTrack(String trackId) => copyWith(
        audioTracks: <AudioTrack>[
          for (final AudioTrack track in audioTracks)
            if (track.id != trackId) track,
        ],
      );

  /// Sets one clip's own level.
  EditorProject withClipVolume(String clipId, double volume) {
    if (clips.every((TimelineClip c) => c.id != clipId)) return this;
    return copyWith(
      clips: <TimelineClip>[
        for (final TimelineClip clip in clips)
          clip.id == clipId ? clip.withVolume(volume) : clip,
      ],
    );
  }

  /// Whether any layer will move the mix — used for the toolbar dot and to skip
  /// an all-muted audio chain.
  bool get hasAudibleTracks => audioTracks.any((AudioTrack t) => t.isAudible);

  /// Original clip sound is on when at least one clip is not muted.
  bool get hasOriginalSound => clips.any((TimelineClip c) => !c.isMuted);

  /// Sets the type and/or length of the join after clip [join].
  ///
  /// Values are clamped to what the sheet offers so a stored document cannot
  /// ask for a 12-second crossfade inside a 1-second clip.
  EditorProject withTransition(int join, {String? type, double? seconds}) {
    if (join < 0 || join >= joinCount) return this;
    final ClipTransition? existing = transitionOverrideAt(join);
    final ClipTransition next = ClipTransition(
      leftClipId: clips[join].id,
      type: canonicalTransitionType(
        type ?? existing?.type ?? manifest.transition.type,
      ),
      seconds: (seconds ?? existing?.seconds ?? manifest.transition.duration)
          .clamp(minTransitionSeconds, maxTransitionSeconds)
          .toDouble(),
    );
    return copyWith(
      transitions: <ClipTransition>[
        for (final ClipTransition transition in transitions)
          if (transition.leftClipId != next.leftClipId) transition,
        next,
      ],
    );
  }

  /// Gives every gap the same type, keeping each gap's own length.
  EditorProject withTransitionOnAllJoins(String type) {
    if (joinCount == 0) return this;
    final String canonical = canonicalTransitionType(type);
    return copyWith(
      transitions: <ClipTransition>[
        for (int i = 0; i < joinCount; i++)
          ClipTransition(
            leftClipId: clips[i].id,
            type: canonical,
            seconds: (transitionOverrideAt(i)?.seconds ??
                    manifest.transition.duration)
                .clamp(minTransitionSeconds, maxTransitionSeconds)
                .toDouble(),
          ),
      ],
    );
  }

  /// Drops a gap's override, so it falls back to the template's transition.
  EditorProject withoutTransition(int join) {
    if (join < 0 || join >= joinCount) return this;
    final String left = clips[join].id;
    return copyWith(
      transitions: <ClipTransition>[
        for (final ClipTransition transition in transitions)
          if (transition.leftClipId != left) transition,
      ],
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
