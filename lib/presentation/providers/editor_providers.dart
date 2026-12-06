import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/voice_recorder.dart';
import '../../core/video/video_render_service.dart';
import '../../domain/entities/audio_track.dart';
import '../../domain/entities/editor_project.dart';
import '../../domain/entities/look.dart';
import '../../domain/entities/sticker_overlay.dart';
import '../../domain/entities/template.dart';
import '../../domain/entities/template_manifest.dart';
import '../../domain/entities/text_overlay.dart';
import '../../domain/entities/timeline_clip.dart';
import 'content_providers.dart';

/// One instance for the whole app: FFmpegKit only allows a handful of
/// concurrent sessions, and the export sheet needs to know about the preview
/// render that may already be running.
final Provider<VideoRenderService> videoRenderServiceProvider =
    Provider<VideoRenderService>((Ref ref) => VideoRenderService());

/// A template by document id, for the preview route (`/template/:id`).
/// Returns null instead of throwing when the document disappeared, so the
/// screen can show "template not found" rather than a red error page.
final templateByIdProvider =
    FutureProvider.family<Template?, String>((Ref ref, String id) {
  return ref.watch(templateRepositoryProvider).findById(id);
});

/// The render recipe for a template, downloaded from Storage and cached by the
/// repository. The preview screen and the editor both read this.
final templateManifestProvider =
    FutureProvider.family<TemplateManifest, Template>((Ref ref, Template t) {
  return ref.watch(templateRepositoryProvider).loadManifest(t);
});

/// Holds the edit that the timeline screen is working on.
///
/// Kept in a notifier (not widget state) so the export sheet, the route and a
/// future undo stack can all observe the same document. Every mutation returns
/// a new immutable [EditorProject].
class EditorProjectNotifier extends Notifier<EditorProject?> {
  int _nextClipId = 0;

  @override
  EditorProject? build() => null;

  /// Starts a new edit. Called when the preview screen hands over its clips.
  EditorProject start({
    required Template template,
    required TemplateManifest manifest,
    required List<TimelineClip> clips,
    ExportSettings? export,
  }) {
    final EditorProject project = EditorProject(
      id: 'project_${DateTime.now().millisecondsSinceEpoch}',
      template: template,
      manifest: manifest,
      clips: List<TimelineClip>.unmodifiable(clips),
      export: export ?? ExportSettings.fromPreset(manifest.export),
    );
    state = project;
    return project;
  }

  /// Ids only need to be unique inside one edit; a counter is deterministic
  /// (unlike a random UUID) which keeps tests readable.
  String nextClipId() => 'clip_${++_nextClipId}';

  void splitAt(Duration position) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.splitAt(position, newId: nextClipId());
  }

  void setSpeed(String clipId, double speed) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.updateClip(clipId, (TimelineClip c) => c.withSpeed(speed));
  }

  void rotate(String clipId) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.updateClip(clipId, (TimelineClip c) => c.rotateClockwise());
  }

  /// Nudges the trim window of one clip by [delta] seconds, from the head
  /// ([fromStart]) or the tail. Negative values extend the window back out.
  void trim(String clipId, {required bool fromStart, required double delta}) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.updateClip(clipId, (TimelineClip c) {
      final Duration shift = Duration(milliseconds: (delta * 1000).round());
      if (fromStart) {
        return c.trimmed(sourceStart: c.sourceStart + shift);
      }
      return c.trimmed(sourceEnd: c.sourceEnd + shift);
    });
  }

  void remove(String clipId) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.removeClip(clipId);
  }

  /// Appends gallery imports, capped at the template's own limit
  /// (`manifest.clips.max`) so a 3-clip template cannot quietly grow to 40.
  /// Returns the clips that were actually added.
  List<TimelineClip> addClips(List<TimelineClip> clips) {
    final EditorProject? current = state;
    if (current == null || clips.isEmpty) return const <TimelineClip>[];

    final int room = current.manifest.clips.max - current.clips.length;
    if (room <= 0) return const <TimelineClip>[];

    final List<TimelineClip> added =
        List<TimelineClip>.unmodifiable(clips.take(room));
    state = current.copyWith(
      clips: List<TimelineClip>.unmodifiable(
        <TimelineClip>[...current.clips, ...added],
      ),
    );
    return added;
  }

  void move(String clipId, int delta) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.moveClip(clipId, delta);
  }

  void setTitle(String text) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.copyWith(titleText: text);
  }

  void toggleMusic() {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.copyWith(musicEnabled: !current.musicEnabled);
  }

  /// Adds a sound layer, or replaces the layer with the same id.
  void putAudioTrack(AudioTrack track) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.addAudioTrack(track);
  }

  void setAudioTrackGain(String trackId, double gain) {
    final EditorProject? current = state;
    if (current == null) return;
    final AudioTrack? track = current.audioTrackById(trackId);
    if (track == null) return;
    state = current.updateAudioTrack(track.withGain(gain));
  }

  void removeAudioTrack(String trackId) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.removeAudioTrack(trackId);
  }

  /// Level of one clip's own sound, 0..2.
  void setClipVolume(String clipId, double volume) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.withClipVolume(clipId, volume);
  }

  void setExport(ExportSettings export) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.copyWith(export: export);
  }

  // ---------------------------------------------------------------------------
  // Text overlays
  // ---------------------------------------------------------------------------

  /// Adds [overlay] on top of every existing layer. The id must be unique:
  /// callers mint it from the clock, the same way clip ids are minted.
  void addOverlay(TextOverlay overlay) {
    final EditorProject? current = state;
    if (current == null) return;
    if (current.overlayById(overlay.id) != null) return;
    state = current.addOverlay(overlay);
  }

  /// Replaces an existing overlay wholesale — text, colour, size, position and
  /// timing all arrive as one immutable value.
  void updateOverlay(TextOverlay overlay) {
    final EditorProject? current = state;
    if (current == null) return;
    final EditorProject next = current.updateOverlay(overlay);
    if (identical(next, current)) return;
    state = next;
  }

  /// Applies [change] to one overlay without the caller having to hold a stale
  /// copy of it — the monitor's drag gesture uses this on every frame.
  void editOverlay(
    String overlayId,
    TextOverlay Function(TextOverlay overlay) change,
  ) {
    final EditorProject? current = state;
    if (current == null) return;
    final TextOverlay? overlay = current.overlayById(overlayId);
    if (overlay == null) return;
    updateOverlay(change(overlay));
  }

  void removeOverlay(String overlayId) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.removeOverlay(overlayId);
  }

  void addSticker(StickerOverlay sticker) {
    final EditorProject? current = state;
    if (current == null) return;
    if (current.stickerById(sticker.id) != null) return;
    state = current.addSticker(sticker);
  }

  /// Applies [change] to one sticker without the caller holding a stale copy —
  /// the monitor's drag and pinch gestures use this on every frame.
  void editSticker(
    String stickerId,
    StickerOverlay Function(StickerOverlay sticker) change,
  ) {
    final EditorProject? current = state;
    if (current == null) return;
    final StickerOverlay? sticker = current.stickerById(stickerId);
    if (sticker == null) return;
    final EditorProject next = current.updateSticker(change(sticker));
    if (identical(next, current)) return;
    state = next;
  }

  void removeSticker(String stickerId) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.removeSticker(stickerId);
  }

  /// Picks the look for the whole film, or clears it with null. Re-picking the
  /// look that is already on keeps its strength; a different look starts at full
  /// strength rather than inheriting a strength tuned for the old one.
  void setLook(LookPreset? preset) {
    final EditorProject? current = state;
    if (current == null) return;
    if (preset == null) {
      if (current.look == null) return;
      state = current.withLook(null);
      return;
    }
    final Look? active = current.look;
    final double intensity =
        active != null && active.preset.id == preset.id ? active.intensity : 1.0;
    state = current.withLook(Look(preset: preset, intensity: intensity));
  }

  /// Moves the intensity of the current look; does nothing when none is picked.
  void setLookIntensity(double intensity) {
    final EditorProject? current = state;
    if (current == null || current.look == null) return;
    state = current.withLookIntensity(intensity);
  }

  /// Sets the transition at the join after clip [join]; null keeps whatever the
  /// gap already had so the sheet can move one value at a time.
  void setTransition(int join, {String? type, double? seconds}) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.withTransition(join, type: type, seconds: seconds);
  }

  /// Gives every gap the same transition type, keeping each gap's length.
  void setTransitionOnAllJoins(String type) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.withTransitionOnAllJoins(type);
  }

  /// Puts one gap back on the template's transition.
  void resetTransition(int join) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.withoutTransition(join);
  }

  /// Drops overlays the user opened the sheet for and closed without typing in.
  void pruneBlankOverlays() {
    final EditorProject? current = state;
    if (current == null) return;
    if (current.overlays.every((TextOverlay o) => !o.isBlank)) return;
    state = current.copyWith(
      overlays:
          current.overlays.where((TextOverlay o) => !o.isBlank).toList(),
    );
  }

  void clear() => state = null;
}

final NotifierProvider<EditorProjectNotifier, EditorProject?> editorProjectProvider =
    NotifierProvider<EditorProjectNotifier, EditorProject?>(
  EditorProjectNotifier.new,
);

/// Microphone capture for the voiceover tool. Overridden with a fake in widget
/// tests so no plugin is loaded; disposed with the provider.
final Provider<VoiceRecorder> voiceRecorderProvider =
    Provider<VoiceRecorder>((Ref ref) {
  final VoiceRecorder recorder = createVoiceRecorder();
  ref.onDispose(recorder.dispose);
  return recorder;
});
