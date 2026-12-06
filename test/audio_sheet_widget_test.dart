import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinematic_editor/core/theme/theme.dart';
import 'package:cinematic_editor/domain/entities/audio_track.dart';
import 'package:cinematic_editor/domain/entities/course.dart';
import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';
import 'package:cinematic_editor/domain/repositories/course_repository.dart';
import 'package:cinematic_editor/domain/repositories/template_repository.dart';
import 'package:cinematic_editor/presentation/providers/content_providers.dart';
import 'package:cinematic_editor/presentation/providers/editor_providers.dart';
import 'package:cinematic_editor/presentation/screens/editor/timeline_editor_screen.dart';

class _Templates implements TemplateRepository {
  @override
  Stream<List<Template>> watchTemplates({TemplateCategory? category}) =>
      Stream<List<Template>>.value(const <Template>[]);

  @override
  Future<Template?> findById(String id) async => null;

  @override
  Future<TemplateManifest> loadManifest(Template template) async =>
      throw const ManifestUnavailableException('test');
}

class _Courses implements CourseRepository {
  @override
  Stream<List<Course>> watchCourses() =>
      Stream<List<Course>>.value(const <Course>[]);

  @override
  Stream<List<Lesson>> watchLessons(String courseId) =>
      Stream<List<Lesson>>.value(const <Lesson>[]);

  @override
  Future<Course?> findById(String id) async => null;
}

const EditorLaunch _launch = EditorLaunch(
  template: Template(
    id: 'kgf_action',
    name: 'KGF Action Look',
    slug: 'kgf_action',
    category: TemplateCategory.action,
    description: '',
    isPremium: false,
    minClips: 2,
    maxClips: 5,
    manifestPath: 'templates/kgf_action/v1/manifest.json',
    downloadCount: 0,
    order: 1,
    tags: <String>[],
  ),
  manifest: TemplateManifest(
    version: 1,
    clips: ClipRule(min: 2, max: 5, maxSecondsPerClip: 3),
    grade: GradeRule(
      lutPath: null,
      lutMix: 1,
      contrast: 1,
      saturation: 1,
      brightness: 0,
      vignette: false,
    ),
    transition: TransitionRule(type: 'flash', duration: 0.3),
    timing: TimingRule(speed: 1, beatPerClip: 2.4),
    sfx: <SfxCue>[],
    title: TitleRule(
      styleId: 'bold_condensed',
      defaultText: '',
      fontSizeRatio: 0.075,
      position: TitlePosition.lowerThird,
    ),
    music: MusicRule(file: 'music/score.m4a', gain: 0.35),
    export: ExportPreset(
      width: 1920,
      height: 1080,
      fps: 30,
      bitrateKbps: 12000,
      audioBitrateKbps: 192,
    ),
  ),
  clips: <TimelineClip>[
    TimelineClip(
      id: 'a',
      sourcePath: '/tmp/a.mp4',
      sourceStart: Duration.zero,
      sourceEnd: Duration(seconds: 2),
    ),
    TimelineClip(
      id: 'b',
      sourcePath: '/tmp/b.mp4',
      sourceStart: Duration.zero,
      sourceEnd: Duration(seconds: 2),
    ),
  ],
);

Widget _app(Widget home) {
  return ProviderScope(
    overrides: [
      templateRepositoryProvider.overrideWithValue(_Templates()),
      courseRepositoryProvider.overrideWithValue(_Courses()),
    ],
    child: MaterialApp(theme: buildAppTheme(), home: home),
  );
}

Future<void> _openEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(const TimelineEditorScreen(launch: _launch)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

EditorProject? _project(WidgetTester tester) {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(TimelineEditorScreen)),
  );
  return container.read(editorProjectProvider);
}

Future<void> _openAudio(WidgetTester tester) async {
  final Finder audio = find.text('Audio');
  await tester.ensureVisible(audio);
  await tester.pump();
  await tester.tap(audio);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('the Audio tool opens the mixer with the selected clip', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _openAudio(tester);

    // The tool label and the sheet title both read "Audio".
    expect(find.text('Audio'), findsNWidgets(2));
    expect(find.text('ORIGINAL SOUND'), findsOneWidget);
    expect(find.text('Clip 1 of 2'), findsOneWidget);
    // The three ways to add sound are offered.
    expect(find.byKey(const ValueKey<String>('audio_add_music')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('audio_add_voiceover')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('audio_add_sfx')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the clip slider and Mute change the clip’s own level', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _openAudio(tester);

    await tester.drag(
      find.byKey(const ValueKey<String>('audio_clip_volume')),
      const Offset(-120, 0),
    );
    await tester.pump();
    expect(_project(tester)!.clips.first.volume, lessThan(1.0));
    // Only the selected clip moves.
    expect(_project(tester)!.clips.last.volume, 1.0);

    await tester.tap(find.text('Mute clip'));
    await tester.pump();
    expect(_project(tester)!.clips.first.isMuted, isTrue);
    expect(_project(tester)!.hasOriginalSound, isTrue); // the second clip still plays
    expect(find.text('Restore clip'), findsOneWidget);

    await tester.tap(find.text('Restore clip'));
    await tester.pump();
    expect(_project(tester)!.clips.first.volume, 1.0);
    semantics.dispose();
  });

  testWidgets('a layer can be levelled and removed from the sheet', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);

    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TimelineEditorScreen)),
    );
    container.read(editorProjectProvider.notifier).putAudioTrack(
          const AudioTrack(
            id: 'bed',
            path: '/tmp/bed.m4a',
            kind: AudioTrackKind.music,
            gain: 0.5,
            length: Duration(seconds: 8),
            label: 'bed.m4a',
          ),
        );
    await tester.pump();

    await _openAudio(tester);
    expect(find.text('bed.m4a'), findsOneWidget);
    expect(find.textContaining('starts 0:00'), findsOneWidget);

    await tester.drag(
      find.byKey(const ValueKey<String>('audio_gain_bed')),
      const Offset(-100, 0),
    );
    await tester.pump();
    expect(_project(tester)!.audioTrackById('bed')!.gain, lessThan(0.5));

    await tester.tap(
      find.byKey(const ValueKey<String>('audio_remove_bed')),
    );
    await tester.pump();
    expect(_project(tester)!.audioTracks, isEmpty);
    expect(find.text('bed.m4a'), findsNothing);
    semantics.dispose();
  });
}
