import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/theme.dart';
import '../../../../core/video/ffmpeg_command_builder.dart';
import '../../../../core/video/video_render_service.dart';
import '../../../../domain/entities/editor_project.dart';

/// Modal sheet that runs the export and shows its progress.
///
/// The render starts as soon as the sheet opens: the user has already tapped
/// "Export", so making them tap again would be a second confirmation for the
/// same action. Cancelling stops FFmpeg and deletes nothing — a partial file is
/// never reported as a success.
class ExportSheet extends StatefulWidget {
  const ExportSheet({
    super.key,
    required this.project,
    required this.service,
  });

  final EditorProject project;
  final VideoRenderService service;

  @override
  State<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<ExportSheet> {
  RenderTask? _task;
  RenderProgress? _progress;
  String? _outputPath;
  String? _error;
  String? _log;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    // Leaving the sheet cancels an unfinished export; otherwise a 4K render
    // would keep the phone warm with no way to stop it.
    if (_outputPath == null && _error == null) _task?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    if (_started) return;
    _started = true;

    if (!widget.service.isSupported) {
      setState(() {
        _error = 'Exporting runs on an Android or iOS phone. '
            'This build cannot encode video.';
      });
      return;
    }

    setState(() {
      _error = null;
      _outputPath = null;
      _progress = null;
    });

    try {
      final String output = await widget.service.exportPath(
        'cineforge_${DateTime.now().millisecondsSinceEpoch}.mp4',
      );
      final RenderTask task = await widget.service.startExport(
        ExportRequest(
          project: widget.project,
          outputPath: output,
          encoder: widget.service.hardwareEncoder,
        ),
        onProgress: (RenderProgress p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      _task = task;
      final String path = await task.done;
      if (!mounted) return;
      setState(() => _outputPath = path);
    } on RenderCancelled {
      // Dismissed by the user; nothing to report.
    } on RenderException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _log = error.log;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Export failed: $error');
    }
  }

  Future<void> _cancel() async {
    await _task?.cancel();
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final ExportSettings export = widget.project.export;
    final RenderProgress? progress = _progress;
    final bool done = _outputPath != null;

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpace.xl,
        right: AppSpace.xl,
        top: AppSpace.xl,
        bottom: AppSpace.xl + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  done ? 'Exported' : 'Exporting your film',
                  style: AppType.title20,
                ),
              ),
              Text(
                '${export.width}×${export.height} · ${export.fps}fps',
                style: AppType.numeric13,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),

          if (done) ...<Widget>[
            Row(
              children: <Widget>[
                const Icon(Icons.check_circle_rounded,
                    color: AppColors.success, size: 22),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    'Saved to ${_outputPath!}',
                    style: AppType.body14,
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
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppRadius.smallAll,
                  ),
                ),
                child: Text('Done', style: AppType.title17),
              ),
            ),
          ] else if (_error != null) ...<Widget>[
            Text(_error!, style: AppType.body14.copyWith(color: AppColors.danger)),
            if (_log != null && _log!.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpace.sm),
              Container(
                constraints: const BoxConstraints(maxHeight: 120),
                padding: const EdgeInsets.all(AppSpace.sm),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: AppRadius.smallAll,
                ),
                child: SingleChildScrollView(
                  child: Text(
                    _log!.trim().split('\n').take(6).join('\n'),
                    style: AppType.numeric11Muted,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpace.lg),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      _started = false;
                      _start();
                    },
                    child: const Text('Try again'),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ] else ...<Widget>[
            ClipRRect(
              borderRadius: AppRadius.smallAll,
              child: LinearProgressIndicator(
                value: progress?.fraction == 0 ? null : progress?.fraction,
                minHeight: 4,
                backgroundColor: AppColors.border,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    _phaseLabel(progress),
                    style: AppType.body14Muted,
                  ),
                ),
                Text(
                  progress == null ? '0%' : '${progress.percent}%',
                  style: AppType.numeric13,
                ),
              ],
            ),
            const SizedBox(height: AppSpace.lg),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _cancel,
                child: Text(
                  'Cancel',
                  style: AppType.body14.copyWith(color: AppColors.muted),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _phaseLabel(RenderProgress? progress) {
    if (progress == null) return 'Preparing clips';
    switch (progress.phase) {
      case RenderPhase.preparing:
        return 'Preparing clips';
      case RenderPhase.rendering:
        final String elapsed = _short(progress.consumed);
        final String total = _short(progress.total);
        return 'Grading and encoding · $elapsed / $total';
      case RenderPhase.finalizing:
        return progress.message.isEmpty ? 'Finalising' : progress.message;
    }
  }

  static String _short(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
