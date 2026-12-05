import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/constants/firestore_paths.dart';
import '../../domain/entities/course.dart';
import '../../domain/repositories/course_repository.dart';
import '../models/course_dto.dart';

class FirestoreCourseRepository implements CourseRepository {
  FirestoreCourseRepository(this._firestore);
  final FirebaseFirestore _firestore;

  @override
  Stream<List<Course>> watchCourses() {
    return _firestore
        .collection(FirestorePaths.courses)
        .orderBy('order')
        .snapshots()
        .map(
          (QuerySnapshot<Map<String, dynamic>> snap) => snap.docs
              .map(CourseDto.fromDoc)
              .map((CourseDto dto) => dto.value)
              .toList(growable: false),
        );
  }

  @override
  Stream<List<Lesson>> watchLessons(String courseId) {
    return _firestore
        .collection(FirestorePaths.courseLessons(courseId))
        .orderBy('order')
        .snapshots()
        .map(
          (QuerySnapshot<Map<String, dynamic>> snap) => snap.docs
              .map((DocumentSnapshot<Map<String, dynamic>> d) =>
                  LessonDto.fromDoc(d, courseId: courseId).value)
              .toList(growable: false),
        );
  }

  @override
  Future<Course?> findById(String id) async {
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _firestore.collection(FirestorePaths.courses).doc(id).get();
    if (!doc.exists) return null;
    return CourseDto.fromDoc(doc).value;
  }
}
