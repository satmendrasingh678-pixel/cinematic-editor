import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/video/video_render_service.dart';
import '../../domain/entities/editor_project.dart';
import '../../domain/entities/template.dart';
import '../../domain/entities/template_manifest.dart';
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

  void setExport(ExportSettings export) {
    final EditorProject? current = state;
    if (current == null) return;
    state = current.copyWith(export: export);
  }

  void clear() => state = null;
}

final NotifierProvider<EditorProjectNotifier, EditorProject?> editorProjectProvider =
    NotifierProvider<EditorProjectNotifier, EditorProject?>(
  EditorProjectNotifier.new,
);
