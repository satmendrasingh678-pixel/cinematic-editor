import 'package:material_ui/material_ui.dart';

import '../../core/theme/theme.dart';

/// Web stand-in for [LocalVideoSurface].
///
/// Rendering and playback of local files are phone-only, so the web preview
/// build shows the poster and says so instead of failing to compile.
class LocalVideoSurface extends StatelessWidget {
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
  final Duration? seekTo;
  final BoxFit fit;
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) {
    return placeholder ??
        ColoredBox(
          color: AppColors.surface,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.movie_outlined, color: AppColors.muted),
                const SizedBox(height: 6),
                Text(
                  'Playback runs on a phone',
                  style: AppType.label12,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
  }
}
