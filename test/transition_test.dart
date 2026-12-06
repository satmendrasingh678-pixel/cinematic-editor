import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/core/video/ffmpeg_command_builder.dart';
import 'package:cinematic_editor/domain/entities/clip_transition.dart';
import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';

const FfmpegCommandBuilder builder = FfmpegCommandBuilder();

TimelineClip _clip(String id, {double seconds = 2}) => TimelineClip(
      id: id,
      sourcePath: '/data/$id.mp4',
      sourceStart: const Duration(milliseconds: 500),
      sourceEnd: Duration(milliseconds: 500 + (seconds * 1000).round()),
      label: id,
    );

EditorProject _project({
  List<ClipTransition> transitions = const <ClipTransition>[],
  double manifestSeconds = 0.3,
  String manifestType = 'fade',
  List<TimelineClip>? clips,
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
      manifest: TemplateManifest.fromJson(<String, dynamic>{
        'transition': <String, dynamic>{
          'type': manifestType,
          'duration': manifestSeconds,
        },
      }),
      clips: clips ??
          <TimelineClip>[_clip('a'), _clip('b'), _clip('c')],
      transitions: transitions,
    );

List<String> _exportArgs(EditorProject project) => builder
    .buildExport(
      ExportRequest(
        project: project,
        outputPath: '/data/out.mp4',
        encoder: VideoEncoders.android,
        clipHasAudio: <bool>[true, true, true],
        assetPaths: const <String, String>{},
      ),
    )
    .args;

String _graph(List<String> args) => args[args.indexOf('-filter_complex') + 1];

void main() {
  group('transition presets', () {
    test('every card names a filter, and the aliases fold onto real ones', () {
      expect(transitionPresets, hasLength(6));
      expect(
        transitionPresets.map((TransitionPreset p) => p.type).toSet(),
        hasLength(transitionPresets.length),
      );

      for (final TransitionPreset preset in transitionPresets) {
        expect(canonicalTransitionType(preset.type), preset.type);
      }

      // `flash` is what old manifests and old documents hold; FFmpeg has no
      // such xfade, so it has to become one of ours.
      expect(canonicalTransitionType('flash'), 'fadewhite');
      expect(canonicalTransitionType('dip'), 'fadeblack');
      expect(canonicalTransitionType('nonsense'), 'fade');
      expect(transitionPresetFor('flash')!.name, 'Flash');
    });
  });

  group('per-join timing', () {
    test('a gap without an override uses the template transition', () {
      final EditorProject project = _project();

      expect(project.joinCount, 2);
      expect(project.transitionOverrideAt(0), isNull);
      expect(project.transitionTypeAtJoin(0), 'fade');
      expect(project.transitionAtJoin(0), const Duration(milliseconds: 300));
    });

    test('each join keeps its own type and length, and the film shrinks by the '
        'sum of them', () {
      final EditorProject project = _project(
        manifestType: 'fade',
        transitions: const <ClipTransition>[
          ClipTransition(leftClipId: 'a', type: 'zoomin', seconds: 0.5),
          ClipTransition(leftClipId: 'b', type: 'fadeblack', seconds: 0.2),
        ],
      );

      expect(project.transitionTypeAtJoin(0), 'zoomin');
      expect(project.transitionAtJoin(0), const Duration(milliseconds: 500));
      expect(project.transitionTypeAtJoin(1), 'fadeblack');
      expect(project.transitionAtJoin(1), const Duration(milliseconds: 200));

      // 3 clips of 2 s, joined by 0.5 s and 0.2 s of overlap.
      expect(project.duration, const Duration(milliseconds: 5300));
      expect(project.durationSeconds, closeTo(5.3, 1e-9));
    });

    test('clip starts and marker centres follow the overlaps', () {
      final EditorProject project = _project(
        transitions: const <ClipTransition>[
          ClipTransition(leftClipId: 'a', type: 'fade', seconds: 0.4),
          ClipTransition(leftClipId: 'b', type: 'fade', seconds: 0.1),
        ],
      );

      expect(project.clipStartAt(0), Duration.zero);
      expect(project.clipStartAt(1), const Duration(milliseconds: 1600));
      expect(project.clipStartAt(2), const Duration(milliseconds: 3500));

      // Join 0 sits halfway through the 0.4 s overlap: 1.6 s → 2.0 s.
      expect(project.joinCenterAt(0), const Duration(milliseconds: 1800));
      // Join 1: 3.5 s → 3.6 s.
      expect(project.joinCenterAt(1), const Duration(milliseconds: 3550));
    });

    test('an override longer than half the shorter clip is clamped', () {
      final EditorProject project = _project(
        clips: <TimelineClip>[_clip('a', seconds: 2), _clip('b', seconds: 0.6)],
        transitions: const <ClipTransition>[
          ClipTransition(leftClipId: 'a', type: 'fade', seconds: 1),
        ],
      );

      expect(project.transitionAtJoin(0), const Duration(milliseconds: 300));
      // The stored wish is untouched, so raising the clip length restores it.
      expect(project.transitionOverrideAt(0)!.seconds, 1.0);
    });

    test('picking, applying to every gap and resetting', () {
      final EditorProject project = _project();

      final EditorProject one = project.withTransition(0, type: 'zoomin');
      expect(one.transitionOverrideAt(0)!.type, 'zoomin');
      expect(one.transitionOverrideAt(1), isNull);
      expect(one.transitionOverrideAt(0)!.seconds, 0.3);

      final EditorProject dialled = one.withTransition(0, seconds: 0.75);
      expect(dialled.transitionOverrideAt(0)!.seconds, 0.75);
      expect(dialled.transitionOverrideAt(0)!.type, 'zoomin');

      final EditorProject all = dialled.withTransitionOnAllJoins('slideleft');
      expect(all.transitionTypeAtJoin(0), 'slideleft');
      expect(all.transitionTypeAtJoin(1), 'slideleft');
      // Gap 0 keeps the length the user dialled in; gap 1 takes the template's.
      expect(all.transitionAtJoin(0), const Duration(milliseconds: 750));
      expect(all.transitionAtJoin(1), const Duration(milliseconds: 300));

      expect(all.withoutTransition(0).transitionOverrideAt(0), isNull);
      expect(all.withoutTransition(0).transitionTypeAtJoin(0), 'fade');
      expect(all.withoutTransition(0).transitions, hasLength(1));
    });

    test('values are kept inside what the sheet can ask for', () {
      final EditorProject project = _project();

      expect(
        project.withTransition(0, seconds: 12).transitionOverrideAt(0)!.seconds,
        1.0,
      );
      expect(
        project.withTransition(0, seconds: 0).transitionOverrideAt(0)!.seconds,
        0.1,
      );
    });

    test('deleting a clip leaves the surviving gaps on their own transitions', () {
      final EditorProject project = _project(
        transitions: const <ClipTransition>[
          ClipTransition(leftClipId: 'a', type: 'zoomin', seconds: 0.4),
          ClipTransition(leftClipId: 'b', type: 'circleopen', seconds: 0.6),
        ],
      );

      // Drop the middle clip: the join between a and c is now index 0 and keeps
      // a's transition rather than inheriting b's.
      final EditorProject shorter =
          project.copyWith(clips: <TimelineClip>[_clip('a'), _clip('c')]);

      expect(shorter.joinCount, 1);
      expect(shorter.transitionTypeAtJoin(0), 'zoomin');
      expect(shorter.transitionAtJoin(0), const Duration(milliseconds: 400));
    });
  });

  group('transition filtergraph', () {
    test('each join gets its own xfade type, length and offset', () {
      final String graph = _graph(
        _exportArgs(
          _project(
            transitions: const <ClipTransition>[
              ClipTransition(leftClipId: 'a', type: 'zoomin', seconds: 0.5),
              ClipTransition(leftClipId: 'b', type: 'circleopen', seconds: 0.2),
            ],
          ),
        ),
      );

      // Join 0: 2 - 0.5 = 1.5 ; join 1: 1.5 + 2 - 0.2 = 3.3.
      expect(
        graph,
        contains('xfade=transition=zoomin:duration=0.5:offset=1.5'),
      );
      expect(
        graph,
        contains('xfade=transition=circleopen:duration=0.2:offset=3.3'),
      );
      expect(RegExp('xfade=').allMatches(graph).length, 2);
    });

    test('the audio crossfades over the same overlap as the picture', () {
      final String graph = _graph(
        _exportArgs(
          _project(
            transitions: const <ClipTransition>[
              ClipTransition(leftClipId: 'a', type: 'zoomin', seconds: 0.5),
              ClipTransition(leftClipId: 'b', type: 'circleopen', seconds: 0.2),
            ],
          ),
        ),
      );

      final List<String?> fades = RegExp(r'acrossfade=d=([0-9.]+)')
          .allMatches(graph)
          .map((RegExpMatch m) => m.group(1))
          .toList();
      expect(fades, <String?>['0.5', '0.2']);
    });

    test('a clip with no audio does not break the audio chain', () {
      final List<String> args = builder
          .buildExport(
            ExportRequest(
              project: _project(
                transitions: const <ClipTransition>[
                  ClipTransition(leftClipId: 'a', type: 'fade', seconds: 0.5),
                  ClipTransition(leftClipId: 'b', type: 'fade', seconds: 0.2),
                ],
              ),
              outputPath: '/data/out.mp4',
              encoder: VideoEncoders.android,
              clipHasAudio: <bool>[true, false, true],
              assetPaths: const <String, String>{},
            ),
          )
          .args;

      // a and c still crossfade, over both gaps (0.5 + 0.2).
      expect(_graph(args), contains('acrossfade=d=0.7'));
    });

    test('the 3-second preview chains the same transitions', () {
      final List<String> args = builder
          .buildPreview(
            PreviewRequest(
              project: _project(
                transitions: const <ClipTransition>[
                  ClipTransition(leftClipId: 'a', type: 'zoomin', seconds: 0.5),
                  ClipTransition(leftClipId: 'b', type: 'fadeblack', seconds: 0.2),
                ],
              ),
              outputPath: '/data/preview.mp4',
            ),
          )
          .args;

      expect(_graph(args), contains('transition=zoomin:duration=0.5'));
      expect(_graph(args), contains('transition=fadeblack:duration=0.2'));
    });

    test('a clip too short to fade is a clear error, not a broken command', () {
      expect(
        () => builder.buildExport(
          ExportRequest(
            project: _project(
              clips: <TimelineClip>[
                _clip('a', seconds: 2),
                TimelineClip(
                  id: 'b',
                  sourcePath: '/data/b.mp4',
                  sourceStart: Duration.zero,
                  sourceEnd: const Duration(microseconds: 800),
                ),
              ],
            ),
            outputPath: '/data/out.mp4',
            encoder: VideoEncoders.android,
            assetPaths: const <String, String>{},
          ),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (ArgumentError error) => error.message,
            'message',
            contains('too short'),
          ),
        ),
      );
    });
  });
}
