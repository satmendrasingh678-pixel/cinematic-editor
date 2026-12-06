import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';
import 'package:cinematic_editor/presentation/providers/editor_providers.dart';

TimelineClip _clip(String id, {double seconds = 2, double speed = 1}) =>
    TimelineClip(
      id: id,
      sourcePath: '/tmp/$id.mp4',
      sourceStart: Duration.zero,
      sourceEnd: Duration(milliseconds: (seconds * 1000).round()),
      speed: speed,
      label: id,
    );

EditorProject _project(List<TimelineClip> clips, {double transition = 0.3}) =>
    EditorProject(
      id: 'p',
      template: const Template(
        id: 't',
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
        'transition': <String, dynamic>{'type': 'flash', 'duration': transition},
      }),
      clips: clips,
    );

void main() {
  group('TimelineClip maths', () {
    test('speed changes the timeline length but not the source window', () {
      final TimelineClip clip = _clip('a', seconds: 4, speed: 2);
      expect(clip.sourceDuration, const Duration(seconds: 4));
      expect(clip.duration, const Duration(seconds: 2));
    });

    test('maps a timeline offset back to a source timestamp', () {
      final TimelineClip clip = _clip('a', seconds: 4, speed: 2);
      expect(clip.sourceTimeFor(const Duration(seconds: 1)),
          const Duration(seconds: 2));
      // Offsets outside the clip are clamped instead of producing a bad seek.
      expect(clip.sourceTimeFor(const Duration(seconds: 99)),
          const Duration(seconds: 4));
    });

    test('splits at the requested point and keeps both windows continuous', () {
      final TimelineClip clip = _clip('a', seconds: 4);
      final (TimelineClip, TimelineClip) parts =
          clip.splitAt(const Duration(seconds: 1), newId: 'b')!;

      expect(parts.$1.sourceEnd, const Duration(seconds: 1));
      expect(parts.$2.id, 'b');
      expect(parts.$2.sourceStart, const Duration(seconds: 1));
      expect(parts.$2.sourceEnd, clip.sourceEnd);
      expect(parts.$1.duration + parts.$2.duration, clip.duration);
    });

    test('refuses a split that would leave an unusable sliver', () {
      final TimelineClip clip = _clip('a', seconds: 2);
      expect(clip.splitAt(const Duration(milliseconds: 100), newId: 'b'), isNull);
      expect(clip.splitAt(const Duration(milliseconds: 1950), newId: 'b'), isNull);
    });

    test('trim keeps a minimum window even if pushed past the end', () {
      final TimelineClip clip = _clip('a', seconds: 2);
      final TimelineClip trimmed = clip.trimmed(sourceStart: const Duration(seconds: 5));
      expect(trimmed.sourceDuration, greaterThanOrEqualTo(TimelineClip.minDuration));
      expect(trimmed.sourceEnd, greaterThan(trimmed.sourceStart));
    });

    test('speed is clamped to the atempo-safe range', () {
      expect(_clip('a').withSpeed(99).speed, TimelineClip.maxSpeed);
      expect(_clip('a').withSpeed(0.01).speed, TimelineClip.minSpeed);
    });

    test('rotation cycles through the four quarter turns', () {
      TimelineClip clip = _clip('a');
      for (int i = 0; i < 4; i++) {
        clip = clip.rotateClockwise();
      }
      expect(clip.rotationQuarterTurns, 0);
    });
  });

  group('atempo chain', () {
    test('1x needs no filter and 2x is a single step', () {
      expect(atempoFactors(1.0), isEmpty);
      expect(atempoFactors(2.0), <double>[2.0]);
    });

    test('wider speeds are split into factors the filter accepts', () {
      expect(atempoFactors(4.0), <double>[2.0, 2.0]);
      expect(atempoFactors(0.25), <double>[0.5, 0.5]);
      for (final double speed in <double>[0.25, 0.5, 1.5, 3.0, 4.0]) {
        final double product = atempoFactors(speed)
            .fold<double>(1, (double a, double b) => a * b);
        expect(product, closeTo(speed, 0.001), reason: 'atempo product for $speed');
      }
    });
  });

  group('EditorProject timing', () {
    test('transitions overlap clips, so total length is not the sum', () {
      final EditorProject project =
          _project(<TimelineClip>[_clip('a'), _clip('b')]);
      expect(project.transitionDuration, const Duration(milliseconds: 300));
      expect(project.duration, const Duration(milliseconds: 3700));
      expect(project.clipStartAt(1), const Duration(milliseconds: 1700));
    });

    test('a transition longer than half the shortest clip is clamped', () {
      final EditorProject project = _project(
        <TimelineClip>[_clip('a', seconds: 0.4), _clip('b', seconds: 2)],
        transition: 3,
      );
      expect(project.transitionDuration, const Duration(milliseconds: 200));
      expect(project.duration.inMilliseconds, greaterThan(0));
    });

    test('one clip has no transition', () {
      final EditorProject project = _project(<TimelineClip>[_clip('a')]);
      expect(project.transitionDuration, Duration.zero);
      expect(project.duration, const Duration(seconds: 2));
    });

    test('locate finds the clip and the offset inside it', () {
      final EditorProject project =
          _project(<TimelineClip>[_clip('a'), _clip('b'), _clip('c')]);
      final (int, Duration) hit = project.locate(const Duration(milliseconds: 2500))!;
      expect(hit.$1, 1);
      expect(hit.$2, const Duration(milliseconds: 800));
    });
  });

  group('EditorProject edits', () {
    test('split replaces one clip with two and keeps the total length', () {
      final EditorProject project = _project(<TimelineClip>[_clip('a', seconds: 4)]);
      final EditorProject split =
          project.splitAt(const Duration(seconds: 2), newId: 'b');

      expect(split.clips, hasLength(2));
      // One transition now overlaps, so the film gets slightly shorter —
      // exactly as it will after export.
      expect(split.duration, const Duration(milliseconds: 3700));
    });

    test('split away from a clip is a no-op (same instance)', () {
      final EditorProject project = _project(<TimelineClip>[_clip('a', seconds: 2)]);
      expect(
        identical(project.splitAt(const Duration(seconds: 9), newId: 'x'), project),
        isTrue,
      );
    });

    test('remove and move keep the remaining clips', () {
      final EditorProject project = _project(
        <TimelineClip>[_clip('a'), _clip('b'), _clip('c')],
      );
      expect(project.removeClip('b').clips.map((TimelineClip c) => c.id),
          <String>['a', 'c']);
      expect(project.moveClip('c', -1).clips.map((TimelineClip c) => c.id),
          <String>['a', 'c', 'b']);
      // Moving past the start is ignored rather than throwing.
      expect(project.moveClip('a', -1).clips.first.id, 'a');
    });
  });

  group('ExportSettings', () {
    test('the default export is 1080p60 as the brief asks', () {
      expect(ExportSettings.hd1080p60.width, 1920);
      expect(ExportSettings.hd1080p60.height, 1080);
      expect(ExportSettings.hd1080p60.fps, 60);
      expect(ExportSettings.hd1080p60.label, '1080p60');
      expect(ExportSettings.uhd4k60.is4K, isTrue);
    });

    test('a template preset maps into the editor export', () {
      const ExportPreset preset = ExportPreset(
        width: 1920,
        height: 1080,
        fps: 24,
        bitrateKbps: 12000,
        audioBitrateKbps: 192,
      );
      final ExportSettings settings = ExportSettings.fromPreset(preset);
      expect(settings.fps, 24);
      expect(settings.label, '1080p24');
    });
  });

  group('adding gallery clips in the editor', () {
    test('appends up to the template limit and reports what landed', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final EditorProjectNotifier editor =
          container.read(editorProjectProvider.notifier);
      final EditorProject seeded = _project(<TimelineClip>[_clip('a')]);
      editor.start(
        template: seeded.template,
        manifest: seeded.manifest,
        clips: seeded.clips,
      );

      final List<TimelineClip> added = editor.addClips(<TimelineClip>[
        _clip('b'),
        _clip('c'),
        _clip('d'),
        _clip('e'),
        _clip('f'),
        _clip('g'),
      ]);

      // maxClips is 5 and one clip is already on the timeline.
      expect(added.map((TimelineClip c) => c.id), <String>['b', 'c', 'd', 'e']);
      expect(container.read(editorProjectProvider)!.clips.length, 5);

      // A full timeline refuses more instead of silently dropping them.
      expect(editor.addClips(<TimelineClip>[_clip('h')]), isEmpty);
      expect(container.read(editorProjectProvider)!.clips.length, 5);
    });

    test('adding nothing keeps the timeline as it was', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);

      final EditorProjectNotifier editor =
          container.read(editorProjectProvider.notifier);
      final EditorProject seeded = _project(<TimelineClip>[_clip('a')]);
      editor.start(
        template: seeded.template,
        manifest: seeded.manifest,
        clips: seeded.clips,
      );

      expect(editor.addClips(const <TimelineClip>[]), isEmpty);
      expect(container.read(editorProjectProvider)!.clips.single.id, 'a');
    });
  });
}
