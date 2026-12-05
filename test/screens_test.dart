import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinematic_editor/core/theme/theme.dart';
import 'package:cinematic_editor/domain/entities/course.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';
import 'package:cinematic_editor/domain/repositories/course_repository.dart';
import 'package:cinematic_editor/domain/repositories/template_repository.dart';
import 'package:cinematic_editor/presentation/providers/content_providers.dart';
import 'package:cinematic_editor/presentation/screens/editor/timeline_editor_screen.dart';
import 'package:cinematic_editor/presentation/screens/home/home_screen.dart';

class _Templates implements TemplateRepository {
  _Templates(this.templates);

  final List<Template> templates;

  @override
  Stream<List<Template>> watchTemplates({TemplateCategory? category}) =>
      Stream<List<Template>>.value(templates);

  @override
  Future<Template?> findById(String id) async => null;

  @override
  Future<TemplateManifest> loadManifest(Template template) async =>
      throw const ManifestUnavailableException('test');
}

class _Courses implements CourseRepository {
  _Courses(this.courses);

  final List<Course> courses;

  @override
  Stream<List<Course>> watchCourses() => Stream<List<Course>>.value(courses);

  @override
  Stream<List<Lesson>> watchLessons(String courseId) =>
      Stream<List<Lesson>>.value(const <Lesson>[]);

  @override
  Future<Course?> findById(String id) async => null;
}

const Template _kgf = Template(
  id: 'kgf_action',
  name: 'KGF Action Look',
  slug: 'kgf_action',
  category: TemplateCategory.action,
  description: 'Teal shadows, amber highlights.',
  isPremium: true,
  minClips: 4,
  maxClips: 5,
  manifestPath: 'templates/kgf_action/v1/manifest.json',
  downloadCount: 0,
  order: 1,
  tags: <String>['action'],
);

const Course _course = Course(
  id: 'c1',
  title: 'Action Editing in 6 Weeks',
  description: 'Cut like a blockbuster.',
  level: CourseLevel.intermediate,
  isPremium: false,
  lessonCount: 12,
  order: 1,
  tags: <String>['action'],
  language: 'hi',
);

Widget _app(Widget home, {List<Template>? templates, List<Course>? courses}) {
  return ProviderScope(
    overrides: [
      templateRepositoryProvider.overrideWithValue(
        _Templates(templates ?? <Template>[_kgf]),
      ),
      courseRepositoryProvider.overrideWithValue(
        _Courses(courses ?? <Course>[_course]),
      ),
    ],
    child: MaterialApp(theme: buildAppTheme(), home: home),
  );
}

/// A 390x1200 phone surface: the course list sits below a 300px rail, and the
/// default 800x600 test window would leave it unbuilt (slivers are lazy).
void _phoneSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 3600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('home shows the template rail and the course list',
      (WidgetTester tester) async {
    _phoneSurface(tester);
    await tester.pumpWidget(_app(const HomeScreen()));
    await tester.pumpAndSettle();

    expect(find.text('KGF Action Look'), findsOneWidget);
    expect(find.text('4–5 clips'), findsOneWidget);
    expect(find.text('PRO'), findsOneWidget);
    expect(find.text('Action Editing in 6 Weeks'), findsOneWidget);
    expect(find.text('Intermediate · 12 lessons'), findsOneWidget);
  });

  testWidgets('home explains an empty backend instead of showing a blank rail',
      (WidgetTester tester) async {
    _phoneSurface(tester);
    await tester.pumpWidget(
      _app(const HomeScreen(), templates: <Template>[], courses: <Course>[]),
    );
    await tester.pumpAndSettle();

    expect(find.text('No templates yet'), findsOneWidget);
    expect(find.text('No courses yet'), findsOneWidget);
  });

  testWidgets('editor renders the timeline canvas and the tool bar',
      (WidgetTester tester) async {
    const EditorLaunch launch = EditorLaunch(
      template: _kgf,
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

    _phoneSurface(tester);
    await tester.pumpWidget(_app(const TimelineEditorScreen(launch: launch)));
    // The monitor keeps a spinner while it cannot open the (missing) source
    // file, so pumpAndSettle would never settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('Split'), findsOneWidget);
    expect(find.text('Export'), findsOneWidget);
    // 2 clips x 2s minus one 0.3s crossfade.
    expect(find.textContaining('0:03'), findsWidgets);
  });
}
