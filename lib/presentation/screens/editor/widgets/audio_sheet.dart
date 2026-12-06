import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/theme.dart';
import '../../../../domain/entities/audio_track.dart';
import '../../../../domain/entities/editor_project.dart';
import '../../../../domain/entities/timeline_clip.dart';
import '../../../providers/editor_providers.dart';
import 'voiceover_sheet.dart';

/// The sound desk for the film: the clips' own level, the template bed, then
/// every layer the user added.
///
/// Reads the live project, so a gain change is audible in the next render and
/// visible on the A1 lane behind the sheet at the same time. Adding a layer is
/// the screen's job (it owns the picker); this sheet only
/// asks for a kind and shows the outcome.
class AudioSheet extends ConsumerWidget {
  const AudioSheet({
    super.key,
    required this.playhead,
    required this.selectedClipId,
    required this.onAdd,
    required this.onClose,
  });

  /// Where a voiceover or effect lands when it is added.
  final Duration playhead;

  /// The clip the timeline has selected, or null when nothing is selected.
  final String? selectedClipId;

  final Future<void> Function(AudioTrackKind kind) onAdd;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final EditorProject? project = ref.watch(editorProjectProvider);
    if (project == null) {
      return const SizedBox.shrink();
    }
    final EditorProjectNotifier editor =
        ref.read(editorProjectProvider.notifier);
    TimelineClip? selected;
    int selectedIndex = -1;
    for (int i = 0; i < project.clips.length; i++) {
      if (project.clips[i].id == selectedClipId) {
        selected = project.clips[i];
        selectedIndex = i;
        break;
      }
    }
    final List<AudioTrack> music = project.audioTracksOf(AudioTrackKind.music);
    final List<AudioTrack> spoken = <AudioTrack>[
      ...project.audioTracksOf(AudioTrackKind.voiceover),
      ...project.audioTracksOf(AudioTrackKind.sfx),
    ]..sort((AudioTrack a, AudioTrack b) => a.start.compareTo(b.start));
    final double maxHeight = MediaQuery.of(context).size.height * 0.85;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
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
                  Expanded(child: Text('Audio', style: AppType.title20)),
                  IconButton(
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded,
                        color: AppColors.muted),
                    tooltip: 'Close audio',
                  ),
                ],
              ),
              Text(
                'Mix the film before it exports: clip sound, a music bed, and '
                'voiceover or effects. Music steps back under speech.',
                style: AppType.body14.copyWith(color: AppColors.muted),
              ),
              const SizedBox(height: AppSpace.lg),

              // ---- Original sound ------------------------------------------
              _SectionHeader(
                title: 'ORIGINAL SOUND',
                value: selected == null
                    ? 'No clip selected'
                    : '${(selected.volume * 100).round()}%',
              ),
              const SizedBox(height: AppSpace.sm),
              if (selected == null)
                Text(
                  'Tap a clip on the timeline to set its level.',
                  key: const ValueKey<String>('audio_clip_hint'),
                  style: AppType.body14Muted,
                )
              else
                _OriginalSound(
                  clip: selected,
                  index: selectedIndex,
                  total: project.clips.length,
                  onVolume: (double value) =>
                      editor.setClipVolume(selectedClipId!, value),
                ),

              if (project.manifest.music != null) ...<Widget>[
                const SizedBox(height: AppSpace.md),
                SwitchListTile.adaptive(
                  key: const ValueKey<String>('audio_template_music'),
                  contentPadding: EdgeInsets.zero,
                  value: project.musicEnabled,
                  onChanged: (_) => editor.toggleMusic(),
                  title: Text(
                    'Template music',
                    style: AppType.body14.copyWith(color: AppColors.text),
                  ),
                  subtitle: Text(
                    project.musicEnabled
                        ? 'The template score plays under the film.'
                        : 'Off — your own layers still play.',
                    style: AppType.body14Muted,
                  ),
                ),
              ],

              const SizedBox(height: AppSpace.lg),

              // ---- Music ---------------------------------------------------
              _SectionHeader(
                title: 'MUSIC',
                value: music.isEmpty ? 'None' : '${music.length}',
              ),
              const SizedBox(height: AppSpace.sm),
              OutlinedButton.icon(
                key: const ValueKey<String>('audio_add_music'),
                onPressed: () => onAdd(AudioTrackKind.music),
                icon: const Icon(Icons.library_music_outlined, size: 20),
                label: const Text('Add music'),
                style: _addStyle(),
              ),
              for (final AudioTrack track in music)
                _LayerRow(
                  track: track,
                  film: project.duration,
                  onGain: (double value) =>
                      editor.setAudioTrackGain(track.id, value),
                  onRemove: () => editor.removeAudioTrack(track.id),
                ),

              const SizedBox(height: AppSpace.lg),

              // ---- Voiceover and SFX --------------------------------------
              _SectionHeader(
                title: 'VOICEOVER & SFX',
                value: spoken.isEmpty ? 'None' : '${spoken.length}',
              ),
              const SizedBox(height: AppSpace.sm),
              Text(
                'Voiceover and effects land at ${_timecode(playhead)}.',
                key: const ValueKey<String>('audio_playhead_hint'),
                style: AppType.body14Muted,
              ),
              const SizedBox(height: AppSpace.sm),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('audio_record_voiceover'),
                    onPressed: () =>
                        _recordVoiceover(context, ref, project, playhead),
                    icon: const Icon(Icons.mic_rounded, size: 20),
                    label: const Text('Record voiceover'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: AppColors.bg,
                      minimumSize: const Size(0, 44),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('audio_add_voiceover'),
                    onPressed: () => onAdd(AudioTrackKind.voiceover),
                    icon: const Icon(Icons.folder_open_rounded, size: 20),
                    label: const Text('Import voiceover'),
                    style: _addStyle(),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('audio_add_sfx'),
                    onPressed: () => onAdd(AudioTrackKind.sfx),
                    icon: const Icon(Icons.graphic_eq_rounded, size: 20),
                    label: const Text('Add sound effect'),
                    style: _addStyle(),
                  ),
                ],
              ),
              for (final AudioTrack track in spoken)
                _LayerRow(
                  track: track,
                  film: project.duration,
                  onGain: (double value) =>
                      editor.setAudioTrackGain(track.id, value),
                  onRemove: () => editor.removeAudioTrack(track.id),
                ),

              const SizedBox(height: AppSpace.lg),
              Text(
                project.audioTracks.isEmpty
                    ? 'Every layer you add is mixed into the exported MP4.'
                    : '${project.audioTracks.length} layer'
                        '${project.audioTracks.length == 1 ? '' : 's'} mixed '
                        'into the ${_timecode(project.duration)} export.',
                key: const ValueKey<String>('audio_summary'),
                style: AppType.numeric11Muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// Opens the recorder on top of this sheet and puts the take down as a layer.
///
/// The sheet stays open underneath, so the new row is visible the moment the
/// recorder closes. A playhead parked on the last frame falls back to the top,
/// where the voiceover can actually be heard.
Future<void> _recordVoiceover(
  BuildContext context,
  WidgetRef ref,
  EditorProject project,
  Duration playhead,
) async {
  final EditorProjectNotifier editor =
      ref.read(editorProjectProvider.notifier);
  final Duration start = playhead < project.duration ? playhead : Duration.zero;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.large)),
    ),
    builder: (BuildContext sheetContext) => VoiceoverSheet(
      playhead: start,
      onRecorded: (String path, Duration elapsed) async {
        final Duration length =
            await ref.read(videoRenderServiceProvider).durationOf(path) ??
                elapsed;
        final int take =
            project.audioTracksOf(AudioTrackKind.voiceover).length + 1;
        editor.putAudioTrack(
          AudioTrack(
            id: 'audio_voiceover_${DateTime.now().microsecondsSinceEpoch}',
            path: path,
            kind: AudioTrackKind.voiceover,
            start: start,
            gain: AudioTrackKind.voiceover.defaultGain,
            length: length,
            label: 'Voiceover $take',
          ),
        );
      },
    ),
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(title, style: AppType.label12),
        const Spacer(),
        Text(
          value,
          style: AppType.numeric13.copyWith(color: AppColors.muted),
        ),
      ],
    );
  }
}

/// One layer's row: name, where it sits, level and remove.
class _LayerRow extends StatelessWidget {
  const _LayerRow({
    required this.track,
    required this.film,
    required this.onGain,
    required this.onRemove,
  });

  final AudioTrack track;
  final Duration film;
  final ValueChanged<double> onGain;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final IconData icon = switch (track.kind) {
      AudioTrackKind.music => Icons.music_note_rounded,
      AudioTrackKind.voiceover => Icons.record_voice_over_rounded,
      AudioTrackKind.sfx => Icons.graphic_eq_rounded,
    };
    final Duration length = track.lengthWithin(film);

    return Padding(
      key: ValueKey<String>('audio_layer_${track.id}'),
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: AppColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(AppRadius.small),
                ),
                child: Icon(icon, size: 18, color: AppColors.accent),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      track.label.isEmpty ? track.kind.label : track.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.body14.copyWith(color: AppColors.text),
                    ),
                    Text(
                      '${track.kind.label} · starts ${_timecode(track.start)} · '
                      '${_timecode(length)}',
                      style: AppType.numeric11Muted,
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey<String>('audio_remove_${track.id}'),
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                color: AppColors.muted,
                tooltip: 'Remove ${track.kind.label.toLowerCase()}',
              ),
            ],
          ),
          Row(
            children: <Widget>[
              const SizedBox(width: 40),
              Expanded(
                child: SliderTheme(
                  data: _sliderTheme(),
                  child: Slider(
                    key: ValueKey<String>('audio_gain_${track.id}'),
                    value: track.gain,
                    divisions: 20,
                    label: '${(track.gain * 100).round()}%',
                    onChanged: onGain,
                    semanticFormatterCallback: (double value) =>
                        '${track.kind.label} level '
                        '${(value * 100).round()} percent',
                  ),
                ),
              ),
              SizedBox(
                width: 48,
                child: Text(
                  track.isMuted ? 'muted' : '${(track.gain * 100).round()}%',
                  textAlign: TextAlign.end,
                  style: AppType.numeric13.copyWith(
                    color: track.isMuted ? AppColors.muted : AppColors.accent,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

SliderThemeData _sliderTheme() => SliderThemeData(
      activeTrackColor: AppColors.accent,
      inactiveTrackColor: AppColors.border,
      thumbColor: AppColors.accent,
      overlayColor: AppColors.accent.withValues(alpha: 0.12),
      valueIndicatorColor: AppColors.surfaceRaised,
      valueIndicatorTextStyle: AppType.numeric13,
    );

ButtonStyle _addStyle() => OutlinedButton.styleFrom(
      foregroundColor: AppColors.accent,
      disabledForegroundColor: AppColors.muted,
      minimumSize: const Size(0, 44),
      side: BorderSide(color: AppColors.accent.withValues(alpha: 0.6)),
    );

/// m:ss, tabular so the digits do not jump while the playhead moves.
String _timecode(Duration value) {
  final int seconds = value.inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// Level control for the selected clip's own sound.
class _OriginalSound extends StatelessWidget {
  const _OriginalSound({
    required this.clip,
    required this.index,
    required this.total,
    required this.onVolume,
  });

  final TimelineClip clip;
  final int index;
  final int total;
  final ValueChanged<double> onVolume;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Icon(Icons.movie_outlined, size: 18, color: AppColors.muted),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                'Clip ${index + 1} of $total${clip.isMuted ? ' — muted' : ''}',
                key: const ValueKey<String>('audio_clip_name'),
                style: AppType.body14.copyWith(color: AppColors.text),
              ),
            ),
          ],
        ),
        SliderTheme(
          data: _sliderTheme(),
          child: Slider(
            key: const ValueKey<String>('audio_clip_volume'),
            value: clip.volume.clamp(TimelineClip.minVolume,
                TimelineClip.maxVolume).toDouble(),
            divisions: 40,
            label: '${(clip.volume * 100).round()}%',
            onChanged: onVolume,
            semanticFormatterCallback: (double value) =>
                'Clip level ${(value * 100).round()} percent',
          ),
        ),
        TextButton.icon(
          onPressed: () => onVolume(clip.isMuted ? 1.0 : 0.0),
          icon: Icon(
            clip.isMuted ? Icons.volume_up_rounded : Icons.volume_off_rounded,
            size: 18,
          ),
          label: Text(clip.isMuted ? 'Restore clip' : 'Mute clip'),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.muted,
            minimumSize: const Size(0, 44),
          ),
        ),
      ],
    );
  }
}
