import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/core/video/ffmpeg_command_builder.dart';
import 'package:cinematic_editor/domain/entities/audio_track.dart';
import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';

const FfmpegCommandBuilder builder = FfmpegCommandBuilder();

AudioTrack _track(
  String id, {
  AudioTrackKind kind = AudioTrackKind.music,
  double gain = 0.5,
  int startMs = 0,
  int lengthMs = 8000,
}) =>
    AudioTrack(
      id: id,
      path: '/music/$id.m4a',
      kind: kind,
      start: Duration(milliseconds: startMs),
      gain: gain,
      length: Duration(milliseconds: lengthMs),
      label: '$id.m4a',
    );

TimelineClip _clip(String id, {double seconds = 2, double volume = 1}) =>
    TimelineClip(
      id: id,
      sourcePath: '/data/$id.mp4',
      sourceStart: Duration.zero,
      sourceEnd: Duration(milliseconds: (seconds * 1000).round()),
      volume: volume,
    );

TemplateManifest _manifest({String? music = 'music/bed.m4a'}) =>
    TemplateManifest.fromJson(<String, dynamic>{
      'version': 1,
      'grade': <String, dynamic>{'contrast': 1.0, 'saturation': 1.0},
      'transition': <String, dynamic>{'type': 'fade', 'duration': 0.3},
      'sfx': <dynamic>[],
      if (music != null)
        'music': <String, dynamic>{'file': music, 'gain': 0.35},
      'export': <String, dynamic>{
        'width': 1920,
        'height': 1080,
        'fps': 30,
        'bitrateKbps': 12000,
      },
    });

EditorProject _project({
  List<TimelineClip>? clips,
  List<AudioTrack> tracks = const <AudioTrack>[],
  String? music,
}) =>
    EditorProject(
      id: 'p',
      template: const Template(
        id: 'kgf_action',
        name: 'KGF',
        slug: 'kgf_action',
        category: TemplateCategory.action,
        description: '',
        isPremium: false,
        minClips: 1,
        maxClips: 5,
        manifestPath: 'templates/kgf_action/v1/manifest.json',
        downloadCount: 0,
        order: 1,
        tags: <String>[],
      ),
      manifest: _manifest(music: music),
      clips: clips ?? <TimelineClip>[_clip('a')],
      audioTracks: tracks,
    );

String _graph(EditorProject project, {List<bool> audio = const <bool>[]}) {
  final List<String> args = builder
      .buildExport(
        ExportRequest(
          project: project,
          outputPath: '/out/film.mp4',
          encoder: VideoEncoders.android,
          clipHasAudio: audio,
        ),
      )
      .args;
  return args[args.indexOf('-filter_complex') + 1];
}

List<String> _args(EditorProject project, {List<bool> audio = const <bool>[]}) =>
    builder
        .buildExport(
          ExportRequest(
            project: project,
            outputPath: '/out/film.mp4',
            encoder: VideoEncoders.android,
            clipHasAudio: audio,
          ),
        )
        .args;

void main() {
  group('AudioTrack', () {
    test('gain is clamped to 0..1 and never becomes NaN', () {
      expect(_track('m').withGain(2.5).gain, 1.0);
      expect(_track('m').withGain(-3).gain, 0.0);
      expect(_track('m').withGain(double.nan).gain, 0.5);
    });

    test('a music bed runs to the end of the film, a one-shot does not', () {
      const Duration film = Duration(seconds: 10);
      final AudioTrack bed = _track('bed', lengthMs: 3000);
      final AudioTrack voice = _track('v', kind: AudioTrackKind.voiceover);
      expect(bed.endWithin(film), film);
      expect(voice.endWithin(film), const Duration(seconds: 8));
    });

    test('a layer is trimmed where the film ends, never past it', () {
      const Duration film = Duration(seconds: 4);
      final AudioTrack late =
          _track('late', kind: AudioTrackKind.sfx, startMs: 3000, lengthMs: 5000);
      expect(late.endWithin(film), film);
      expect(late.lengthWithin(film), const Duration(seconds: 1));
    });

    test('kind decides looping and the level a new layer starts at', () {
      expect(AudioTrackKind.music.loops, isTrue);
      expect(AudioTrackKind.voiceover.loops, isFalse);
      expect(AudioTrackKind.voiceover.defaultGain, 1.0);
      expect(AudioTrackKind.music.defaultGain, lessThan(1.0));
    });

    test('starting before the film is impossible', () {
      expect(_track('m').startingAt(const Duration(seconds: -2)).start,
          Duration.zero);
    });
  });

  group('clip volume', () {
    test('is clamped and mute is readable', () {
      final TimelineClip clip = _clip('a');
      expect(clip.withVolume(3).volume, 2.0);
      expect(clip.withVolume(-1).volume, 0.0);
      expect(clip.withVolume(0).isMuted, isTrue);
      expect(clip.isMuted, isFalse);
    });

    test('the builder only writes volume when it is not the default', () {
      expect(_graph(_project()), isNot(contains(',volume=1.0[da0]')));
      final String graph =
          _graph(_project(clips: <TimelineClip>[_clip('a', volume: 0.4)]),
              audio: <bool>[true]);
      expect(graph, contains('[0:a]asetpts=PTS-STARTPTS,atrim=0:2,volume=0.4'));
    });
  });

  group('project audio tracks', () {
    test('add, update and remove keep one entry per id', () {
      EditorProject project = _project();
      project = project.addAudioTrack(_track('bed'));
      expect(project.audioTracks, hasLength(1));

      project = project.addAudioTrack(_track('bed', gain: 0.2));
      expect(project.audioTracks, hasLength(1));
      expect(project.audioTrackById('bed')!.gain, 0.2);

      project = project.updateAudioTrack(_track('ghost'));
      expect(project.audioTrackById('ghost'), isNull);

      expect(project.removeAudioTrack('bed').audioTracks, isEmpty);
    });

    test('a layer is grouped by kind', () {
      final EditorProject project = _project(tracks: <AudioTrack>[
        _track('m'),
        _track('v', kind: AudioTrackKind.voiceover),
        _track('s', kind: AudioTrackKind.sfx),
      ]);
      expect(project.audioTracksOf(AudioTrackKind.voiceover), hasLength(1));
    });

    test('clip volume is set on the named clip only', () {
      final EditorProject project = _project(clips: <TimelineClip>[
        _clip('a'),
        _clip('b'),
      ]).withClipVolume('b', 0.25);
      expect(project.clips.first.volume, 1.0);
      expect(project.clips.last.volume, 0.25);
    });
  });

  group('export audio graph', () {
    test('music is looped, trimmed to the film and ducked under dialogue', () {
      final EditorProject project =
          _project(clips: <TimelineClip>[_clip('a')], tracks: <AudioTrack>[
        _track('bed'),
      ]);
      final List<String> args = _args(project, audio: <bool>[true]);
      final int input = args.indexOf('/music/bed.m4a');
      expect(args.sublist(input - 3, input),
          <String>['-stream_loop', '-1', '-i']);

      final String graph = _graph(project, audio: <bool>[true]);
      expect(graph, contains('[1:a]atrim=0:2,asetpts=PTS-STARTPTS,volume=0.5'));
      expect(graph,
          contains('[ut0][da0]sidechaincompress=threshold=0.03:ratio=8'));
      expect(graph, contains('amix=inputs=2:duration=first:normalize=0[aumix]'));
      expect(args, containsAllInOrder(<String>['-map', '[aumix]']));
    });

    test('a voiceover lands at its start and is not ducked', () {
      final EditorProject project =
          _project(clips: <TimelineClip>[_clip('a')], tracks: <AudioTrack>[
        _track('vo', kind: AudioTrackKind.voiceover, startMs: 1500, gain: 1),
      ]);
      final String graph = _graph(project, audio: <bool>[true]);
      expect(graph, contains(',adelay=1500|1500[ut0]'));
      expect(graph, isNot(contains('sidechaincompress')));
    });

    test('without dialogue the mix runs to the longest layer', () {
      final EditorProject project = _project(tracks: <AudioTrack>[
        _track('bed'),
        _track('s', kind: AudioTrackKind.sfx, startMs: 500),
      ], music: null);
      final String graph = _graph(project);
      expect(graph, contains('amix=inputs=2:duration=longest:normalize=0'));
    });

    test('muted layers and layers past the last frame are left out', () {
      final EditorProject project =
          _project(clips: <TimelineClip>[_clip('a')], tracks: <AudioTrack>[
        _track('quiet', gain: 0),
        _track('late', startMs: 5000),
      ], music: null);
      final List<String> args = _args(project);
      expect(_graph(project), isNot(contains('[ut')));
      expect(args, contains('-an'));
    });

    test('the final mix is mapped and encoded as AAC', () {
      final EditorProject project =
          _project(tracks: <AudioTrack>[_track('bed')], music: null);
      final List<String> args = _args(project);
      expect(args, containsAllInOrder(<String>['-map', '[aumix]']));
      expect(args, containsAllInOrder(<String>['-c:a', 'aac']));
    });
  });
}
