import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/theme.dart';
import '../../../core/video/ffmpeg_command_builder.dart';
import '../../../core/video/video_render_service.dart';
import '../../../domain/entities/editor_project.dart';
import '../../../domain/entities/template.dart';
import '../../../domain/entities/template_manifest.dart';
import '../../../domain/entities/timeline_clip.dart';
import '../../providers/editor_providers.dart';
import '../../widgets/video_surface.dart';
import 'widgets/export_sheet.dart';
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
  String? _monitorOverride;
  RenderTask? _previewTask;
  bool _preparingPreview = false;
  final ImagePicker _picker = ImagePicker();
  bool _addingClips = false;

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
        'editor_preview_${project.clips.length}_${project.duration.inSeconds}',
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
              onTitle: _titleDialog,
              onMusic: () {
                _editor.toggleMusic();
                final EditorProject? p = ref.read(editorProjectProvider);
                _toast(p?.musicEnabled == true ? 'Music on' : 'Music off');
              },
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
  });

  final EditorProject project;
  final Duration playhead;
  final String? overridePath;

  @override
  Widget build(BuildContext context) {
    final (int index, Duration offset)? hit = project.locate(playhead);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: AppRadius.largeAll,
          child: ColoredBox(
            color: AppColors.surface,
            child: overridePath != null
                ? LocalVideoSurface(
                    path: overridePath!,
                    loop: true,
                    muted: true,
                    fit: BoxFit.cover,
                  )
                : hit == null
                    ? Center(
                        child: Text('No clip here', style: AppType.body14Muted),
                      )
                    : LocalVideoSurface(
                        // The source file, not the proxy: the monitor is the
                        // only place the user judges the real grade.
                        path: project.clips[hit.$1].sourcePath,
                        seekTo:
                            project.clips[hit.$1].sourceTimeFor(hit.$2),
                        autoplay: false,
                        muted: false,
                        fit: BoxFit.cover,
                      ),
          ),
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
    required this.onZoom,
  });

  final EditorProject project;
  final Duration playhead;
  final double pixelsPerSecond;
  final String? selectedClipId;
  final double width;
  final ValueChanged<double> onSeek;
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
                onTapDown: (TapDownDetails d) => onSeek(d.localPosition.dx),
                onHorizontalDragUpdate: (DragUpdateDetails d) =>
                    onSeek(d.localPosition.dx),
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
    required this.onTitle,
    required this.onMusic,
    required this.onExport,
  });

  final EditorProject project;
  final VoidCallback onAdd;
  final VoidCallback onSplit;
  final VoidCallback onSpeed;
  final VoidCallback onRotate;
  final VoidCallback onTrim;
  final VoidCallback onDelete;
  final VoidCallback onTitle;
  final VoidCallback onMusic;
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
                  _Tool(icon: Icons.content_cut_rounded, label: 'Split', onTap: onSplit),
                  _Tool(icon: Icons.speed_rounded, label: 'Speed', onTap: onSpeed),
                  _Tool(icon: Icons.rotate_right_rounded, label: 'Rotate', onTap: onRotate),
                  _Tool(icon: Icons.tune_rounded, label: 'Trim', onTap: onTrim),
                  _Tool(icon: Icons.delete_outline_rounded, label: 'Delete', onTap: onDelete),
                  _Tool(icon: Icons.title_rounded, label: 'Title', onTap: onTitle),
                  _Tool(
                    icon: project.musicEnabled
                        ? Icons.music_note_rounded
                        : Icons.music_off_rounded,
                    label: 'Music',
                    onTap: onMusic,
                    active: project.musicEnabled,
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
