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
import '../../widgets/template_card.dart';
import '../../widgets/video_surface.dart';
import '../editor/timeline_editor_screen.dart';

/// Template preview: pick clips from the gallery and see them in the template's
/// look within a 3-second silent preview, before committing to an edit.
///
/// The preview is produced by the *same* filtergraph as the final export
/// (FfmpegCommandBuilder.buildPreview), so what the user approves here is what
/// the export renders — only smaller and without sound.
class TemplatePreviewScreen extends ConsumerStatefulWidget {
  const TemplatePreviewScreen({super.key, required this.templateId});

  final String templateId;

  @override
  ConsumerState<TemplatePreviewScreen> createState() =>
      _TemplatePreviewScreenState();
}

class _TemplatePreviewScreenState
    extends ConsumerState<TemplatePreviewScreen> {
  final ImagePicker _picker = ImagePicker();

  final List<TimelineClip> _clips = <TimelineClip>[];
  RenderTask? _task;
  RenderProgress? _progress;
  String? _previewPath;
  String? _error;
  bool _picking = false;

  /// Placeholder length when FFprobe cannot read a file. Long enough to trim,
  /// short enough that a broken file does not create a 20-minute timeline.
  static const Duration _unknownLength = Duration(seconds: 8);

  @override
  void dispose() {
    _task?.cancel();
    super.dispose();
  }

  VideoRenderService get _service => ref.read(videoRenderServiceProvider);

  Future<void> _pick(Template template, TemplateManifest manifest) async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _error = null;
    });

    try {
      final List<XFile> files = await _picker.pickMultiVideo(
        limit: manifest.clips.max,
      );
      if (files.isEmpty || !mounted) return;

      final List<TimelineClip> picked = <TimelineClip>[];
      for (final XFile file in files.take(manifest.clips.max)) {
        final Duration? length = await _service.durationOf(file.path);
        picked.add(
          TimelineClip(
            id: 'import_${DateTime.now().microsecondsSinceEpoch}_${picked.length}',
            sourcePath: file.path,
            sourceStart: Duration.zero,
            sourceEnd: length ?? _unknownLength,
            label: 'Clip ${picked.length + 1}',
          ),
        );
      }
      if (!mounted) return;
      setState(() {
        _clips
          ..clear()
          ..addAll(picked);
        _previewPath = null;
      });
      await _renderPreview(template, manifest);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not read the selected clips: $error');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _renderPreview(
    Template template,
    TemplateManifest manifest,
  ) async {
    if (_clips.isEmpty) return;
    if (!_service.isSupported) {
      setState(() => _error = 'Preview rendering runs on a phone.');
      return;
    }

    await _task?.cancel();

    final EditorProject project = EditorProject(
      id: 'preview',
      template: template,
      manifest: manifest,
      clips: List<TimelineClip>.unmodifiable(_clips),
      // Preview always renders at the template's own grade; the export button
      // decides the final resolution.
      export: ExportSettings.fromPreset(manifest.export),
    );

    final String output = await _service.cacheFile(
      'preview_${template.slug}_v${manifest.version}_${_clips.length}',
      '.mp4',
    );

    setState(() {
      _progress = null;
      _error = null;
    });

    final RenderTask task = await _service.startPreview(
      PreviewRequest(project: project, outputPath: output),
      // The preview is short; a progress bar would flicker. Only failures use
      // the callback, so the spinner stays calm.
      onProgress: (RenderProgress p) {
        if (mounted) setState(() => _progress = p);
      },
    );
    _task = task;

    try {
      final String path = await task.done;
      if (!mounted) return;
      setState(() => _previewPath = path);
    } on RenderCancelled {
      // A newer pick replaced this render; nothing to show.
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Preview failed: $error');
    }
  }

  void _openEditor(Template template, TemplateManifest manifest) {
    context.push(
      '/editor',
      extra: EditorLaunch(
        template: template,
        manifest: manifest,
        clips: List<TimelineClip>.unmodifiable(_clips),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<Template?> template =
        ref.watch(templateByIdProvider(widget.templateId));

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: template.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.accent),
          ),
          error: (Object error, StackTrace stack) => _CenteredMessage(
            title: 'Could not load this template',
            body: '$error',
            onRetry: () =>
                ref.invalidate(templateByIdProvider(widget.templateId)),
          ),
          data: (Template? value) {
            if (value == null) {
              return const _CenteredMessage(
                title: 'Template not found',
                body: 'It may have been unpublished. Go back and pick another.',
              );
            }
            final AsyncValue<TemplateManifest> manifest =
                ref.watch(templateManifestProvider(value));
            return manifest.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppColors.accent),
              ),
              error: (Object error, StackTrace stack) => _CenteredMessage(
                title: 'Template recipe unavailable',
                body: '$error',
                onRetry: () =>
                    ref.invalidate(templateManifestProvider(value)),
              ),
              data: (TemplateManifest recipe) =>
                  _Content(
                template: value,
                manifest: recipe,
                clips: _clips,
                previewPath: _previewPath,
                progress: _progress,
                error: _error,
                busy: _picking,
                onPick: () => _pick(value, recipe),
                onPreview: () => _renderPreview(value, recipe),
                onEdit: () => _openEditor(value, recipe),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({
    required this.template,
    required this.manifest,
    required this.clips,
    required this.previewPath,
    required this.progress,
    required this.error,
    required this.busy,
    required this.onPick,
    required this.onPreview,
    required this.onEdit,
  });

  final Template template;
  final TemplateManifest manifest;
  final List<TimelineClip> clips;
  final String? previewPath;
  final RenderProgress? progress;
  final String? error;
  final bool busy;
  final VoidCallback onPick;
  final VoidCallback onPreview;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final bool canEdit = clips.isNotEmpty;
    final bool belowMinimum = clips.length < manifest.clips.min;

    return Column(
      children: <Widget>[
        _TopBar(title: template.name),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.sm,
              AppSpace.lg,
              AppSpace.xxl,
            ),
            children: <Widget>[
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: AppRadius.largeAll,
                  child: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      if (previewPath != null)
                        LocalVideoSurface(
                          path: previewPath!,
                          // The brief: a 3-second silent loop.
                          loop: true,
                          muted: true,
                          fit: BoxFit.cover,
                        )
                      else
                        _Poster(template: template),
                      if (previewPath == null)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppSpace.md),
                            color: AppColors.bg.withValues(alpha: 0.55),
                            child: Text(
                              clips.isEmpty
                                  ? 'Choose 3–5 clips to see this look'
                                  : 'Rendering the ${clips.length}-clip preview…',
                              style: AppType.body14,
                            ),
                          ),
                        ),
                      if (previewPath != null)
                        Positioned(
                          right: AppSpace.md,
                          top: AppSpace.md,
                          child: _Pill(
                            label: '3s · silent',
                            icon: Icons.volume_off_rounded,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              Text(template.description, style: AppType.body16),
              const SizedBox(height: AppSpace.md),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: <Widget>[
                  _Chip(label: template.category.label),
                  _Chip(label: '${manifest.transition.type} cut'),
                  _Chip(label: '${manifest.clips.min}–${manifest.clips.max} clips'),
                  _Chip(label: '${manifest.export.height}p'),
                  if (manifest.grade.lutPath != null) const _Chip(label: 'LUT graded'),
                ],
              ),
              if (error != null) ...<Widget>[
                const SizedBox(height: AppSpace.md),
                _ErrorNote(message: error!, onRetry: onPreview),
              ],
              if (progress != null &&
                  progress!.phase == RenderPhase.rendering &&
                  previewPath == null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.md),
                  child: LinearProgressIndicator(
                    value: progress!.fraction == 0 ? null : progress!.fraction,
                    minHeight: 3,
                    backgroundColor: AppColors.border,
                    color: AppColors.accent,
                  ),
                ),
              const SizedBox(height: AppSpace.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: busy ? null : onPick,
                      icon: busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.accent,
                              ),
                            )
                          : const Icon(Icons.video_library_outlined, size: 18),
                      label: Text(
                        clips.isEmpty
                            ? 'Choose clips'
                            : 'Change clips (${clips.length})',
                        style: AppType.title17.copyWith(fontSize: 15),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.text,
                        side: const BorderSide(color: AppColors.border),
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.md,
                        ),
                        shape: const RoundedRectangleBorder(
                          borderRadius: AppRadius.smallAll,
                        ),
                      ),
                    ),
                  ),
                  if (clips.isNotEmpty) ...<Widget>[
                    const SizedBox(width: AppSpace.md),
                    IconButton(
                      tooltip: 'Replay preview',
                      onPressed: onPreview,
                      icon: const Icon(Icons.replay_rounded),
                      color: AppColors.accent,
                    ),
                  ],
                ],
              ),
              if (belowMinimum && clips.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: Text(
                    'A ${manifest.clips.min}-clip minimum keeps the '
                    '${manifest.transition.type} cut on the beat.',
                    style: AppType.body14Muted,
                  ),
                ),
              const SizedBox(height: AppSpace.xl),
              FilledButton(
                onPressed: canEdit ? onEdit : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.onAccent,
                  disabledBackgroundColor: AppColors.surfaceRaised,
                  disabledForegroundColor: AppColors.muted,
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppRadius.smallAll,
                  ),
                ),
                child: Text('Edit on the timeline', style: AppType.title17),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.template});

  final Template template;

  @override
  Widget build(BuildContext context) {
    final Color hue = TemplateCard.hueFor(template.category);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[hue, Color.lerp(hue, AppColors.bg, 0.7)!],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.play_circle_outline,
          size: 44,
          color: AppColors.text.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.lg, 0),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Back',
            onPressed: () => context.pop(),
            icon: const Icon(Icons.arrow_back_rounded),
            color: AppColors.text,
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.title20,
            ),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.smallAll,
        border: Border.all(color: AppColors.border),
      ),
      child: Text(label, style: AppType.label12),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.bg.withValues(alpha: 0.7),
        borderRadius: AppRadius.smallAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: AppColors.text),
          const SizedBox(width: 4),
          Text(label, style: AppType.numeric11Muted.copyWith(
            color: AppColors.text,
          )),
        ],
      ),
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.smallAll,
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(message, style: AppType.body14),
          const SizedBox(height: AppSpace.sm),
          TextButton(
            onPressed: onRetry,
            child: Text(
              'Try again',
              style: AppType.body14.copyWith(color: AppColors.accent),
            ),
          ),
        ],
      ),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({
    required this.title,
    required this.body,
    this.onRetry,
  });

  final String title;
  final String body;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title, style: AppType.title20, textAlign: TextAlign.center),
            const SizedBox(height: AppSpace.sm),
            Text(body, style: AppType.body14Muted, textAlign: TextAlign.center),
            if (onRetry != null) ...<Widget>[
              const SizedBox(height: AppSpace.lg),
              OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }
}
