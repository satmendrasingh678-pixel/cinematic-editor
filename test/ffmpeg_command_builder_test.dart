import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/core/video/ffmpeg_command_builder.dart';
import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';

const FfmpegCommandBuilder builder = FfmpegCommandBuilder();

TemplateManifest _manifest({
  String transition = 'flash',
  double transitionSeconds = 0.3,
  String? lut = 'luts/kgf_action.cube',
  double lutMix = 1.0,
  bool vignette = true,
  String? music = 'music/kgf_bed.m4a',
  bool duck = true,
}) {
  return TemplateManifest.fromJson(<String, dynamic>{
    'version': 1,
    'grade': <String, dynamic>{
      'lutPath': ?lut,
      'lutMix': lutMix,
      'contrast': 1.12,
      'saturation': 0.86,
      'vignette': vignette,
    },
    'transition': <String, dynamic>{
      'type': transition,
      'duration': transitionSeconds,
    },
    'sfx': <dynamic>[
      <String, dynamic>{'file': 'sfx/whoosh.m4a', 'atClip': 1, 'gain': 0.4},
    ],
    if (music != null)
      'music': <String, dynamic>{
        'file': music,
        'gain': 0.35,
        'duckUnderDialogue': duck,
      },
    'export': <String, dynamic>{
      'width': 1920,
      'height': 1080,
      'fps': 30,
      'bitrateKbps': 12000,
    },
  });
}

TimelineClip _clip(String id, {double seconds = 2, double speed = 1}) =>
    TimelineClip(
      id: id,
      sourcePath: '/data/$id.mp4',
      sourceStart: const Duration(milliseconds: 500),
      sourceEnd: Duration(milliseconds: 500 + (seconds * 1000).round()),
      speed: speed,
      label: id,
    );

EditorProject _project(
  List<TimelineClip> clips, {
  TemplateManifest? manifest,
  ExportSettings export = ExportSettings.hd1080p60,
}) {
  return EditorProject(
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
    manifest: manifest ?? _manifest(),
    clips: clips,
    export: export,
  );
}

FfmpegCommand _export({
  List<TimelineClip>? clips,
  TemplateManifest? manifest,
  ExportSettings export = ExportSettings.hd1080p60,
  Map<String, String> assets = const <String, String>{},
  List<bool> audio = const <bool>[],
  List<SfxTrack> sfx = const <SfxTrack>[],
  String encoder = VideoEncoders.android,
}) {
  return builder.buildExport(
    ExportRequest(
      project: _project(clips ?? <TimelineClip>[_clip('a')],
          manifest: manifest, export: export),
      outputPath: '/out/film.mp4',
      encoder: encoder,
      assetPaths: assets,
      clipHasAudio: audio,
      sfx: sfx,
    ),
  );
}

/// The argument immediately after the first [flag].
String _after(List<String> args, String flag) => args[args.indexOf(flag) + 1];

/// The argument after the *last* [flag]: `-t` is used both per input (trim)
/// and once on the output (length cap), so the output one must be read last.
String _afterLast(List<String> args, String flag) =>
    args[args.lastIndexOf(flag) + 1];

String _filterGraph(List<String> args) => _after(args, '-filter_complex');

void main() {
  group('export inputs', () {
    test('each clip is trimmed with -ss/-t before its input', () {
      final List<String> args = _export(clips: <TimelineClip>[
        _clip('a', seconds: 2),
        _clip('b', seconds: 3),
      ]).args;

      expect(args.where((String a) => a == '-i'), hasLength(2));
      final int a = args.indexOf('/data/a.mp4');
      expect(args.sublist(a - 5, a), <String>['-ss', '0.5', '-t', '2', '-i']);
      final int b = args.indexOf('/data/b.mp4');
      expect(args.sublist(b - 5, b), <String>['-ss', '0.5', '-t', '3', '-i']);
      expect(args.indexOf('/out/film.mp4'), args.length - 1);
    });

    test('a silent project gets -an and no audio filters', () {
      final List<String> args = _export().args;
      expect(args, contains('-an'));
      expect(args, isNot(contains('-c:a')));
      expect(_filterGraph(args), isNot(contains('[0:a]')));
    });
  });

  group('grade filters', () {
    test('a full-strength LUT uses lut3d in one chain', () {
      final String graph =
          _filterGraph(_export(assets: <String, String>{
        'luts/kgf_action.cube': '/cache/luts/kgf_action.cube',
      }).args);

      expect(graph, contains('lut3d=file=/cache/luts/kgf_action.cube'));
      expect(graph, contains('eq=contrast=1.12:saturation=0.86:brightness=0'));
      expect(graph, contains('vignette=PI/5'));
    });

    test('a partial mix splits and blends the graded frame', () {
      final String graph = _filterGraph(_export(
        manifest: _manifest(lutMix: 0.6),
        assets: <String, String>{
          'luts/kgf_action.cube': '/cache/lut.cube',
        },
      ).args);

      expect(graph, contains('split'));
      expect(graph, contains('blend=all_expr='));
      expect(graph, contains('A*0.6+B*(1-0.6)'));
      expect(graph, contains('format=yuv420p'));
    });

    test('a missing LUT file skips grading instead of failing', () {
      final String graph = _filterGraph(_export().args);
      expect(graph, isNot(contains('lut3d')));
      expect(graph, contains('eq=contrast='));
    });

    test('the mpeg-free path never names a GPL encoder', () {
      final List<String> args = _export().args;
      expect(args, contains('h264_mediacodec'));
      expect(args.join(' '), isNot(contains('libx264')));
      expect(args.join(' '), isNot(contains('libx265')));
    });
  });

  group('transitions', () {
    test('xfade offsets account for the overlap of every earlier clip', () {
      final String graph = _filterGraph(
        _export(clips: <TimelineClip>[
          _clip('a', seconds: 2),
          _clip('b', seconds: 2),
          _clip('c', seconds: 2),
        ]).args,
      );

      // clip 1: 2 - 0.3 = 1.7 ; clip 2: 1.7 + 2 - 0.3 = 3.4
      // The manifest says `flash`, which is not an xfade name — FFmpeg rejects
      // it. The graph has to carry the filter that actually renders.
      expect(
        graph,
        contains('xfade=transition=fadewhite:duration=0.3:offset=1.7'),
      );
      expect(
        graph,
        contains('xfade=transition=fadewhite:duration=0.3:offset=3.4'),
      );
      expect(RegExp('xfade=').allMatches(graph).length, 2);
    });

    test('a single clip has no xfade', () {
      final String graph = _filterGraph(_export().args);
      expect(graph, isNot(contains('xfade')));
      expect(graph, contains('[vout]'));
    });
  });

  group('hardware export settings', () {
    test('1080p60 is written into the encoder flags', () {
      final List<String> args =
          _export(clips: <TimelineClip>[_clip('a'), _clip('b')]).args;
      expect(_after(args, '-c:v'), 'h264_mediacodec');
      expect(_after(args, '-r'), '60');
      expect(_after(args, '-b:v'), '20000k');
      expect(_after(args, '-pix_fmt'), 'yuv420p');
      expect(args, contains('+faststart'));
      // The film may not run longer than the timeline says: 2 clips x 2s
      // minus one 0.3s transition.
      expect(_afterLast(args, '-t'), '3.7');
    });

    test('the encoder is whatever the caller resolved for the platform', () {
      expect(_after(_export(encoder: VideoEncoders.ios).args, '-c:v'),
          'h264_videotoolbox');
    });

    test('4K export uses the 4K frame size and bitrate', () {
      final List<String> args = _export(export: ExportSettings.uhd4k60).args;
      expect(_filterGraph(args), contains('scale=3840:2160'));
      expect(_after(args, '-b:v'), '65000k');
    });
  });

  group('audio mixing', () {
    test('dialogue is time-stretched to match the clip speed', () {
      final List<String> args = _export(
        clips: <TimelineClip>[_clip('a', speed: 2)],
        audio: <bool>[true],
      ).args;
      final String graph = _filterGraph(args);

      expect(graph, contains('[0:a]asetpts=PTS-STARTPTS'));
      expect(graph, contains('atempo=2'));
      expect(args, contains('-c:a'));
      expect(_after(args, '-b:a'), '192k');
    });

    test('music is ducked under dialogue with sidechain compression', () {
      final String graph = _filterGraph(_export(
        audio: <bool>[true],
        assets: <String, String>{'music/kgf_bed.m4a': '/cache/music/m.m4a'},
      ).args);

      // Clip input 0, then the music input is index 1.
      expect(graph, contains('[1:a]atrim=0:2'));
      expect(graph, contains('sidechaincompress'));
      expect(graph, contains('amix=inputs=2'));
    });

    test('music without dialogue is simply trimmed to the film length', () {
      final String graph = _filterGraph(_export(
        assets: <String, String>{'music/kgf_bed.m4a': '/cache/music/m.m4a'},
      ).args);

      expect(graph, contains('volume=0.35'));
      expect(graph, isNot(contains('sidechaincompress')));
    });

    test('sound effects are delayed to their timeline position', () {
      final String graph = _filterGraph(_export(
        clips: <TimelineClip>[_clip('a'), _clip('b')],
        audio: <bool>[true],
        sfx: const <SfxTrack>[
          SfxTrack(path: '/cache/sfx/whoosh.m4a', atMillis: 1700, gain: 0.4),
        ],
      ).args);

      expect(graph, contains('adelay=1700|1700'));
      expect(graph, contains('volume=0.4'));
    });
  });

  group('preview', () {
    test('is 3 seconds, silent, 540p and capped by -t', () {
      final List<String> args = builder
          .buildPreview(
            PreviewRequest(
              project: _project(<TimelineClip>[
                _clip('a', seconds: 5),
              ]),
              outputPath: '/cache/preview.mp4',
              assetPaths: <String, String>{
                'luts/kgf_action.cube': '/cache/lut.cube',
              },
            ),
          )
          .args;

      expect(_afterLast(args, '-t'), '3');
      expect(args, contains('-an'));
      expect(_after(args, '-c:v'), 'mpeg4');
      expect(_after(args, '-r'), '30');
      expect(_filterGraph(args), contains('scale=-2:540'));
      // The preview uses the real grade so the approval is truthful.
      expect(_filterGraph(args), contains('lut3d=file=/cache/lut.cube'));
    });

    test('refuses an empty project', () {
      expect(
        () => builder.buildPreview(
          PreviewRequest(
            project: _project(<TimelineClip>[]),
            outputPath: '/cache/x.mp4',
          ),
        ),
        throwsArgumentError,
      );
    });
  });

  group('proxy and thumbnail', () {
    test('proxy is 540p, silent and uses the built-in encoder', () {
      final List<String> args =
          builder.buildProxy(input: '/in.mp4', output: '/out.mp4').args;
      expect(args, contains('scale=-2:540,setsar=1'));
      expect(_after(args, '-c:v'), 'mpeg4');
      expect(args, contains('-an'));
    });

    test('thumbnail grabs one frame at the requested time', () {
      final List<String> args = builder
          .buildThumbnail(
            input: '/in.mp4',
            output: '/out.jpg',
            at: const Duration(seconds: 3),
          )
          .args;
      expect(_after(args, '-ss'), '3');
      expect(args, contains('-frames:v'));
      expect(args, contains('scale=-2:180'));
    });
  });
}

