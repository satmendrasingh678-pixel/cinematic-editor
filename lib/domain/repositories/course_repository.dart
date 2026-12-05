import '../entities/course.dart';

/// Port for the Learn module.
abstract interface class CourseRepository {
  /// Live list of courses ordered by `order`.
  Stream<List<Course>> watchCourses();

  /// Lessons of one course ordered by `order`.
  Stream<List<Lesson>> watchLessons(String courseId);

  Future<Course?> findById(String id);
}
