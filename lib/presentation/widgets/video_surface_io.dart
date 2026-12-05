import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/theme.dart';

/// Plays a local video file.
///
/// Used for two things: the 3-second silent template preview (muted + looping)
/// and the editor monitor, which seeks to the playhead inside the clip under
/// it. Keeping it behind a conditional export means the web preview build,
/// where there is no file system, still compiles.
class LocalVideoSurface extends StatefulWidget {
  const LocalVideoSurface({
    super.key,
    required this.path,
    this.loop = false,
    this.muted = true,
    this.autoplay = true,
    this.seekTo,
    this.fit = BoxFit.cover,
    this.placeholder,
  });

  final String path;
  final bool loop;
  final bool muted;
  final bool autoplay;

  /// Source position to show. Changing it seeks the existing player instead of
  /// rebuilding it, which is what makes scrubbing smooth.
  final Duration? seekTo;

  final BoxFit fit;
  final Widget? placeholder;

  @override
  State<LocalVideoSurface> createState() => _LocalVideoSurfaceState();
}

class _LocalVideoSurfaceState extends State<LocalVideoSurface> {
  VideoPlayerController? _controller;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(LocalVideoSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _open();
      return;
    }
    final Duration? target = widget.seekTo;
    final VideoPlayerController? controller = _controller;
    if (_ready && controller != null && target != null) {
      // Only seek when the user actually moved the playhead: a seek costs a
      // decoder flush on device.
      final Duration current = controller.value.position;
      if ((current - target).inMilliseconds.abs() > 120) {
        controller.seekTo(target);
      }
    }
  }

  Future<void> _open() async {
    final VideoPlayerController? previous = _controller;
    _controller = null;
    _ready = false;
    _error = null;
    if (mounted) setState(() {});

    await previous?.dispose();

    final VideoPlayerController controller =
        VideoPlayerController.file(File(widget.path));
    try {
      await controller.initialize();
      await controller.setLooping(widget.loop);
      await controller.setVolume(widget.muted ? 0 : 1);
      final Duration? target = widget.seekTo;
      if (target != null) await controller.seekTo(target);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _ready = true;
      });
      if (widget.autoplay) await controller.play();
    } catch (error) {
      await controller.dispose();
      if (!mounted) return;
      setState(() => _error = '$error');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final VideoPlayerController? controller = _controller;
    if (_error != null || controller == null || !_ready) {
      return widget.placeholder ??
          ColoredBox(
            color: AppColors.surface,
            child: Center(
              child: _error == null
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.accent,
                      ),
                    )
                  : const Icon(Icons.videocam_off, color: AppColors.muted),
            ),
          );
    }

    final double aspect = controller.value.aspectRatio == 0
        ? 16 / 9
        : controller.value.aspectRatio;

    return FittedBox(
      fit: widget.fit,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: aspect * 1000,
        height: 1000,
        child: VideoPlayer(controller),
      ),
    );
  }
}
