import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinematic_editor/core/platform/voice_recorder.dart';
import 'package:cinematic_editor/core/theme/theme.dart';
import 'package:cinematic_editor/core/video/video_render_service.dart';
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

class _FakeRecorder implements VoiceRecorder {
  _FakeRecorder({this.allowed = true});

  final bool allowed;
  bool started = false;
  bool cancelled = false;
  bool disposed = false;

  @override
  Future<bool> hasPermission({bool request = true}) async => allowed;

  @override
  Future<void> start() async {
    started = true;
  }

  @override
  Future<String?> stop() async => '/tmp/take.m4a';

  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

class _FakeService extends VideoRenderService {
  @override
  Future<Duration?> durationOf(String path) async => const Duration(seconds: 3);
}

const EditorLaunch _launch = EditorLaunch(
  template: Template(
    id: 'kgf_action',
    name: 'KGF Action Look',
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
  manifest: TemplateManifest(
    version: 1,
    clips: ClipRule(min: 1, max: 5, maxSecondsPerClip: 3),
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
    music: null,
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

Future<_FakeRecorder> _openRecorder(
  WidgetTester tester, {
  bool allowed = true,
}) async {
  final _FakeRecorder recorder = _FakeRecorder(allowed: allowed);
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        templateRepositoryProvider.overrideWithValue(_Templates()),
        courseRepositoryProvider.overrideWithValue(_Courses()),
        voiceRecorderProvider.overrideWithValue(recorder),
        videoRenderServiceProvider.overrideWithValue(_FakeService()),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const TimelineEditorScreen(launch: _launch),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));

  final Finder audioTool = find.byIcon(Icons.volume_up_outlined);
  await tester.ensureVisible(audioTool);
  await tester.pump();
  await tester.tap(audioTool);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));

  final Finder record =
      find.byKey(const ValueKey<String>('audio_record_voiceover'));
  await tester.ensureVisible(record);
  await tester.pump();
  await tester.tap(record);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return recorder;
}

EditorProject? _project(WidgetTester tester) {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(TimelineEditorScreen)),
  );
  return container.read(editorProjectProvider);
}

void main() {
  testWidgets('recording a take adds a voiceover layer at the playhead', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _FakeRecorder recorder = await _openRecorder(tester);

    expect(recorder.started, isTrue);
    expect(find.byKey(const ValueKey<String>('voiceover_timer')),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('voiceover_stop')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final List<AudioTrack> spoken =
        _project(tester)!.audioTracksOf(AudioTrackKind.voiceover);
    expect(spoken, hasLength(1));
    expect(spoken.single.label, 'Voiceover 1');
    expect(spoken.single.start, Duration.zero);
    expect(spoken.single.length, const Duration(seconds: 3));
    // Back on the Audio sheet, the new layer is listed.
    expect(find.text('Voiceover 1'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('without microphone permission the sheet explains and adds nothing', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _FakeRecorder recorder = await _openRecorder(tester, allowed: false);

    expect(recorder.started, isFalse);
    expect(find.byKey(const ValueKey<String>('voiceover_denied')),
        findsOneWidget);
    expect(_project(tester)!.audioTracks, isEmpty);

    await tester.tap(find.text('Close'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey<String>('voiceover_denied')), findsNothing);
    semantics.dispose();
  });

  testWidgets('cancelling a take throws it away', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    final _FakeRecorder recorder = await _openRecorder(tester);

    await tester.tap(find.byKey(const ValueKey<String>('voiceover_cancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(recorder.cancelled, isTrue);
    expect(_project(tester)!.audioTracks, isEmpty);
    semantics.dispose();
  });
}
