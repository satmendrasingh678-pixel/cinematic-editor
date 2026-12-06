import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/theme.dart';
import '../../../../domain/entities/audio_track.dart';
import '../../../../domain/entities/editor_project.dart';
import '../../../../domain/entities/template_manifest.dart';
import '../../../../domain/entities/timeline_clip.dart';

/// Paints the multi-layer timeline.
///
/// Deliberately a `CustomPainter`, not a stack of widgets: a 30-clip timeline
/// with a filmstrip, ruler ticks and a playhead is one draw call per layer
/// here, while the widget equivalent would be hundreds of layout passes and
/// would drop frames while the user pinches to zoom.
///
/// Layout: the ruler on top, then V1 (clips), A1 (audio) and T1 (titles) lanes.
/// All horizontal positions are `time * pixelsPerSecond`, so zooming is a
/// single number change.
class TimelinePainter extends CustomPainter {
  TimelinePainter({
    required this.project,
    required this.pixelsPerSecond,
    required this.playhead,
    this.selectedClipId,
    this.rulerHeight = 22,
    this.laneGap = 6,
  });

  final EditorProject project;
  final double pixelsPerSecond;

  /// Position of the playhead inside the project, in timeline time.
  final Duration playhead;

  final String? selectedClipId;
  final double rulerHeight;
  final double laneGap;

  static const double videoLaneHeight = 74;
  static const double audioLaneHeight = 34;
  static const double titleLaneHeight = 26;

  /// Total height the painter needs; the screen sizes its canvas from this.
  static double heightFor({double gap = 6}) =>
      22 + videoLaneHeight + gap + audioLaneHeight + gap + titleLaneHeight + 8;

  double get _videoLaneTop => rulerHeight;
  double get _audioLaneTop => _videoLaneTop + videoLaneHeight + laneGap;
  double get _titleLaneTop => _audioLaneTop + audioLaneHeight + laneGap;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()..isAntiAlias = true;

    _paintRuler(canvas, size, paint);
    _paintLaneBackground(canvas, size, paint);

    final double totalSeconds = project.durationSeconds;
    if (project.clips.isEmpty) {
      _paintEmptyHint(canvas, size);
      return;
    }

    _paintClips(canvas, size, paint);
    _paintSfxMarkers(canvas, paint);
    _paintTitleLane(canvas, size, paint, totalSeconds);
    _paintPlayhead(canvas, size, paint);
  }

  // ---------------------------------------------------------------------------
  // Layers
  // ---------------------------------------------------------------------------

  void _paintRuler(Canvas canvas, Size size, Paint paint) {
    paint.color = AppColors.surface;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, rulerHeight),
      paint,
    );

    // Pick a tick spacing that stays readable at any zoom: at least 40 px
    // between labels.
    final List<int> steps = <int>[1, 2, 5, 10, 15, 30, 60];
    final int step = steps.firstWhere(
      (int s) => s * pixelsPerSecond >= 40,
      orElse: () => steps.last,
    );

    final TextPainter label = TextPainter(
      textDirection: ui.TextDirection.ltr,
    );
    final double lastSecond = math.max(
      project.durationSeconds,
      size.width / pixelsPerSecond,
    );
    for (int second = 0; second <= lastSecond.ceil(); second += step) {
      final double x = second * pixelsPerSecond;
      if (x > size.width) break;

      paint.color = AppColors.border;
      canvas.drawRect(Rect.fromLTWH(x, rulerHeight - 6, 1, 6), paint);

      label.text = TextSpan(
        text: _timecode(Duration(seconds: second)),
        style: AppType.numeric11Muted,
      );
      label.layout();
      label.paint(canvas, Offset(x + 3, 3));
    }
  }

  void _paintLaneBackground(Canvas canvas, Size size, Paint paint) {
    void lane(String name, double top, double height) {
      paint.color = AppColors.surface.withValues(alpha: 0.55);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, size.width, height),
          const Radius.circular(6),
        ),
        paint,
      );
      final TextPainter tag = TextPainter(
        text: TextSpan(text: name, style: AppType.numeric11Muted),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tag.paint(canvas, Offset(4, top + 4));
    }

    lane('V1', _videoLaneTop, videoLaneHeight);
    lane('A1', _audioLaneTop, audioLaneHeight);
    lane('T1', _titleLaneTop, titleLaneHeight);
  }

  void _paintClips(Canvas canvas, Size size, Paint paint) {
    final double top = _videoLaneTop;
    const double height = videoLaneHeight;

    for (int i = 0; i < project.clips.length; i++) {
      final TimelineClip clip = project.clips[i];
      final double start = project.clipStartAt(i).inMilliseconds / 1000;
      final double left = start * pixelsPerSecond;
      final double width = math.max(2, clip.seconds * pixelsPerSecond);
      final RRect rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top + 2, width, height - 4),
        const Radius.circular(6),
      );

      final bool selected = clip.id == selectedClipId;
      // Clip blocks alternate between two surfaces so a cut is visible even
      // when two clips are the same colour.
      paint.color = selected
          ? AppColors.accent.withValues(alpha: 0.28)
          : (i.isEven ? AppColors.surfaceRaised : AppColors.surface);
      canvas.drawRRect(rect, paint);

      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = selected ? 2 : 1
        ..color = selected ? AppColors.accent : AppColors.border;
      canvas.drawRRect(rect, paint);
      paint.style = PaintingStyle.fill;

      // Filmstrip: evenly spaced ticks. Real thumbnails would need N decoded
      // frames; the strip communicates "video" without pretending to show them.
      if (width > 36) {
        paint.color = AppColors.bg.withValues(alpha: 0.35);
        final int frames = (width / 26).floor();
        for (int f = 1; f < frames; f++) {
          final double x = left + f * 26;
          canvas.drawRect(
            Rect.fromLTWH(x, top + 6, 1, height - 12),
            paint,
          );
        }
      }

      if (width > 42) {
        final TextPainter name = TextPainter(
          text: TextSpan(
            text: clip.label.isEmpty ? 'Clip ${i + 1}' : clip.label,
            style: AppType.label12.copyWith(
              color: AppColors.text,
              letterSpacing: 0,
            ),
          ),
          maxLines: 1,
          ellipsis: '…',
          textDirection: ui.TextDirection.ltr,
        )..layout(maxWidth: width - 12);
        name.paint(canvas, Offset(left + 6, top + 6));

        final List<String> badges = <String>[
          if (clip.isRetimed) '${clip.speed}x',
          if (clip.isRotated) '${clip.rotationQuarterTurns * 90}°',
        ];
        if (badges.isNotEmpty && width > 60) {
          final TextPainter badge = TextPainter(
            text: TextSpan(
              text: badges.join(' · '),
              style: AppType.numeric11Muted,
            ),
            textDirection: ui.TextDirection.ltr,
          )..layout(maxWidth: width - 12);
          badge.paint(canvas, Offset(left + 6, top + height - 20));
        }
      }
    }

    // Transition markers sit on the join, halfway through the overlap, so a tap
    // there lands on this gap and opens its own sheet.
    for (int i = 0; i < project.joinCount; i++) {
      final double at = project.joinCenterAt(i).inMicroseconds /
          Duration.microsecondsPerSecond;
      final double x = at * pixelsPerSecond;
      final double y = _audioLaneTop - laneGap / 2;
      final bool custom = project.transitionOverrideAt(i) != null;
      paint.color = custom
          ? AppColors.accent
          : AppColors.accent.withValues(alpha: 0.55);
      final double r = custom ? 5 : 4;
      final Path diamond = Path()
        ..moveTo(x, y - r)
        ..lineTo(x + r, y)
        ..lineTo(x, y + r)
        ..lineTo(x - r, y)
        ..close();
      canvas.drawPath(diamond, paint);
      if (custom) {
        // A ring marks a gap the user has given its own transition, so the
        // timeline says where the overrides are without opening anything.
        paint
          ..color = AppColors.accent.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
        canvas.drawCircle(Offset(x, y), 8, paint);
        paint.style = PaintingStyle.fill;
      }
    }

    // Audio lane, bottom-up: the clips' own sound, the template bed, then every
    // layer the user added. Heights are fixed so A1 stays the same lane, and a
    // bar's alpha carries its level — the sheet is where levels are named.
    final double laneBottom = _audioLaneTop + audioLaneHeight - 4;
    double y = _audioLaneTop + 4;

    void bar(double startSeconds, double seconds, double height, Color color) {
      final double x = startSeconds * pixelsPerSecond;
      final double w = (seconds * pixelsPerSecond).clamp(2, double.infinity);
      if (x > size.width) return;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, math.min(w, size.width - x), height),
          const Radius.circular(2),
        ),
        paint..color = color,
      );
    }

    // Original sound: a muted film still draws an outline, so "silent" reads as
    // a choice rather than as missing audio.
    if (project.clips.isNotEmpty) {
      final double average = project.clips
              .map((TimelineClip clip) => clip.volume)
              .reduce((double a, double b) => a + b) /
          project.clips.length;
      paint
        ..style = project.hasOriginalSound
            ? PaintingStyle.fill
            : PaintingStyle.stroke
        ..strokeWidth = 1;
      bar(
        0,
        project.durationSeconds,
        6,
        project.hasOriginalSound
            ? AppColors.success
                .withValues(alpha: (0.12 + 0.23 * (average / 2)).clamp(0.12, 0.35))
            : AppColors.border,
      );
      paint.style = PaintingStyle.fill;
    }
    y += 8;

    if (project.musicEnabled && project.manifest.music != null) {
      bar(0, project.durationSeconds, 4,
          AppColors.accent.withValues(alpha: 0.22));
    }
    y += 6;

    for (final AudioTrack track in project.audioTracks) {
      if (y + 4 > laneBottom) break;
      final Duration length = track.lengthWithin(project.duration);
      if (length <= Duration.zero) continue;
      final Color tone = switch (track.kind) {
        AudioTrackKind.music => AppColors.accent,
        AudioTrackKind.voiceover => AppColors.success,
        AudioTrackKind.sfx => AppColors.text,
      };
      bar(
        track.start.inMilliseconds / 1000,
        length.inMilliseconds / 1000,
        4,
        tone.withValues(alpha: track.isMuted ? 0.15 : 0.6),
      );
      y += 6;
    }

  }

  /// Sound-effect cues as small diamonds on the audio lane.
  void _paintSfxMarkers(Canvas canvas, Paint paint) {
    paint.color = AppColors.accent;
    for (final SfxCue cue in project.manifest.sfx) {
      final int atClip = cue.atClip - 1;
      if (atClip < 0 || atClip >= project.clips.length) continue;
      // clipStartAt already includes every transition overlap, so the marker
      // lands exactly where the renderer places the effect.
      final double at = project.clipStartAt(atClip).inMilliseconds / 1000 +
          cue.offsetSeconds;
      final double x = at * pixelsPerSecond;
      final double y = _audioLaneTop + audioLaneHeight / 2;
      final Path diamond = Path()
        ..moveTo(x, y - 3)
        ..lineTo(x + 3, y)
        ..lineTo(x, y + 3)
        ..lineTo(x - 3, y)
        ..close();
      canvas.drawPath(diamond, paint);
    }
  }

  void _paintTitleLane(
    Canvas canvas,
    Size size,
    Paint paint,
    double totalSeconds,
  ) {
    if (project.titleText.trim().isEmpty) return;
    final double width =
        math.min(size.width, totalSeconds * pixelsPerSecond);
    paint.color = AppColors.accent.withValues(alpha: 0.16);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          0,
          _titleLaneTop + 4,
          width,
          titleLaneHeight - 8,
        ),
        const Radius.circular(4),
      ),
      paint,
    );
    final TextPainter text = TextPainter(
      text: TextSpan(
        text: project.titleText,
        style: AppType.label12.copyWith(color: AppColors.accent),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: math.max(10, width - 10));
    text.paint(canvas, Offset(5, _titleLaneTop + 6));
  }

  void _paintPlayhead(Canvas canvas, Size size, Paint paint) {
    final double x = playhead.inMilliseconds / 1000 * pixelsPerSecond;
    paint.color = AppColors.accent;
    canvas.drawRect(Rect.fromLTWH(x - 0.75, 0, 1.5, size.height), paint);

    final Path handle = Path()
      ..moveTo(x - 6, 0)
      ..lineTo(x + 6, 0)
      ..lineTo(x, 8)
      ..close();
    canvas.drawPath(handle, paint);
  }

  void _paintEmptyHint(Canvas canvas, Size size) {
    final TextPainter hint = TextPainter(
      text: TextSpan(
        text: 'Add clips from the gallery to start the timeline',
        style: AppType.body14Muted,
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout(maxWidth: size.width - 24);
    hint.paint(canvas, Offset(12, _videoLaneTop + videoLaneHeight / 2 - 9));
  }

  static String _timecode(Duration d) {
    final int minutes = d.inMinutes;
    final int seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  bool shouldRepaint(covariant TimelinePainter old) {
    return old.project != project ||
        old.pixelsPerSecond != pixelsPerSecond ||
        old.playhead != playhead ||
        old.selectedClipId != selectedClipId;
  }
}
