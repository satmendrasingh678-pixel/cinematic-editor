import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/firebase/firebase_bootstrap.dart';
import '../../data/repositories/firestore_course_repository.dart';
import '../../data/repositories/firestore_template_repository.dart';
import '../../domain/entities/course.dart';
import '../../domain/entities/template.dart';
import '../../domain/entities/template_manifest.dart';
import '../../domain/repositories/course_repository.dart';
import '../../domain/repositories/template_repository.dart';

/// Firebase startup result, overridden in `main()` once bootstrap completes.
final firebaseStatusProvider = Provider<FirebaseBootstrapResult>(
  (Ref ref) => throw StateError('firebaseStatusProvider must be overridden'),
);

final firestoreProvider =
    Provider<FirebaseFirestore>((Ref ref) => FirebaseFirestore.instance);

final firebaseStorageProvider =
    Provider<FirebaseStorage>((Ref ref) => FirebaseStorage.instance);

final templateRepositoryProvider = Provider<TemplateRepository>(
  (Ref ref) => FirestoreTemplateRepository(
    ref.watch(firestoreProvider),
    ref.watch(firebaseStorageProvider),
  ),
);

final courseRepositoryProvider = Provider<CourseRepository>(
  (Ref ref) => FirestoreCourseRepository(ref.watch(firestoreProvider)),
);

/// Live template feed — the Templates rail and the Home screen both watch this,
/// so Firestore is read once and shared.
final templatesProvider = StreamProvider<List<Template>>(
  (Ref ref) => ref.watch(templateRepositoryProvider).watchTemplates(),
);

final coursesProvider = StreamProvider<List<Course>>(
  (Ref ref) => ref.watch(courseRepositoryProvider).watchCourses(),
);

/// Lessons of one course, keyed by course id.
final lessonsProvider = StreamProvider.family<List<Lesson>, String>(
  (Ref ref, String courseId) =>
      ref.watch(courseRepositoryProvider).watchLessons(courseId),
);

/// Parsed manifest of a template, keyed by the template itself so the caller
/// does not need a second lookup by id.
final templateManifestProvider =
    FutureProvider.family<TemplateManifest, Template>(
  (Ref ref, Template template) =>
      ref.watch(templateRepositoryProvider).loadManifest(template),
);
