import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinematic_editor/core/theme/theme.dart';
import 'package:cinematic_editor/domain/entities/course.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/text_overlay.dart';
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
  Stream<List<Course>> watchCourses() => Stream<List<Course>>.value(
        const <Course>[],
      );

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

void _phoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// The monitor keeps a spinner while it cannot open the (missing) source file,
/// so these tests pump fixed durations instead of settling.
Future<void> _openEditor(WidgetTester tester) async {
  _phoneSurface(tester);
  await tester.pumpWidget(_app(const TimelineEditorScreen(launch: _launch)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _closeSheet(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('the Text tool writes text the monitor draws', (
    WidgetTester tester,
  ) async {
    await _openEditor(tester);

    await tester.tap(find.text('Text'));
    await tester.pump();
    await _closeSheet(tester);

    expect(find.text('Type your text'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'GOOD MORNING');
    await tester.pump();

    // Two copies on the monitor (stroke under fill) plus the field's own text.
    expect(find.text('GOOD MORNING'), findsWidgets);
  });

  testWidgets('colour, size and length are applied to the overlay', (
    WidgetTester tester,
  ) async {
    await _openEditor(tester);
    await tester.tap(find.text('Text'));
    await tester.pump();
    await _closeSheet(tester);
    await tester.enterText(find.byType(TextField), 'CUT');
    await tester.pump();

    await tester.tap(find.text('L'));
    await tester.pump();

    final TextOverlay large = _currentOverlay(tester)!;
    expect(large.sizeRatio, 0.12);

    await tester.tap(find.text('2s'));
    await tester.pump();
    expect(_currentOverlay(tester)!.duration, const Duration(seconds: 2));

    // 5 s would run past the end: the window stops at the last frame, which
    // here is 2 + 2 clips minus one 0.3 s crossfade.
    await tester.tap(find.text('5s'));
    await tester.pump();
    final TextOverlay clamped = _currentOverlay(tester)!;
    expect(clamped.end, const Duration(milliseconds: 3700));
    expect(clamped.visibleAt(const Duration(seconds: 2)), isTrue);
  });

  testWidgets('dragging the text on the video repositions it', (
    WidgetTester tester,
  ) async {
    await _openEditor(tester);
    await tester.tap(find.text('Text'));
    await tester.pump();
    await _closeSheet(tester);
    await tester.enterText(find.byType(TextField), 'DRAG ME');
    await tester.pump();

    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final TextOverlay before = _currentOverlay(tester)!;
    expect(before.x, 0.5);

    // Right and up: the drag is a gesture on the caption itself.
    final Finder caption = find
        .ancestor(
          of: find.text('DRAG ME').first,
          matching: find.byType(GestureDetector),
        )
        .first;
    await tester.drag(caption, const Offset(40, -30));
    await tester.pump();

    final TextOverlay after = _currentOverlay(tester)!;
    expect(after.x, greaterThan(0.5));
    expect(after.y, lessThan(before.y));
  });

  testWidgets('an overlay with no text is pruned when the sheet closes', (
    WidgetTester tester,
  ) async {
    await _openEditor(tester);

    await tester.tap(find.text('Text'));
    await tester.pump();
    await _closeSheet(tester);

    // No typing: closing must leave the document exactly as it was.
    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Type your text'), findsNothing);
    expect(_currentOverlay(tester), isNull);
  });
}

/// Reads the live overlay back out of the editor's provider, so the assertions
/// are about the document that gets rendered, not about the widgets.
TextOverlay? _currentOverlay(WidgetTester tester) {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(TimelineEditorScreen)),
  );
  final List<TextOverlay> overlays =
      container.read(editorProjectProvider)?.overlays ?? const <TextOverlay>[];
  return overlays.isEmpty ? null : overlays.last;
}
