import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinematic_editor/core/theme/theme.dart';
import 'package:cinematic_editor/domain/entities/course.dart';
import 'package:cinematic_editor/domain/entities/sticker_overlay.dart';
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

/// The sticker as the monitor draws it, matched on the bundled asset path.
Finder _stickerImage(String asset) => find.byWidgetPredicate(
      (Widget widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == asset,
    );

/// Reads the live sticker list out of the editor's provider, so assertions are
/// about the document that gets rendered, not about the widgets.
List<StickerOverlay> _stickers(WidgetTester tester) {
  final ProviderContainer container = ProviderScope.containerOf(
    tester.element(find.byType(TimelineEditorScreen)),
  );
  return container.read(editorProjectProvider)?.stickers ??
      const <StickerOverlay>[];
}

Future<void> _addStar(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.emoji_emotions_outlined));
  await tester.pump();
  await _closeSheet(tester);

  await tester.tap(find.bySemanticsLabel('Sticker Star'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  // The "Star added" snack bar covers the toolbar for four seconds; let it go
  // so the next tap reaches the tool and not the toast.
  for (int i = 0; i < 6; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  testWidgets('the Sticker tool places art the monitor draws', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);

    await _addStar(tester);

    final List<StickerOverlay> stickers = _stickers(tester);
    expect(stickers.length, 1);
    expect(stickers.single.asset, 'assets/stickers/star.png');
    // Placed at the playhead, which starts at zero, for three seconds.
    expect(stickers.single.start, Duration.zero);
    expect(stickers.single.duration, const Duration(seconds: 3));

    // Drawn on the monitor from the same bundled PNG the export unpacks.
    expect(_stickerImage('assets/stickers/star.png'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('dragging a sticker on the video repositions it', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _addStar(tester);

    final StickerOverlay before = _stickers(tester).single;
    expect(before.x, 0.5);
    expect(before.y, 0.5);

    // Right and up: the drag is a gesture on the sticker itself.
    await tester.drag(
      _stickerImage('assets/stickers/star.png'),
      const Offset(40, -30),
    );
    await tester.pump();

    final StickerOverlay after = _stickers(tester).single;
    expect(after.x, greaterThan(0.5));
    expect(after.y, lessThan(before.y));
    semantics.dispose();
  });

  testWidgets('S, M and L set the sticker size the export renders', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _addStar(tester);

    // A new sticker starts at the medium preset.
    expect(_stickers(tester).single.scaleRatio, StickerOverlay.presetScales[1]);

    await tester.tap(find.byIcon(Icons.emoji_emotions_outlined));
    await tester.pump();
    await _closeSheet(tester);

    // The sheet shows the selected sticker and its size row.
    expect(find.text('S'), findsOneWidget);
    await tester.tap(find.text('L'));
    await tester.pump();
    expect(_stickers(tester).single.scaleRatio, StickerOverlay.presetScales[2]);

    await tester.tap(find.text('S'));
    await tester.pump();
    expect(_stickers(tester).single.scaleRatio, StickerOverlay.presetScales[0]);
    semantics.dispose();
  });

  testWidgets('Remove deletes the selected sticker from the document', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await _openEditor(tester);
    await _addStar(tester);
    expect(_stickers(tester).length, 1);

    await tester.tap(find.byIcon(Icons.emoji_emotions_outlined));
    await tester.pump();
    await _closeSheet(tester);

    await tester.tap(find.text('Remove'));
    await tester.pump();
    expect(_stickers(tester), isEmpty);

    // The picker still shows the art itself, so close it before checking that
    // nothing is left drawn over the video.
    await tester.tap(find.byIcon(Icons.close_rounded));
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(_stickerImage('assets/stickers/star.png'), findsNothing);
    semantics.dispose();
  });
}
