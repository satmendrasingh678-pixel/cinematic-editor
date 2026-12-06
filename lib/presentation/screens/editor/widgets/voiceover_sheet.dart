import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/platform/voice_recorder.dart';
import '../../../../core/theme/theme.dart';
import '../../../providers/editor_providers.dart';

/// Captures a take from the phone's microphone and hands back the file.
///
/// Opens straight into recording because the user has already pressed Record;
/// the sheet owns permission, the timer and the take's fate, and the screen
/// turns a finished file into an [AudioTrack] at the playhead. Dismissing while
/// it records cancels and deletes the take rather than leaving orphan files.
class VoiceoverSheet extends ConsumerStatefulWidget {
  const VoiceoverSheet({
    super.key,
    required this.playhead,
    required this.onRecorded,
  });

  /// Where the take will start on the timeline.
  final Duration playhead;

  /// Called with the file and how long it ran. Awaited before the sheet closes,
  /// so the caller can probe the file and add the layer in one step.
  final Future<void> Function(String path, Duration elapsed) onRecorded;

  @override
  ConsumerState<VoiceoverSheet> createState() => _VoiceoverSheetState();
}

enum _Stage { starting, recording, denied, failed, saving }

class _VoiceoverSheetState extends ConsumerState<VoiceoverSheet> {
  final Stopwatch _watch = Stopwatch();
  Timer? _ticker;
  _Stage _stage = _Stage.starting;
  Duration _elapsed = Duration.zero;
  String? _error;

  /// Captured once: `ref` cannot be used from [dispose], and cancelling a take
  /// on dismissal is exactly what dispose has to do.
  late final VoiceRecorder _recorder = ref.read(voiceRecorderProvider);

  @override
  void initState() {
    super.initState();
    _begin();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    if (_stage == _Stage.recording || _stage == _Stage.starting) {
      // The sheet was dismissed mid-take: stop and delete it, no orphan files.
      _recorder.cancel();
    }
    super.dispose();
  }

  Future<void> _begin() async {
    final VoiceRecorder recorder = _recorder;
    try {
      final bool allowed = await recorder.hasPermission();
      if (!mounted) return;
      if (!allowed) {
        setState(() => _stage = _Stage.denied);
        return;
      }
      await recorder.start();
      if (!mounted) return;
      _watch
        ..reset()
        ..start();
      _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (mounted) setState(() => _elapsed = _watch.elapsed);
      });
      setState(() {
        _elapsed = Duration.zero;
        _stage = _Stage.recording;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = '$error';
      });
    }
  }

  Future<void> _stop() async {
    if (_stage != _Stage.recording) return;
    _ticker?.cancel();
    _watch.stop();
    setState(() => _stage = _Stage.saving);
    final Duration elapsed = _watch.elapsed;
    try {
      final String? path = await _recorder.stop();
      if (!mounted) return;
      if (path == null) {
        setState(() {
          _stage = _Stage.failed;
          _error = 'Nothing was captured. Try again, a little closer to the '
              'microphone.';
        });
        return;
      }
      await widget.onRecorded(path, elapsed);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _error = '$error';
      });
    }
  }

  Future<void> _cancel() async {
    _ticker?.cancel();
    _watch.stop();
    await _recorder.cancel();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _retry() async {
    setState(() {
      _stage = _Stage.starting;
      _error = null;
      _elapsed = Duration.zero;
    });
    await _begin();
  }

  String get _clock {
    final Duration value = _elapsed;
    final String seconds = (value.inMilliseconds ~/ 1000).toString();
    final String tenths = ((value.inMilliseconds % 1000) ~/ 100).toString();
    return '${value.inMinutes}:${seconds.padLeft(2, '0')}.$tenths';
  }

  @override
  Widget build(BuildContext context) {
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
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
                  child: Text('Record voiceover', style: AppType.title20),
                ),
                IconButton(
                  onPressed: _cancel,
                  icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                  tooltip: 'Close recorder',
                ),
              ],
            ),
            Text(
              'Starts at ${_timecode(widget.playhead)} on the timeline.',
              style: AppType.body14Muted,
            ),
            const SizedBox(height: AppSpace.lg),
            if (_stage == _Stage.denied) ..._denied() else ..._live(reduceMotion),
          ],
        ),
      ),
    );
  }

  List<Widget> _denied() => <Widget>[
        Row(
          children: <Widget>[
            const Icon(Icons.mic_off_rounded, color: AppColors.muted, size: 22),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                'Microphone access is off. Allow it for Cinematic Editor in '
                'your phone settings, then try again.',
                key: const ValueKey<String>('voiceover_denied'),
                style: AppType.body14.copyWith(color: AppColors.text),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.lg),
        Row(
          children: <Widget>[
            FilledButton(
              key: const ValueKey<String>('voiceover_retry'),
              onPressed: _retry,
              style: _primaryStyle(),
              child: const Text('Try again'),
            ),
            const SizedBox(width: AppSpace.sm),
            TextButton(
              onPressed: _cancel,
              style: TextButton.styleFrom(foregroundColor: AppColors.muted),
              child: const Text('Close'),
            ),
          ],
        ),
      ];

  List<Widget> _live(bool reduceMotion) {
    final bool recording = _stage == _Stage.recording;
    return <Widget>[
      Row(
        children: <Widget>[
          _Pulse(active: recording, reduceMotion: reduceMotion),
          const SizedBox(width: AppSpace.sm),
          Semantics(
            liveRegion: true,
            label: recording
                ? 'Recording, ${_elapsed.inSeconds} seconds'
                : _stage == _Stage.saving
                    ? 'Saving take'
                    : 'Starting recorder',
            child: Text(
              _clock,
              key: const ValueKey<String>('voiceover_timer'),
              style: AppType.numeric28,
            ),
          ),
        ],
      ),
      const SizedBox(height: AppSpace.sm),
      Text(
        recording
            ? 'Speak your line. Stop when it is in the can.'
            : _stage == _Stage.saving
                ? 'Saving the take…'
                : 'Opening the microphone…',
        style: AppType.body14Muted,
      ),
      if (_stage == _Stage.failed) ...<Widget>[
        const SizedBox(height: AppSpace.sm),
        Text(
          _error ?? 'Recording failed.',
          key: const ValueKey<String>('voiceover_error'),
          style: AppType.body14.copyWith(color: AppColors.danger),
        ),
      ],
      const SizedBox(height: AppSpace.lg),
      Row(
        children: <Widget>[
          if (_stage == _Stage.failed)
            FilledButton(
              key: const ValueKey<String>('voiceover_retry'),
              onPressed: _retry,
              style: _primaryStyle(),
              child: const Text('Try again'),
            )
          else
            FilledButton.icon(
              key: const ValueKey<String>('voiceover_stop'),
              onPressed:
                  recording ? _stop : null,
              icon: const Icon(Icons.stop_rounded, size: 20),
              label: const Text('Stop & add'),
              style: _primaryStyle(),
            ),
          const SizedBox(width: AppSpace.sm),
          TextButton(
            key: const ValueKey<String>('voiceover_cancel'),
            onPressed: _cancel,
            style: TextButton.styleFrom(foregroundColor: AppColors.muted),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ];
  }
}

/// Red dot breathing at 1 Hz while the take runs; still when the user asked
/// for reduced motion.
class _Pulse extends StatefulWidget {
  const _Pulse({required this.active, required this.reduceMotion});

  final bool active;
  final bool reduceMotion;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    if (widget.active && !widget.reduceMotion) _controller.repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget dot = Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: AppColors.danger,
        shape: BoxShape.circle,
      ),
    );
    if (widget.reduceMotion) return dot;
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1).animate(_controller),
      child: dot,
    );
  }
}

ButtonStyle _primaryStyle() => FilledButton.styleFrom(
      backgroundColor: AppColors.accent,
      foregroundColor: AppColors.bg,
      disabledBackgroundColor: AppColors.border,
      disabledForegroundColor: AppColors.muted,
      minimumSize: const Size(0, 44),
    );

String _timecode(Duration value) {
  final int seconds = value.inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}
