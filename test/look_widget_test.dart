import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinematic_editor/core/theme/theme.dart';
import 'package:cinematic_editor/domain/entities/course.dart';
import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/look.dart';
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

Widget _app(Widget home) {
  return ProviderScope(
    overrides: [
      templateRepositoryProvider.overrideWithValue(_Templates()),
      courseRepositoryProvider.overrideWithValue(_Courses()),
    ],
    child: MaterialApp(theme: buildAppTheme(), home: home),
  );
}

/// The monitor keeps a spinner while it cannot open the (missing) source file,
/// so these tests pump fixed durations instead of settling.
Future<void> _openEditor(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(const TimelineEditorScreen(launch: _launch)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Reads the live document, so the assertions are about what the export would
/// render rather than about the widgets on screen.
EditorProject? _project(WidgetTester tester) {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(TimelineEditorScreen)),
  );
  return container.read(editorProjectProvider);
}

Future<void> _openLookSheet(WidgetTester tester) async {
  final Finder look = find.byIcon(Icons.filter_vintage_outlined);
  // The tool row scrolls, and Look sits past the right edge on a narrow phone.
  await tester.ensureVisible(look);
  await tester.pump();
  await tester.tap(look);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('the Look tool opens the sheet and a card sets the look', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);

    expect(_project(tester)!.look, isNull);
    await _openLookSheet(tester);

    expect(find.text('Looks'), findsOneWidget);
    // Every bundled look is offered, next to Original. The strip is lazy, so
    // the last ones need a scroll to exist.
    expect(find.text('Original'), findsOneWidget);
    expect(find.text('Ember'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('Noir'),
      find.byType(ListView),
      const Offset(-120, 0),
    );
    await tester.pump();
    expect(find.text('Noir'), findsOneWidget);
    await tester.dragUntilVisible(
      find.text('Ember'),
      find.byType(ListView),
      const Offset(120, 0),
    );
    await tester.pump();
    expect(find.text('Ember'), findsOneWidget);

    await tester.tap(find.text('Ember'));
    await tester.pump();

    final Look look = _project(tester)!.look!;
    expect(look.preset.id, 'look_ember');
    expect(look.intensity, 1.0);
    expect(find.textContaining('Rust shadows'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the strength slider dials the chosen look down', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _openLookSheet(tester);
    await tester.tap(find.text('Frost'));
    await tester.pump();

    final Slider slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.onChanged, isNotNull);

    // A flick to the left of the track: the look stays, weaker.
    await tester.drag(find.byType(Slider), const Offset(-80, 0));
    await tester.pump();

    final Look look = _project(tester)!.look!;
    expect(look.preset.id, 'look_frost');
    expect(look.intensity, lessThan(1.0));
    expect(look.intensity, greaterThanOrEqualTo(0.0));
    semantics.dispose();
  });

  testWidgets('Remove look clears it and takes the slider with it', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _openLookSheet(tester);

    // With no look there is nothing to dial.
    Slider slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.onChanged, isNull);
    expect(find.text('—'), findsOneWidget);

    await tester.tap(find.text('Ember'));
    await tester.pump();
    expect(_project(tester)!.look!.preset.id, 'look_ember');

    await tester.tap(find.text('Remove look'));
    await tester.pump();

    expect(_project(tester)!.look, isNull);
    expect(find.text('Remove look'), findsNothing);
    slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.onChanged, isNull);

    // Original is the selected card again.
    await tester.tap(find.text('Original'));
    await tester.pump();
    expect(_project(tester)!.look, isNull);
    semantics.dispose();
  });
}
