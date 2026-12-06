import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinematic_editor/core/theme/theme.dart';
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
import 'package:cinematic_editor/presentation/screens/editor/widgets/timeline_painter.dart';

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

TimelineClip _clip(String id) => TimelineClip(
      id: id,
      sourcePath: '/tmp/$id.mp4',
      sourceStart: Duration.zero,
      sourceEnd: const Duration(seconds: 2),
      label: id,
    );

final EditorLaunch _launch = EditorLaunch(
  template: const Template(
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
    clips: const ClipRule(min: 2, max: 5, maxSecondsPerClip: 3),
    grade: const GradeRule(
      lutPath: null,
      lutMix: 1,
      contrast: 1,
      saturation: 1,
      brightness: 0,
      vignette: false,
    ),
    transition: const TransitionRule(type: 'fade', duration: 0.3),
    timing: const TimingRule(speed: 1, beatPerClip: 2.4),
    sfx: const <SfxCue>[],
    title: const TitleRule(
      styleId: 'bold_condensed',
      defaultText: '',
      fontSizeRatio: 0.075,
      position: TitlePosition.lowerThird,
    ),
    music: null,
    export: const ExportPreset(
      width: 1920,
      height: 1080,
      fps: 30,
      bitrateKbps: 12000,
      audioBitrateKbps: 192,
    ),
  ),
  clips: <TimelineClip>[_clip('a'), _clip('b'), _clip('c')],
);

Widget _app(Widget home) => ProviderScope(
      overrides: [
        templateRepositoryProvider.overrideWithValue(_Templates()),
        courseRepositoryProvider.overrideWithValue(_Courses()),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: home),
    );

Future<void> _openEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(TimelineEditorScreen(launch: _launch)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

EditorProject? _project(WidgetTester tester) {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(TimelineEditorScreen)),
  );
  return container.read(editorProjectProvider);
}

/// Where the timeline painter sits on screen, so a tap can land on a join the
/// way a finger would.
Rect _timelineRect(WidgetTester tester) {
  final Finder paint = find.byWidgetPredicate(
    (Widget widget) => widget is CustomPaint && widget.painter is TimelinePainter,
  );
  return tester.getRect(paint.first);
}

/// Taps the marker at the join after clip [index]; the editor's default zoom is
/// 48 px per second.
Future<void> _tapJoin(WidgetTester tester, int index) async {
  final EditorProject project = _project(tester)!;
  final double seconds =
      project.joinCenterAt(index).inMicroseconds / Duration.microsecondsPerSecond;
  final Rect rect = _timelineRect(tester);
  await tester.tapAt(rect.topLeft + Offset(seconds * 48, 18));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('tapping the gap between two clips opens that transition', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);

    expect(_project(tester)!.transitions, isEmpty);
    expect(_project(tester)!.transitionTypeAtJoin(0), 'fade');

    await _tapJoin(tester, 0);

    expect(find.text('Transition'), findsOneWidget);
    expect(find.textContaining('a → b'), findsOneWidget);
    expect(find.textContaining('template default'), findsOneWidget);
    expect(find.text('Zoom'), findsOneWidget);
    expect(find.textContaining('0.30 s'), findsWidgets);
    semantics.dispose();
  });

  testWidgets('picking a type and dialling the length changes that gap only', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _tapJoin(tester, 0);

    await tester.tap(find.text('Zoom'));
    await tester.pump();

    EditorProject project = _project(tester)!;
    expect(project.transitionTypeAtJoin(0), 'zoomin');
    expect(project.transitionOverrideAt(0)!.seconds, 0.3);
    // The second gap is untouched.
    expect(project.transitionOverrideAt(1), isNull);
    expect(project.transitionTypeAtJoin(1), 'fade');

    // Flick the duration slider to the right; the gap's own length follows.
    await tester.drag(find.byType(Slider), const Offset(80, 0));
    await tester.pump();

    project = _project(tester)!;
    final double seconds = project.transitionOverrideAt(0)!.seconds;
    expect(seconds, greaterThan(0.3));
    expect(seconds, lessThanOrEqualTo(1.0));
    // Three 2-second clips, minus the two overlaps.
    expect(
      project.duration,
      Duration(
        microseconds: 6000000 -
            (project.transitionAtJoin(0).inMicroseconds +
                project.transitionAtJoin(1).inMicroseconds),
      ),
    );
    semantics.dispose();
  });

  testWidgets('Apply to all gaps takes the type everywhere', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _tapJoin(tester, 1);

    await tester.tap(find.text('Slide'));
    await tester.pump();
    await tester.tap(find.text('Apply to all gaps'));
    await tester.pump();

    final EditorProject project = _project(tester)!;
    expect(project.transitionTypeAtJoin(0), 'slideleft');
    expect(project.transitionTypeAtJoin(1), 'slideleft');
    expect(project.transitions, hasLength(2));

    // Removing the override puts the gap back on the template's transition.
    await tester.tap(find.text('Template default'));
    await tester.pump();
    expect(_project(tester)!.transitionOverrideAt(1), isNull);
    semantics.dispose();
  });

  testWidgets('a tap away from a marker still seeks', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);

    final Rect rect = _timelineRect(tester);
    // 0.4 s into the first clip — well clear of the join at 1.85 s.
    await tester.tapAt(rect.topLeft + Offset(0.4 * 48, 18));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Transition'), findsNothing);
    expect(
      _project(tester)!.transitions,
      isEmpty,
      reason: 'seeking must not touch the document',
    );
    semantics.dispose();
  });
}
