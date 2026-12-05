import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cinematic_editor/core/firebase/firebase_bootstrap.dart';
import 'package:cinematic_editor/core/theme/theme.dart';
import 'package:cinematic_editor/domain/entities/course.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/repositories/course_repository.dart';
import 'package:cinematic_editor/domain/repositories/template_repository.dart';
import 'package:cinematic_editor/presentation/providers/content_providers.dart';
import 'package:cinematic_editor/presentation/screens/backend_status/backend_status_screen.dart';

/// Returns a fresh stream per call, the way a real repository does, so a
/// rebuild (or Retry) never re-listens to a single-subscription stream.
class _FakeTemplateRepository implements TemplateRepository {
  _FakeTemplateRepository({this.templates = const <Template>[], this.error});

  final List<Template> templates;
  final Object? error;

  @override
  Stream<List<Template>> watchTemplates({TemplateCategory? category}) =>
      error != null
      ? Stream<List<Template>>.error(error!)
      : Stream<List<Template>>.value(templates);

  @override
  Future<Template?> findById(String id) async => null;

  @override
  Future<TemplateManifest> loadManifest(Template template) async =>
      throw const ManifestUnavailableException('test');
}

class _FakeCourseRepository implements CourseRepository {
  _FakeCourseRepository({this.courses = const <Course>[]});

  final List<Course> courses;

  @override
  Stream<List<Course>> watchCourses() => Stream<List<Course>>.value(courses);

  @override
  Stream<List<Lesson>> watchLessons(String courseId) =>
      Stream<List<Lesson>>.value(const <Lesson>[]);

  @override
  Future<Course?> findById(String id) async => null;
}

Widget _screen({
  required FirebaseBootstrapResult status,
  List<Template> templates = const <Template>[],
  List<Course> courses = const <Course>[],
  Object? templateError,
}) {
  return ProviderScope(
    overrides: [
      firebaseStatusProvider.overrideWithValue(status),
      templateRepositoryProvider.overrideWithValue(
        _FakeTemplateRepository(templates: templates, error: templateError),
      ),
      courseRepositoryProvider.overrideWithValue(
        _FakeCourseRepository(courses: courses),
      ),
    ],
    child: MaterialApp(
      theme: buildAppTheme(),
      home: const BackendStatusScreen(),
    ),
  );
}

void main() {
  testWidgets('status screen reports an unlinked Firebase project', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          firebaseStatusProvider.overrideWithValue(
            const FirebaseBootstrapResult(FirebaseStatus.notConfigured),
          ),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const BackendStatusScreen(),
        ),
      ),
    );

    expect(find.text('Firebase not linked yet'), findsOneWidget);
    // The setup checklist must name the exact command, not a vague hint.
    expect(find.textContaining('flutterfire configure'), findsOneWidget);
  });

  testWidgets('a failed Firebase start shows the reason and the setup steps', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        status: const FirebaseBootstrapResult(
          FirebaseStatus.failed,
          message: 'core/not-initialized',
        ),
      ),
    );

    expect(find.text('Firebase failed to start'), findsOneWidget);
    expect(find.text('Details: core/not-initialized'), findsOneWidget);
    expect(find.textContaining('flutterfire configure'), findsOneWidget);
  });

  testWidgets('live content counts templates and courses from Firestore', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        status: const FirebaseBootstrapResult(FirebaseStatus.ready),
        templates: <Template>[_kgf],
        courses: <Course>[_course],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('KGF Action Look'), findsOneWidget);
    expect(find.text('Action · 4–5 clips'), findsOneWidget);
    expect(find.text('PRO'), findsOneWidget);
    expect(find.text('Action Editing in 6 Weeks'), findsOneWidget);
    expect(find.text('12 lessons'), findsOneWidget);
    // One template and one course, so the digit 1 appears in both stat tiles.
    expect(find.text('1'), findsNWidgets(2));
  });

  testWidgets('an empty, seeded-less backend tells the user to run the seed', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _screen(status: const FirebaseBootstrapResult(FirebaseStatus.ready)),
    );
    await tester.pumpAndSettle();

    expect(find.text('0'), findsNWidgets(2));
    expect(find.text('run the seed script'), findsNWidgets(2));
  });

  testWidgets('a Firestore failure shows the error and a Retry control', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      _screen(
        status: const FirebaseBootstrapResult(FirebaseStatus.ready),
        templateError: Exception('permission-denied'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not read Firestore'), findsOneWidget);
    expect(find.text('Exception: permission-denied'), findsOneWidget);

    final Finder retry = find.widgetWithText(OutlinedButton, 'Retry');
    expect(retry, findsOneWidget);
    // Retrying must not throw, even when the source keeps failing.
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('Could not read Firestore'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('manifest JSON from the seed catalogue parses into rules', () {
    // Shape mirrors tool/seed/data/templates.js — the render engine depends on
    // these field names, so a rename breaks here first.
    final manifest = TemplateManifest.fromJson(<String, dynamic>{
      'version': 1,
      'clips': <String, dynamic>{'min': 3, 'max': 5, 'maxSecondsPerClip': 2.5},
      'grade': <String, dynamic>{
        'lutPath': 'luts/kgf_action.cube',
        'contrast': 1.12,
        'saturation': 0.86,
        'vignette': true,
      },
      'transition': <String, dynamic>{'type': 'flash', 'duration': 0.18},
      'timing': <String, dynamic>{'speed': 0.9, 'beatPerClip': 2.2},
      'sfx': <dynamic>[
        <String, dynamic>{
          'file': 'sfx/whoosh_low.m4a',
          'atClip': 1,
          'gain': 0.4,
        },
      ],
      'title': <String, dynamic>{
        'styleId': 'bold_condensed',
        'defaultText': 'CHAPTER ONE',
      },
      'export': <String, dynamic>{
        'width': 1920,
        'height': 1080,
        'fps': 30,
        'bitrateKbps': 12000,
      },
    });

    expect(manifest.clips.min, 3);
    expect(manifest.grade.lutPath, 'luts/kgf_action.cube');
    expect(manifest.transition.type, 'flash');
    expect(manifest.sfx.single.atClip, 1);
    expect(manifest.export.width, 1920);
    // Missing optional music section is allowed.
    expect(manifest.music, isNull);
  });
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
  order: 10,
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
