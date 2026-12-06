import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/theme.dart';
import '../../../core/video/ffmpeg_command_builder.dart';
import '../../../core/video/video_render_service.dart';
import '../../../domain/entities/audio_track.dart';
import '../../../domain/entities/clip_transition.dart';
import '../../../domain/entities/editor_project.dart';
import '../../../domain/entities/look.dart';
import '../../../domain/entities/sticker_overlay.dart';
import '../../../domain/entities/template.dart';
import '../../../domain/entities/template_manifest.dart';
import '../../../domain/entities/text_overlay.dart';
import '../../../domain/entities/timeline_clip.dart';
import '../../providers/editor_providers.dart';
import '../../widgets/video_surface.dart';
import 'widgets/export_sheet.dart';
import 'widgets/audio_sheet.dart';
import 'widgets/timeline_painter.dart';

/// Everything the editor needs, handed over from the preview screen through
/// `go_router`'s `extra` (no global "current template" state to leak).
class EditorLaunch {
  const EditorLaunch({
    required this.template,
    required this.manifest,
    required this.clips,
  });

  final Template template;
  final TemplateManifest manifest;
  final List<TimelineClip> clips;
}

/// Part 3: the pro timeline.
///
/// The document lives in [editorProjectProvider] so the export sheet, the
/// painter and (later) undo all read one immutable value. Only view state —
/// playhead, zoom, selection — is local to the screen.
class TimelineEditorScreen extends ConsumerStatefulWidget {
  const TimelineEditorScreen({super.key, required this.launch});

  final EditorLaunch launch;

  @override
  ConsumerState<TimelineEditorScreen> createState() =>
      _TimelineEditorScreenState();
}

class _TimelineEditorScreenState extends ConsumerState<TimelineEditorScreen> {
  static const double _minPps = 14;
  static const double _maxPps = 220;

  /// Used when a picked file cannot be probed: an 8-second block still splits
  /// and trims, where a zero-length clip would be unselectable.
  static const Duration _fallbackClipLength = Duration(seconds: 8);

  Duration _playhead = Duration.zero;
  double _pixelsPerSecond = 48;
  String? _selectedClipId;
  String? _selectedOverlayId;
  String? _selectedStickerId;

  /// See [_stickerPinchStart].
  double? _pinchBaseRatio;
  String? _monitorOverride;
  RenderTask? _previewTask;
  bool _preparingPreview = false;
  final ImagePicker _picker = ImagePicker();
  bool _addingClips = false;

  /// Guards the audio picker: tapping "Add music" twice must not open two
  /// file sheets, and the probe must finish before the layer is put down.
  bool _pickingAudio = false;

  VideoRenderService get _service => ref.read(videoRenderServiceProvider);
  EditorProjectNotifier get _editor =>
      ref.read(editorProjectProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Starting the edit after the first frame keeps provider mutation out of
    // the build phase (Riverpod forbids modifying a provider mid-build).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _editor.start(
        template: widget.launch.template,
        manifest: widget.launch.manifest,
        clips: widget.launch.clips,
      );
      final List<TimelineClip> clips = widget.launch.clips;
      if (clips.isNotEmpty) {
        setState(() => _selectedClipId = clips.first.id);
      }
    });
  }

  @override
  void dispose() {
    _previewTask?.cancel();
    super.dispose();
  }

  TimelineClip? _clipAt(EditorProject project, Duration position) {
    final (int index, Duration offset)? hit = project.locate(position);
    if (hit == null) return null;
    return project.clips[hit.$1];
  }

  TimelineClip? get _selectedClip {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null) return null;
    final String? id = _selectedClipId;
    if (id != null) {
      for (final TimelineClip clip in project.clips) {
        if (clip.id == id) return clip;
      }
    }
    return _clipAt(project, _playhead);
  }

  /// Tapping the timeline seeks, unless the tap lands on a transition marker:
  /// the join between two clips then opens its own sheet instead.
  void _handleTimelineTap(double x) {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null) return;
    final int? join = _joinAt(project, x);
    if (join == null) {
      _selectAt(x);
      return;
    }
    unawaited(_transitionSheet(join));
  }

  /// The join whose marker sits within a finger's width of [x], if any.
  int? _joinAt(EditorProject project, double x) {
    for (int i = 0; i < project.joinCount; i++) {
      final double center =
          project.joinCenterAt(i).inMicroseconds / Duration.microsecondsPerSecond;
      if ((center * _pixelsPerSecond - x).abs() <= 18) return i;
    }
    return null;
  }

  void _selectAt(double x) {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null) return;
    final Duration position = Duration(
      microseconds: (x / _pixelsPerSecond * 1e6).round(),
    );
    final Duration clamped = position > project.duration
        ? project.duration
        : (position < Duration.zero ? Duration.zero : position);
    final TimelineClip? clip = _clipAt(project, clamped);
    setState(() {
      _playhead = clamped;
      _selectedClipId = clip?.id;
    });
  }

  void _split() {
    final EditorProject? before = ref.read(editorProjectProvider);
    if (before == null) return;
    _editor.splitAt(_playhead);
    final EditorProject? after = ref.read(editorProjectProvider);
    if (after == null) return;
    if (after.clips.length == before.clips.length) {
      _toast('Too close to the clip edge to split');
      return;
    }
    setState(() => _selectedClipId = null);
    _toast('Clip split');
  }

  /// Adds gallery clips after the last block. The template's own limit decides
  /// how many fit, so this can be pressed repeatedly on a 5-clip template
  /// without overrunning it.
  Future<void> _addClips() async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null || _addingClips) return;

    final int room = project.manifest.clips.max - project.clips.length;
    if (room <= 0) {
      _toast('This template takes ${project.manifest.clips.max} clips');
      return;
    }

    setState(() => _addingClips = true);
    try {
      final List<XFile> files = await _picker.pickMultiVideo(limit: room);
      if (files.isEmpty || !mounted) return;

      final List<TimelineClip> picked = <TimelineClip>[];
      for (final XFile file in files.take(room)) {
        final Duration? length = await _service.durationOf(file.path);
        picked.add(
          TimelineClip(
            id: 'import_${DateTime.now().microsecondsSinceEpoch}'
                '_${picked.length}',
            sourcePath: file.path,
            sourceStart: Duration.zero,
            sourceEnd: length ?? _fallbackClipLength,
            label: 'Clip ${project.clips.length + picked.length + 1}',
          ),
        );
      }

      final List<TimelineClip> added = _editor.addClips(picked);
      if (!mounted) return;
      if (added.isEmpty) {
        _toast('This template takes ${project.manifest.clips.max} clips');
        return;
      }

      setState(() {
        _selectedClipId = added.first.id;
        _monitorOverride = null;
      });
      _toast(added.length == 1 ? 'Clip added' : '${added.length} clips added');
    } catch (error) {
      if (mounted) _toast('Could not read the selected clips: $error');
    } finally {
      if (mounted) setState(() => _addingClips = false);
    }
  }

  /// Cycles 1x → 0.5x → 1.5x → 2x → 1x. A menu would be more precise; the
  /// cycle covers the four speeds a cinematic cut actually uses.
  void _cycleSpeed() {
    final TimelineClip? clip = _selectedClip;
    if (clip == null) return _toast('Select a clip first');
    const List<double> speeds = <double>[1, 0.5, 1.5, 2];
    final int current = speeds.indexWhere(
      (double s) => (s - clip.speed).abs() < 0.01,
    );
    final double next = speeds[(current + 1) % speeds.length];
    _editor.setSpeed(clip.id, next);
    _toast('Speed ${next}x');
  }

  void _rotate() {
    final TimelineClip? clip = _selectedClip;
    if (clip == null) return _toast('Select a clip first');
    _editor.rotate(clip.id);
    _toast('Rotated 90°');
  }

  void _delete() {
    final TimelineClip? clip = _selectedClip;
    if (clip == null) return _toast('Select a clip first');
    _editor.remove(clip.id);
    setState(() {
      _selectedClipId = null;
      _monitorOverride = null;
      final EditorProject? project = ref.read(editorProjectProvider);
      if (project != null && _playhead > project.duration) {
        _playhead = project.duration;
      }
    });
    _toast('Clip removed');
  }

  Future<void> _trimSheet() async {
    final TimelineClip? clip = _selectedClip;
    if (clip == null) return _toast('Select a clip first');

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
      ),
      builder: (BuildContext context) => _TrimSheet(
        clipId: clip.id,
        onNudge: (bool fromStart, double delta) {
          _editor.trim(clip.id, fromStart: fromStart, delta: delta);
          final EditorProject? project = ref.read(editorProjectProvider);
          if (project != null && _playhead > project.duration) {
            setState(() => _playhead = project.duration);
          }
        },
      ),
    );
  }

  /// Opens the text editor for the selected overlay, or creates one at the
  /// playhead.
  ///
  /// The overlay is written to the document as soon as the sheet opens, and
  /// every control edits it in place, so the monitor behind the sheet is a live
  /// preview rather than a preview of a value that has not been applied yet. A
  /// sheet closed without typing leaves a blank overlay behind; it is pruned on
  /// close and never reaches the render in the meantime.
  Future<void> _textSheet() async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null || project.clips.isEmpty) {
      return _toast('Add a clip first');
    }

    final TextOverlay? existing = _selectedOverlay(project);
    final bool created = existing == null;

    final TextOverlay overlay;
    if (existing != null) {
      overlay = existing;
    } else {
      final Duration start =
          _playhead >= project.duration ? Duration.zero : _playhead;
      final Duration wanted = start + const Duration(seconds: 3);
      overlay = TextOverlay(
        id: 'text_${DateTime.now().microsecondsSinceEpoch}',
        text: '',
        start: start,
        end: wanted > project.duration ? project.duration : wanted,
      );
      _editor.addOverlay(overlay);
    }

    final String overlayId = overlay.id;
    setState(() {
      _selectedOverlayId = overlayId;
      // Park the playhead inside the overlay's window: text drawn outside its
      // own time range would be invisible while the user edits it.
      if (!overlay.visibleAt(_playhead)) {
        _playhead = overlay.start;
      }
      _monitorOverride = null;
    });

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
      ),
      builder: (BuildContext context) => _TextSheet(
        overlayId: overlayId,
        projectLimit: project.duration,
      ),
    );

    if (!mounted) return;
    _editor.pruneBlankOverlays();
    final EditorProject? after = ref.read(editorProjectProvider);
    if (created && after?.overlayById(overlayId) == null) {
      setState(() => _selectedOverlayId = null);
    }
  }

  TextOverlay? _selectedOverlay(EditorProject project) {
    final String? id = _selectedOverlayId;
    if (id == null) return null;
    return project.overlayById(id);
  }

  /// Dragging on the monitor moves the selected text by a fraction of the frame,
  /// so a 1080p export and a 540p preview agree on where the text sits.
  void _moveOverlay(String overlayId, double dx, double dy) {
    _editor.editOverlay(
      overlayId,
      (TextOverlay overlay) => overlay.movedTo(overlay.x + dx, overlay.y + dy),
    );
  }

  /// Opens the sticker picker at the playhead. Picking art writes the sticker to
  /// the document straight away, so the monitor behind the sheet shows exactly
  /// what the export will burn in.
  Future<void> _stickerSheet() async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null || project.clips.isEmpty) {
      _toast('Add a clip first');
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
      ),
      builder: (BuildContext context) => _StickerSheet(
        playhead: _playhead,
        projectLimit: project.duration,
        onPicked: _addSticker,
        selectedStickerId: _selectedStickerId,
      ),
    );
  }

  /// Opens the transition sheet for the join after clip [join].
  Future<void> _transitionSheet(int join) async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null || join < 0 || join >= project.joinCount) {
      _toast('Tap the diamond between two clips');
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
      ),
      builder: (BuildContext context) => _TransitionSheet(join: join),
    );
  }

  /// Opens the look sheet. The monitor keeps showing the ungraded film while the
  /// sheet is open — the real grade comes from the LUT, so it is shown by
  /// rendering rather than faked with a tint.
  Future<void> _audioSheet() async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null || project.clips.isEmpty) {
      _toast('Add a clip first');
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
      ),
      builder: (BuildContext context) => AudioSheet(
        playhead: _playhead,
        selectedClipId: _selectedClipId,
        onAdd: _pickAudio,
        onClose: () => Navigator.of(context).pop(),
      ),
    );
  }

  /// Opens the phone's file browser for an audio file and puts the layer down.
  ///
  /// The picker returns a local copy, so the export never depends on a content
  /// URI that has gone stale. The length probe is best-effort: a file that
  /// cannot be probed still plays, it only draws a shorter bar on the A1 lane.
  Future<void> _pickAudio(AudioTrackKind kind) async {
    if (_pickingAudio) return;
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null) return;

    _pickingAudio = true;
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        type: FileType.audio,
        dialogTitle: switch (kind) {
          AudioTrackKind.music => 'Pick background music',
          AudioTrackKind.voiceover => 'Pick a voiceover recording',
          AudioTrackKind.sfx => 'Pick a sound effect',
        },
      );
      if (file == null || file.path == null) return;

      final Duration length =
          await _service.durationOf(file.path!) ?? Duration.zero;

      // Music starts at the top; a voiceover or effect belongs under the frame
      // the user is looking at. A playhead parked on the last frame falls back
      // to the top, where the layer can actually be heard.
      Duration start = Duration.zero;
      if (kind != AudioTrackKind.music && _playhead < project.duration) {
        start = _playhead;
      }

      _editor.putAudioTrack(
        AudioTrack(
          id: 'audio_${kind.name}_${DateTime.now().microsecondsSinceEpoch}',
          path: file.path!,
          kind: kind,
          start: start,
          gain: kind.defaultGain,
          length: length,
          label: file.name,
        ),
      );
      if (mounted) _toast('${kind.label} added');
    } catch (error) {
      if (mounted) {
        _toast('Could not add ${kind.label.toLowerCase()}: $error');
      }
    } finally {
      _pickingAudio = false;
    }
  }


  Future<void> _lookSheet() async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null || project.clips.isEmpty) {
      _toast('Add a clip first');
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
      ),
      builder: (BuildContext context) => _LookSheet(
        onPreview: () {
          Navigator.of(context).pop();
          unawaited(_playPreview());
        },
      ),
    );
  }

  /// Places one sticker at the playhead, centred, and selects it.
  void _addSticker(StickerAsset art) {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null) return;

    final Duration start = _playhead >= project.duration ? Duration.zero : _playhead;
    final Duration wanted = start + const Duration(seconds: 3);
    final StickerOverlay sticker = StickerOverlay(
      id: 'sticker_${DateTime.now().microsecondsSinceEpoch}',
      asset: art.asset,
      start: start,
      end: wanted > project.duration ? project.duration : wanted,
    );
    _editor.addSticker(sticker);
    setState(() => _selectedStickerId = sticker.id);
    _toast('${art.label} added');
  }

  /// Same rule as text: a delta in frame fractions, never in pixels.
  void _moveSticker(String stickerId, double dx, double dy) {
    _editor.editSticker(
      stickerId,
      (StickerOverlay sticker) =>
          sticker.movedTo(sticker.x + dx, sticker.y + dy),
    );
  }

  /// Size at the moment a pinch began. `ScaleUpdateDetails.scale` is relative
  /// to the gesture's start, so it has to be applied to this, not multiplied
  /// into the live value on every frame (which compounds).
  void _stickerPinchStart(String stickerId) {
    _pinchBaseRatio =
        ref.read(editorProjectProvider)?.stickerById(stickerId)?.scaleRatio;
    setState(() => _selectedStickerId = stickerId);
  }

  /// Pinch scales from the size the sticker had when the fingers landed.
  void _scaleSticker(String stickerId, double factor) {
    final double? base = _pinchBaseRatio;
    if (base == null) return;
    _editor.editSticker(
      stickerId,
      (StickerOverlay sticker) => sticker.scaledTo(base * factor),
    );
  }

  Future<void> _titleDialog() async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null) return;
    final TextEditingController controller =
        TextEditingController(text: project.titleText);
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: AppColors.surfaceRaised,
        title: Text('Title card', style: AppType.title20),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          style: AppType.body16,
          decoration: const InputDecoration(
            hintText: 'CHAPTER ONE',
            counterStyle: TextStyle(color: AppColors.muted),
          ),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Cancel', style: AppType.body14Muted),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(
              'Save',
              style: AppType.body14.copyWith(color: AppColors.accent),
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result != null) _editor.setTitle(result.trim());
  }

  Future<void> _export() async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null || project.clips.isEmpty) {
      return _toast('Add at least one clip');
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
      ),
      builder: (BuildContext context) => ExportSheet(
        project: project,
        service: _service,
      ),
    );
  }

  /// Renders the same 3-second silent preview the template screen showed, and
  /// plays it in the monitor so the edit can be checked without exporting.
  Future<void> _playPreview() async {
    final EditorProject? project = ref.read(editorProjectProvider);
    if (project == null || project.clips.isEmpty) {
      return _toast('Add at least one clip');
    }
    if (_preparingPreview) return;

    setState(() => _preparingPreview = true);
    await _previewTask?.cancel();
    try {
      final String output = await _service.cacheFile(
        // The look is part of the name: switching looks must render a new file
        // rather than overwrite the one the player is showing.
        'editor_preview_${project.clips.length}_${project.duration.inSeconds}'
        '_${project.look?.preset.id ?? 'none'}'
        '_${((project.look?.intensity ?? 0) * 100).round()}',
        '.mp4',
      );
      final RenderTask task = await _service.startPreview(
        PreviewRequest(project: project, outputPath: output),
      );
      _previewTask = task;
      final String path = await task.done;
      if (!mounted) return;
      setState(() => _monitorOverride = path);
    } on RenderCancelled {
      // Replaced by a newer preview request.
    } catch (error) {
      if (mounted) _toast('Preview failed: $error');
    } finally {
      if (mounted) setState(() => _preparingPreview = false);
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: AppType.body14),
          backgroundColor: AppColors.surfaceRaised,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1600),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final EditorProject? project = ref.watch(editorProjectProvider);

    if (project == null) {
      return const Scaffold(
        backgroundColor: AppColors.bg,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.accent),
        ),
      );
    }

    final double timelineWidth = math.max(
      MediaQuery.of(context).size.width,
      project.durationSeconds * _pixelsPerSecond + 48,
    );

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _Header(project: project, onBack: () => context.pop()),
            _Monitor(
              project: project,
              playhead: _playhead,
              overridePath: _monitorOverride,
              selectedOverlayId: _selectedOverlayId,
              onSelectOverlay: (String id) =>
                  setState(() => _selectedOverlayId = id),
              onMoveOverlay: _moveOverlay,
              selectedStickerId: _selectedStickerId,
              onSelectSticker: (String id) =>
                  setState(() => _selectedStickerId = id),
              onMoveSticker: _moveSticker,
              onScaleSticker: _scaleSticker,
              onPinchStart: _stickerPinchStart,
            ),
            const SizedBox(height: AppSpace.sm),
            _TransportBar(
              project: project,
              playhead: _playhead,
              busyPreview: _preparingPreview,
              onPlayPreview: _playPreview,
            ),
            const SizedBox(height: AppSpace.sm),
            Expanded(
              child: _TimelineViewport(
                project: project,
                playhead: _playhead,
                pixelsPerSecond: _pixelsPerSecond,
                selectedClipId: _selectedClipId,
                width: timelineWidth,
                onSeek: _selectAt,
                onTap: _handleTimelineTap,
                onZoom: (double factor) {
                  setState(() {
                    _pixelsPerSecond = (_pixelsPerSecond * factor)
                        .clamp(_minPps, _maxPps)
                        .toDouble();
                  });
                },
              ),
            ),
            _Toolbar(
              project: project,
              onAdd: _addClips,
              onSplit: _split,
              onSpeed: _cycleSpeed,
              onRotate: _rotate,
              onTrim: _trimSheet,
              onDelete: _delete,
              onText: _textSheet,
              onSticker: _stickerSheet,
              onLook: _lookSheet,
              onTitle: _titleDialog,
              onAudio: _audioSheet,
              onExport: _export,
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.project, required this.onBack});

  final EditorProject project;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final int total = project.clips.length;
    final bool inRange = project.isWithinClipRange;

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.lg, 0),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Back',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
            color: AppColors.text,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  project.template.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.title17,
                ),
                Text(
                  '$total clips · ${_fmt(project.duration)} · '
                  '${project.export.label}',
                  style: AppType.numeric11Muted,
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.sm,
              vertical: 3,
            ),
            decoration: BoxDecoration(
              color: inRange
                  ? AppColors.surfaceRaised
                  : AppColors.danger.withValues(alpha: 0.15),
              borderRadius: AppRadius.smallAll,
            ),
            child: Text(
              inRange ? 'ON BRIEF' : '${project.manifest.clips.min}–${project.manifest.clips.max}',
              style: AppType.numeric11Muted.copyWith(
                color: inRange ? AppColors.success : AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }

  static String _fmt(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

/// Top monitor: the rendered preview when one exists, otherwise the source clip
/// under the playhead, seeked to the right frame.
class _Monitor extends StatelessWidget {
  const _Monitor({
    required this.project,
    required this.playhead,
    required this.overridePath,
    required this.selectedOverlayId,
    required this.onSelectOverlay,
    required this.onMoveOverlay,
    required this.selectedStickerId,
    required this.onSelectSticker,
    required this.onMoveSticker,
    required this.onScaleSticker,
    required this.onPinchStart,
  });

  final EditorProject project;
  final Duration playhead;
  final String? overridePath;
  final String? selectedOverlayId;
  final ValueChanged<String> onSelectOverlay;
  final void Function(String id, double dx, double dy) onMoveOverlay;
  final String? selectedStickerId;
  final ValueChanged<String> onSelectSticker;
  final void Function(String id, double dx, double dy) onMoveSticker;
  final void Function(String id, double factor) onScaleSticker;
  final ValueChanged<String> onPinchStart;

  @override
  Widget build(BuildContext context) {
    final (int index, Duration offset)? hit = project.locate(playhead);
    final List<TextOverlay> overlays = project.overlaysAt(playhead);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: AppRadius.largeAll,
          child: ColoredBox(
            color: AppColors.surface,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double width = constraints.maxWidth;
                final double height = constraints.maxHeight;
                return Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    if (overridePath != null)
                      LocalVideoSurface(
                        path: overridePath!,
                        loop: true,
                        muted: true,
                        fit: BoxFit.cover,
                      )
                    else if (hit == null)
                      Center(
                        child: Text('No clip here', style: AppType.body14Muted),
                      )
                    else
                      LocalVideoSurface(
                        // The source file, not the proxy: the monitor is the
                        // only place the user judges the real grade.
                        path: project.clips[hit.$1].sourcePath,
                        seekTo: project.clips[hit.$1].sourceTimeFor(hit.$2),
                        autoplay: false,
                        muted: false,
                        fit: BoxFit.cover,
                      ),
                    // Drawn from the same fractions the export burns them in
                    // at, so what is dragged here is what lands in the file.
                    for (final TextOverlay overlay in overlays)
                      CustomSingleChildLayout(
                        delegate: _CentredAt(
                          Offset(overlay.x * width, overlay.y * height),
                        ),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelectOverlay(overlay.id),
                          onPanUpdate: (DragUpdateDetails details) =>
                              onMoveOverlay(
                            overlay.id,
                            details.delta.dx / width,
                            details.delta.dy / height,
                          ),
                          child: _OverlayText(
                            overlay: overlay,
                            fontSize: height * overlay.sizeRatio,
                            selected: overlay.id == selectedOverlayId,
                          ),
                        ),
                      ),
                    // Stickers sit above the text, matching the order the
                    // filtergraph lays the layers down in. The box is sized
                    // explicitly rather than left to the child's intrinsic size,
                    // so the tap and drag target is exactly the sticker you see
                    // — and the bundled art is square, so width = height here,
                    // just as `scale2ref` keeps it in the export.
                    for (final StickerOverlay sticker
                        in project.stickersAt(playhead))
                      Positioned(
                        left: sticker.x * width - (sticker.scaleRatio * width) / 2,
                        top: sticker.y * height - (sticker.scaleRatio * width) / 2,
                        width: sticker.scaleRatio * width,
                        height: sticker.scaleRatio * width,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onSelectSticker(sticker.id),
                          // One recogniser for drag and pinch: two competing
                          // ones would fight and drop the first finger.
                          // `details.scale` is measured from the start of the
                          // gesture, so the base size is captured there rather
                          // than multiplied in on every frame.
                          onScaleStart: (_) => onPinchStart(sticker.id),
                          onScaleUpdate: (ScaleUpdateDetails details) {
                            if (details.pointerCount > 1) {
                              onScaleSticker(sticker.id, details.scale);
                              return;
                            }
                            onMoveSticker(
                              sticker.id,
                              details.focalPointDelta.dx / width,
                              details.focalPointDelta.dy / height,
                            );
                          },
                          child: Image.asset(
                            sticker.asset,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Puts a child's centre on [anchor] and lets it size itself up to the frame.
///
/// [Positioned] cannot do this: with only `left` set, the child is constrained
/// to the space between the anchor and the right edge, so text anchored near an
/// edge would wrap early.
class _CentredAt extends SingleChildLayoutDelegate {
  const _CentredAt(this.anchor);

  final Offset anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      anchor - Offset(childSize.width / 2, childSize.height / 2);

  @override
  bool shouldRelayout(_CentredAt oldDelegate) => oldDelegate.anchor != anchor;
}

/// One text layer on the monitor. The stroke is drawn as a second copy of the
/// same text, matching `drawtext`'s `borderw` so the preview and the export
/// agree on how heavy the outline is.
class _OverlayText extends StatelessWidget {
  const _OverlayText({
    required this.overlay,
    required this.fontSize,
    required this.selected,
  });

  final TextOverlay overlay;
  final double fontSize;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final TextStyle fill = TextStyle(
      fontFamily: 'Inter',
      fontSize: fontSize,
      height: 1.12,
      fontWeight: FontWeight.w700,
      letterSpacing: -fontSize * 0.02,
      color: Color(overlay.color),
    );
    final TextStyle stroke = TextStyle(
      fontFamily: 'Inter',
      fontSize: fontSize,
      height: 1.12,
      fontWeight: FontWeight.w700,
      letterSpacing: -fontSize * 0.02,
      foreground: Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = fontSize * 0.09
        ..strokeJoin = StrokeJoin.round
        ..color = const Color(0xFF000000),
    );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        border: Border.all(
          color: selected ? AppColors.accent : const Color(0x00000000),
          width: 1.5,
        ),
        borderRadius: AppRadius.smallAll,
      ),
      // Fidelity: the user's system font size must not resize text that is
      // burned in at a fixed fraction of the frame.
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (overlay.outline)
              Text(overlay.text, textAlign: TextAlign.center, style: stroke),
            Text(overlay.text, textAlign: TextAlign.center, style: fill),
          ],
        ),
      ),
    );
  }
}

class _TransportBar extends StatelessWidget {
  const _TransportBar({
    required this.project,
    required this.playhead,
    required this.busyPreview,
    required this.onPlayPreview,
  });

  final EditorProject project;
  final Duration playhead;
  final bool busyPreview;
  final VoidCallback onPlayPreview;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      child: Row(
        children: <Widget>[
          Text(_fmt(playhead), style: AppType.numeric13),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Container(
              height: 2,
              color: AppColors.border,
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: project.duration.inMilliseconds == 0
                    ? 0
                    : (playhead.inMilliseconds /
                            project.duration.inMilliseconds)
                        .clamp(0.0, 1.0),
                child: Container(color: AppColors.accent),
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Text(_fmt(project.duration), style: AppType.numeric13),
          IconButton(
            tooltip: 'Play 3-second preview',
            onPressed: busyPreview ? null : onPlayPreview,
            icon: busyPreview
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  )
                : const Icon(Icons.play_circle_fill_rounded),
            color: AppColors.accent,
          ),
        ],
      ),
    );
  }

  static String _fmt(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _TimelineViewport extends StatelessWidget {
  const _TimelineViewport({
    required this.project,
    required this.playhead,
    required this.pixelsPerSecond,
    required this.selectedClipId,
    required this.width,
    required this.onSeek,
    required this.onTap,
    required this.onZoom,
  });

  final EditorProject project;
  final Duration playhead;
  final double pixelsPerSecond;
  final String? selectedClipId;
  final double width;
  final ValueChanged<double> onSeek;
  final ValueChanged<double> onTap;
  final ValueChanged<double> onZoom;

  @override
  Widget build(BuildContext context) {
    final double height = TimelinePainter.heightFor();

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
          child: Row(
            children: <Widget>[
              Text('TIMELINE', style: AppType.label12),
              const Spacer(),
              IconButton(
                tooltip: 'Zoom out',
                visualDensity: VisualDensity.compact,
                onPressed: () => onZoom(0.8),
                icon: const Icon(Icons.remove, size: 18),
                color: AppColors.muted,
              ),
              IconButton(
                tooltip: 'Zoom in',
                visualDensity: VisualDensity.compact,
                onPressed: () => onZoom(1.25),
                icon: const Icon(Icons.add, size: 18),
                color: AppColors.muted,
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: width,
              height: height,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (TapDownDetails d) => onTap(d.localPosition.dx),
                onHorizontalDragUpdate: (DragUpdateDetails d) =>
                    onSeek(d.localPosition.dx),
                child: Semantics(
                  label: 'Timeline. ${project.clips.length} '
                      '${project.clips.length == 1 ? 'clip' : 'clips'}. '
                      '${project.audioTracks.isEmpty ? 'No audio layers.' : '${project.audioTracks.length} audio layers: ${project.audioTracks.map((AudioTrack t) => t.kind.label).toSet().join(', ')}.'}',
                  child: CustomPaint(
                    painter: TimelinePainter(
                      project: project,
                      pixelsPerSecond: pixelsPerSecond,
                      playhead: playhead,
                      selectedClipId: selectedClipId,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.project,
    required this.onAdd,
    required this.onSplit,
    required this.onSpeed,
    required this.onRotate,
    required this.onTrim,
    required this.onDelete,
    required this.onText,
    required this.onSticker,
    required this.onLook,
    required this.onTitle,
    required this.onAudio,
    required this.onExport,
  });

  final EditorProject project;
  final VoidCallback onAdd;
  final VoidCallback onSplit;
  final VoidCallback onSpeed;
  final VoidCallback onRotate;
  final VoidCallback onTrim;
  final VoidCallback onDelete;
  final VoidCallback onText;
  final VoidCallback onSticker;
  final VoidCallback onLook;
  final VoidCallback onTitle;
  final VoidCallback onAudio;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.sm,
        AppSpace.sm,
        AppSpace.sm,
        AppSpace.sm,
      ),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  _Tool(icon: Icons.add_photo_alternate_outlined, label: 'Add', onTap: onAdd),
                  // Second, not seventh: text is the tool people reach for
                  // most, and it must not sit behind a horizontal scroll.
                  _Tool(
                    icon: Icons.text_fields_rounded,
                    label: 'Text',
                    onTap: onText,
                    active: project.overlays.isNotEmpty,
                  ),
                  _Tool(
                    icon: Icons.emoji_emotions_outlined,
                    label: 'Sticker',
                    onTap: onSticker,
                    active: project.stickers.isNotEmpty,
                  ),
                  _Tool(
                    icon: Icons.filter_vintage_outlined,
                    label: 'Look',
                    onTap: onLook,
                    active: project.look != null,
                  ),
                  _Tool(icon: Icons.content_cut_rounded, label: 'Split', onTap: onSplit),
                  _Tool(icon: Icons.speed_rounded, label: 'Speed', onTap: onSpeed),
                  _Tool(icon: Icons.rotate_right_rounded, label: 'Rotate', onTap: onRotate),
                  _Tool(icon: Icons.tune_rounded, label: 'Trim', onTap: onTrim),
                  _Tool(icon: Icons.delete_outline_rounded, label: 'Delete', onTap: onDelete),
                  _Tool(icon: Icons.title_rounded, label: 'Title', onTap: onTitle),
                  // Audio sits with the other look-and-sound tools, before the
                  // edit commands: it is where a bed, a voiceover and the clip
                  // level are all set, so it must not hide behind the scroll.
                  _Tool(
                    icon: project.hasAudibleTracks
                        ? Icons.graphic_eq_rounded
                        : Icons.volume_up_outlined,
                    label: 'Audio',
                    onTap: onAudio,
                    active: project.hasAudibleTracks || project.musicEnabled,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          FilledButton(
            onPressed: onExport,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.onAccent,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.md,
              ),
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadius.smallAll,
              ),
            ),
            child: Text('Export', style: AppType.title17.copyWith(fontSize: 15)),
          ),
        ],
      ),
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadius.smallAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.xs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 20,
              color: active ? AppColors.accent : AppColors.text,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: AppType.numeric11Muted.copyWith(
                color: active ? AppColors.accent : AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Trim controls: nudge the head or the tail by 0.5 s per tap, with the exact
/// window shown so the user can see the change before exporting.
class _TrimSheet extends StatelessWidget {
  const _TrimSheet({required this.clipId, required this.onNudge});

  final String clipId;
  final void Function(bool fromStart, double delta) onNudge;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Trim clip', style: AppType.title20),
          const SizedBox(height: AppSpace.sm),
          Text(
            'Adjust the in and out points. Each tap moves the edge by 0.5s.',
            style: AppType.body14Muted,
          ),
          const SizedBox(height: AppSpace.lg),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('In point', style: AppType.label12),
                    const SizedBox(height: AppSpace.sm),
                    Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => onNudge(true, -0.5),
                          icon: const Icon(Icons.remove_circle_outline),
                          color: AppColors.text,
                        ),
                        IconButton(
                          onPressed: () => onNudge(true, 0.5),
                          icon: const Icon(Icons.add_circle_outline),
                          color: AppColors.text,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Out point', style: AppType.label12),
                    const SizedBox(height: AppSpace.sm),
                    Row(
                      children: <Widget>[
                        IconButton(
                          onPressed: () => onNudge(false, -0.5),
                          icon: const Icon(Icons.remove_circle_outline),
                          color: AppColors.text,
                        ),
                        IconButton(
                          onPressed: () => onNudge(false, 0.5),
                          icon: const Icon(Icons.add_circle_outline),
                          color: AppColors.text,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.onAccent,
                shape: const RoundedRectangleBorder(
                  borderRadius: AppRadius.smallAll,
                ),
              ),
              child: Text('Done', style: AppType.title17),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet for one text layer: wording, colour, size and how long it stays
/// on screen.
///
/// Edits go straight to the document, so the monitor above the sheet updates as
/// the user types and the export can never disagree with what was previewed.
class _TextSheet extends ConsumerStatefulWidget {
  const _TextSheet({required this.overlayId, required this.projectLimit});

  final String overlayId;
  final Duration projectLimit;

  @override
  ConsumerState<_TextSheet> createState() => _TextSheetState();
}

class _TextSheetState extends ConsumerState<_TextSheet> {
  /// White, brand gold, then the four accents that stay legible over footage.
  /// Every one of them is a token: no ad-hoc hex in the sheet.
  static const List<Color> _palette = <Color>[
    Color(0xFFFFFFFF),
    AppColors.accent,
    AppColors.danger,
    AppColors.success,
    AppColors.muted,
    AppColors.border,
  ];

  static const List<(String, double)> _sizes = <(String, double)>[
    ('S', 0.06),
    ('M', 0.085),
    ('L', 0.12),
  ];

  static const List<int> _durations = <int>[2, 3, 5];

  late final TextEditingController _controller;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    final TextOverlay? overlay =
        ref.read(editorProjectProvider)?.overlayById(widget.overlayId);
    _controller = TextEditingController(text: overlay?.text ?? '');
    _focus = FocusNode();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _edit(TextOverlay Function(TextOverlay overlay) change) {
    ref
        .read(editorProjectProvider.notifier)
        .editOverlay(widget.overlayId, change);
  }

  /// End of the overlay when the user picks a [seconds] length, clamped to the
  /// film so a long overlay never runs past the last frame.
  Duration _endFor(Duration start, int seconds) {
    final Duration wanted = start + Duration(seconds: seconds);
    if (wanted > widget.projectLimit) return widget.projectLimit;
    if (wanted - start < TextOverlay.minDuration) {
      return start + TextOverlay.minDuration;
    }
    return wanted;
  }

  @override
  Widget build(BuildContext context) {
    final TextOverlay? overlay = ref
        .watch(editorProjectProvider)
        ?.overlayById(widget.overlayId);

    // Deleted from the sheet itself; the route below is already popping.
    if (overlay == null) {
      return const SizedBox(height: 0, width: double.infinity);
    }

    final double keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final int seconds = overlay.duration.inMilliseconds ~/ 1000;

    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.md,
            AppSpace.lg,
            AppSpace.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('Text overlay', style: AppType.title17),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.onAccent,
                      backgroundColor: AppColors.accent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.lg,
                        vertical: AppSpace.sm,
                      ),
                      shape: const RoundedRectangleBorder(
                        borderRadius: AppRadius.smallAll,
                      ),
                    ),
                    child: const Text('Done'),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              TextField(
                controller: _controller,
                focusNode: _focus,
                autofocus: true,
                maxLength: 60,
                textInputAction: TextInputAction.done,
                style: AppType.body16,
                cursorColor: AppColors.accent,
                onSubmitted: (_) => _focus.unfocus(),
                onChanged: (String value) =>
                    _edit((TextOverlay o) => o.copyWith(text: value)),
                decoration: InputDecoration(
                  hintText: 'Type your text',
                  hintStyle: AppType.body16.copyWith(color: AppColors.muted),
                  counterStyle:
                      AppType.label12.copyWith(color: AppColors.muted),
                  filled: true,
                  fillColor: AppColors.surfaceRaised,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.md,
                    vertical: AppSpace.md,
                  ),
                  border: const OutlineInputBorder(
                    borderRadius: AppRadius.smallAll,
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.sm),
              _Label('COLOUR'),
              const SizedBox(height: AppSpace.xs),
              Wrap(
                spacing: AppSpace.xs,
                children: <Widget>[
                  for (final Color colour in _palette)
                    _Swatch(
                      colour: colour,
                      selected: overlay.color == colour.toARGB32(),
                      onTap: () => _edit(
                        (TextOverlay o) =>
                            o.copyWith(color: colour.toARGB32()),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              _Label('SIZE'),
              const SizedBox(height: AppSpace.xs),
              Wrap(
                spacing: AppSpace.xs,
                children: <Widget>[
                  for (final (String label, double ratio) in _sizes)
                    _Pill(
                      label: label,
                      selected: (overlay.sizeRatio - ratio).abs() < 0.001,
                      onTap: () => _edit(
                        (TextOverlay o) => o.copyWith(sizeRatio: ratio),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              _Label('ON SCREEN'),
              const SizedBox(height: AppSpace.xs),
              Wrap(
                spacing: AppSpace.xs,
                children: <Widget>[
                  for (final int length in _durations)
                    _Pill(
                      label: '${length}s',
                      selected: seconds == length,
                      onTap: () => _edit(
                        (TextOverlay o) => o.copyWith(
                          end: _endFor(o.start, length),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.open_with_rounded,
                    size: 16,
                    color: AppColors.muted,
                  ),
                  const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: Text(
                      'Drag the text on the video to place it.',
                      style: AppType.body14Muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              TextButton.icon(
                onPressed: () {
                  ref
                      .read(editorProjectProvider.notifier)
                      .removeOverlay(widget.overlayId);
                  Navigator.of(context).pop();
                },
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete this text'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.danger,
                  minimumSize: const Size(0, 44),
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerLeft,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: AppType.label12.copyWith(
          color: AppColors.muted,
          letterSpacing: 1.1,
        ),
      );
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.colour,
    required this.selected,
    required this.onTap,
  });

  final Color colour;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: 'Text colour',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: colour,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? AppColors.accent : AppColors.border,
                  width: selected ? 2.5 : 1,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          constraints: const BoxConstraints(minWidth: 52),
          height: 44,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.accent.withValues(alpha: 0.16)
                : AppColors.surfaceRaised,
            borderRadius: AppRadius.smallAll,
            border: Border.all(
              color: selected ? AppColors.accent : AppColors.border,
            ),
          ),
          child: Text(
            label,
            style: AppType.body14.copyWith(
              color: selected ? AppColors.accent : AppColors.text,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// Sticker picker: place bundled art at the playhead, then size or delete the
/// one that is selected.
class _StickerSheet extends ConsumerWidget {
  const _StickerSheet({
    required this.playhead,
    required this.projectLimit,
    required this.onPicked,
    required this.selectedStickerId,
  });

  final Duration playhead;
  final Duration projectLimit;
  final ValueChanged<StickerAsset> onPicked;
  final String? selectedStickerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final EditorProject? project = ref.watch(editorProjectProvider);
    final StickerOverlay? selected =
        selectedStickerId == null ? null : project?.stickerById(selectedStickerId!);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.md,
          AppSpace.lg,
          AppSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text('Stickers', style: AppType.title20),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                  tooltip: 'Close',
                ),
              ],
            ),
            Text(
              'Tap one to place it at the playhead '
              '(${_fmt(playhead)} of ${_fmt(projectLimit)}). It stays on screen '
              'for 3 s from there.',
              style: AppType.body14.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: AppSpace.md),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              children: <Widget>[
                for (final StickerAsset art in bundledStickers)
                  _StickerChip(
                    art: art,
                    onTap: () {
                      onPicked(art);
                      Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
            if (selected != null) ...<Widget>[
              const SizedBox(height: AppSpace.md),
              const Divider(color: AppColors.border, height: 1),
              const SizedBox(height: AppSpace.md),
              Text(
                'This ${_labelFor(selected.asset)} — drag it on the video, '
                'pinch to resize',
                style: AppType.body14.copyWith(color: AppColors.text),
              ),
              const SizedBox(height: AppSpace.sm),
              Row(
                children: <Widget>[
                  for (int i = 0; i < StickerOverlay.presetScales.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpace.sm),
                      child: _Pill(
                        label: const <String>['S', 'M', 'L'][i],
                        selected: (selected.scaleRatio -
                                    StickerOverlay.presetScales[i])
                                .abs() <
                            0.01,
                        onTap: () => ref
                            .read(editorProjectProvider.notifier)
                            .editSticker(
                              selected.id,
                              (StickerOverlay sticker) => sticker.scaledTo(
                                StickerOverlay.presetScales[i],
                              ),
                            ),
                      ),
                    ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => ref
                        .read(editorProjectProvider.notifier)
                        .removeSticker(selected.id),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Remove'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _labelFor(String asset) {
    for (final StickerAsset art in bundledStickers) {
      if (art.asset == asset) return art.label.toLowerCase();
    }
    return 'sticker';
  }

  static String _fmt(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _StickerChip extends StatelessWidget {
  const _StickerChip({required this.art, required this.onTap});

  final StickerAsset art;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Sticker ${art.label}',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 72,
          height: 72,
          padding: const EdgeInsets.all(AppSpace.sm),
          decoration: BoxDecoration(
            color: AppColors.surfaceRaised,
            borderRadius: AppRadius.smallAll,
            border: Border.all(color: AppColors.border),
          ),
          child: Image.asset(art.asset, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

/// Look picker: one cinematic LUT over the whole film, the strength the user
/// dialled in, and a real graded preview instead of a faked tint.
class _LookSheet extends ConsumerWidget {
  const _LookSheet({required this.onPreview});

  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final EditorProject? project = ref.watch(editorProjectProvider);
    final Look? look = project?.look;
    final LookPreset? picked = look?.preset;
    final EditorProjectNotifier editor =
        ref.read(editorProjectProvider.notifier);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.md,
          AppSpace.lg,
          AppSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(child: Text('Looks', style: AppType.title20)),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                  tooltip: 'Close',
                ),
              ],
            ),
            Text(
              'One grade over the finished film, under your text and stickers. '
              'Preview renders 3 s of the real LUT.',
              style: AppType.body14.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: AppSpace.md),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: bundledLooks.length + 1,
                separatorBuilder: (BuildContext context, int index) =>
                    const SizedBox(width: AppSpace.sm),
                itemBuilder: (BuildContext context, int index) {
                  if (index == 0) {
                    return _LookCard(
                      key: const ValueKey<String>('look_card_original'),
                      name: 'Original',
                      selected: look == null,
                      onTap: () => editor.setLook(null),
                    );
                  }
                  final LookPreset preset = bundledLooks[index - 1];
                  return _LookCard(
                    key: ValueKey<String>('look_card_${preset.id}'),
                    name: preset.name,
                    shadowTint: preset.shadowTint,
                    highlightTint: preset.highlightTint,
                    selected: picked?.id == preset.id,
                    onTap: () => editor.setLook(preset),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              picked == null
                  ? 'Original — the template grade only'
                  : '${picked.name} — ${picked.mood}',
              style: AppType.body14.copyWith(color: AppColors.text),
            ),
            const SizedBox(height: AppSpace.md),
            Row(
              children: <Widget>[
                Text('STRENGTH', style: AppType.label12),
                const Spacer(),
                Text(
                  look == null ? '—' : '${(look.intensity * 100).round()}%',
                  style: AppType.numeric13.copyWith(
                    color: look == null ? AppColors.muted : AppColors.accent,
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderThemeData(
                activeTrackColor: AppColors.accent,
                inactiveTrackColor: AppColors.border,
                thumbColor: AppColors.accent,
                disabledActiveTrackColor: AppColors.border,
                disabledInactiveTrackColor: AppColors.border,
                disabledThumbColor: AppColors.muted,
                overlayColor: AppColors.accent.withValues(alpha: 0.12),
                valueIndicatorColor: AppColors.surfaceRaised,
                valueIndicatorTextStyle: AppType.numeric13,
              ),
              child: Slider(
                value: look?.intensity ?? 0,
                divisions: 20,
                label: '${((look?.intensity ?? 0) * 100).round()}%',
                onChanged: picked == null ? null : editor.setLookIntensity,
                semanticFormatterCallback: (double value) =>
                    'Look strength ${(value * 100).round()} percent',
              ),
            ),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: picked == null ? null : onPreview,
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text('Preview 3 s'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.accent,
                    disabledForegroundColor: AppColors.muted,
                    side: BorderSide(
                      color: picked == null
                          ? AppColors.border
                          : AppColors.accent.withValues(alpha: 0.6),
                    ),
                  ),
                ),
                if (picked != null)
                  TextButton.icon(
                    onPressed: () => editor.setLook(null),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text('Remove look'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.muted,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One card in the look strip: a two-tone swatch read as the look's direction,
/// with the name under it.
class _LookCard extends StatelessWidget {
  const _LookCard({
    super.key,
    required this.name,
    required this.selected,
    required this.onTap,
    this.shadowTint,
    this.highlightTint,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;
  final int? shadowTint;
  final int? highlightTint;

  @override
  Widget build(BuildContext context) {
    final bool plain = shadowTint == null || highlightTint == null;
    return Semantics(
      button: true,
      selected: selected,
      label: '$name look',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 84,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                height: 56,
                width: 84,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: plain ? AppColors.surfaceRaised : null,
                  gradient: plain
                      ? null
                      : LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: <Color>[
                            Color(shadowTint!),
                            Color(highlightTint!),
                          ],
                        ),
                  borderRadius: AppRadius.smallAll,
                  border: Border.all(
                    color: selected ? AppColors.accent : AppColors.border,
                    width: selected ? 2 : 1,
                  ),
                ),
                child: plain
                    ? const Icon(
                        Icons.block_rounded,
                        size: 18,
                        color: AppColors.muted,
                      )
                    : null,
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.label12.copyWith(
                  color: selected ? AppColors.accent : AppColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Transition sheet for one gap: pick a type, set its length, or hand the same
/// type to every gap in the film.
class _TransitionSheet extends ConsumerWidget {
  const _TransitionSheet({required this.join});

  final int join;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final EditorProject? project = ref.watch(editorProjectProvider);
    if (project == null || join < 0 || join >= project.joinCount) {
      return const SizedBox.shrink();
    }

    final EditorProjectNotifier editor =
        ref.read(editorProjectProvider.notifier);
    final ClipTransition? override = project.transitionOverrideAt(join);
    final String type = project.transitionTypeAtJoin(join);
    final double effective =
        project.transitionAtJoin(join).inMicroseconds /
        Duration.microsecondsPerSecond;
    final double requested = override?.seconds ?? project.manifest.transition.duration;
    final double sliderValue =
        requested.clamp(minTransitionSeconds, maxTransitionSeconds).toDouble();
    final bool clamped = (requested - effective).abs() > 0.005;
    final String leftLabel = project.clips[join].label;
    final String rightLabel = project.clips[join + 1].label;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.md,
          AppSpace.lg,
          AppSpace.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text('Transition', style: AppType.title20),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                  tooltip: 'Close',
                ),
              ],
            ),
            Text(
              '$leftLabel → $rightLabel'
              '${override == null ? ' · template default' : ''}',
              style: AppType.body14.copyWith(color: AppColors.muted),
            ),
            const SizedBox(height: AppSpace.md),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: transitionPresets.length,
                separatorBuilder: (BuildContext context, int index) =>
                    const SizedBox(width: AppSpace.sm),
                itemBuilder: (BuildContext context, int index) {
                  final TransitionPreset preset = transitionPresets[index];
                  return _TransitionCard(
                    key: ValueKey<String>('transition_card_${preset.type}'),
                    preset: preset,
                    selected: preset.type == type,
                    onTap: () => editor.setTransition(join, type: preset.type),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              transitionPresetFor(type)?.blurb ?? '',
              style: AppType.body14.copyWith(color: AppColors.text),
            ),
            const SizedBox(height: AppSpace.md),
            Row(
              children: <Widget>[
                Text('DURATION', style: AppType.label12),
                const Spacer(),
                Text(
                  '${effective.toStringAsFixed(2)} s',
                  style: AppType.numeric13.copyWith(color: AppColors.accent),
                ),
              ],
            ),
            SliderTheme(
              data: SliderThemeData(
                activeTrackColor: AppColors.accent,
                inactiveTrackColor: AppColors.border,
                thumbColor: AppColors.accent,
                overlayColor: AppColors.accent.withValues(alpha: 0.12),
                valueIndicatorColor: AppColors.surfaceRaised,
                valueIndicatorTextStyle: AppType.numeric13,
              ),
              child: Slider(
                value: sliderValue,
                min: minTransitionSeconds,
                max: maxTransitionSeconds,
                divisions: 18,
                label: '${sliderValue.toStringAsFixed(2)} s',
                onChanged: (double value) =>
                    editor.setTransition(join, seconds: value),
                semanticFormatterCallback: (double value) =>
                    'Transition length ${value.toStringAsFixed(2)} seconds',
              ),
            ),
            if (clamped)
              Text(
                'The clips either side are short, so the render uses '
                '${effective.toStringAsFixed(2)} s.',
                style: AppType.label12.copyWith(color: AppColors.muted),
              ),
            Wrap(
              spacing: AppSpace.sm,
              runSpacing: AppSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                TextButton.icon(
                  onPressed: () => editor.setTransitionOnAllJoins(type),
                  icon: const Icon(Icons.done_all_rounded, size: 18),
                  label: const Text('Apply to all gaps'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accent,
                  ),
                ),
                if (override != null)
                  TextButton(
                    onPressed: () => editor.resetTransition(join),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.muted,
                    ),
                    child: const Text('Template default'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One transition card in the strip.
class _TransitionCard extends StatelessWidget {
  const _TransitionCard({
    super.key,
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final TransitionPreset preset;
  final bool selected;
  final VoidCallback onTap;

  static const Map<String, IconData> _icons = <String, IconData>{
    'blur_on': Icons.blur_on_rounded,
    'brightness_3': Icons.brightness_3_rounded,
    'swap_horiz': Icons.swap_horiz_rounded,
    'zoom_in': Icons.zoom_in_rounded,
    'camera': Icons.camera_rounded,
    'flare': Icons.flare_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${preset.name} transition',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 84,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                height: 56,
                width: 84,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.accent.withValues(alpha: 0.16)
                      : AppColors.surfaceRaised,
                  borderRadius: AppRadius.smallAll,
                  border: Border.all(
                    color: selected ? AppColors.accent : AppColors.border,
                    width: selected ? 2 : 1,
                  ),
                ),
                child: Icon(
                  _icons[preset.icon] ?? Icons.blur_on_rounded,
                  size: 22,
                  color: selected ? AppColors.accent : AppColors.muted,
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              Text(
                preset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.label12.copyWith(
                  color: selected ? AppColors.accent : AppColors.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
