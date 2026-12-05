import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/course.dart';

/// Firestore ⇄ [Course] mapping (`courses/{courseId}`).
class CourseDto {
  const CourseDto(this.entity);

  final Course entity;

  factory CourseDto.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> d = doc.data() ?? <String, dynamic>{};
    return CourseDto(
      Course(
        id: doc.id,
        title: _string(d['title']) ?? doc.id,
        description: _string(d['description']) ?? '',
        level: CourseLevel.parse(_string(d['level'])),
        isPremium: d['isPremium'] == true,
        lessonCount: _int(d['lessonCount'], 0),
        order: _int(d['order'], 0),
        tags: _stringList(d['tags']),
        coverImageUrl: _string(d['coverImageUrl']),
        language: _string(d['language']) ?? 'hi',
        totalDurationSeconds: _int(d['totalDurationSeconds'], 0),
        instructorName: _string(d['instructorName']),
      ),
    );
  }

  Course get value => entity;

  Map<String, dynamic> toMap() {
    final Course c = entity;
    return <String, dynamic>{
      'title': c.title,
      'description': c.description,
      'level': c.level.slug,
      'isPremium': c.isPremium,
      'lessonCount': c.lessonCount,
      'order': c.order,
      'tags': c.tags,
      'coverImageUrl': c.coverImageUrl,
      'language': c.language,
      'totalDurationSeconds': c.totalDurationSeconds,
      'instructorName': c.instructorName,
    };
  }
}

/// Firestore ⇄ [Lesson] mapping (`courses/{courseId}/lessons/{lessonId}`).
class LessonDto {
  const LessonDto(this.entity);

  final Lesson entity;

  factory LessonDto.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc, {
    required String courseId,
  }) {
    final Map<String, dynamic> d = doc.data() ?? <String, dynamic>{};
    return LessonDto(
      Lesson(
        id: doc.id,
        courseId: _string(d['courseId']) ?? courseId,
        title: _string(d['title']) ?? doc.id,
        order: _int(d['order'], 0),
        durationSeconds: _int(d['durationSeconds'], 0),
        isFree: d['isFree'] == true,
        summary: _string(d['summary']),
        hlsPath: _string(d['hlsPath']),
        thumbnailUrl: _string(d['thumbnailUrl']),
      ),
    );
  }

  Lesson get value => entity;

  Map<String, dynamic> toMap() {
    final Lesson l = entity;
    return <String, dynamic>{
      'courseId': l.courseId,
      'title': l.title,
      'order': l.order,
      'durationSeconds': l.durationSeconds,
      'isFree': l.isFree,
      'summary': l.summary,
      'hlsPath': l.hlsPath,
      'thumbnailUrl': l.thumbnailUrl,
    };
  }
}

String? _string(dynamic v) {
  if (v is String && v.trim().isNotEmpty) return v.trim();
  return null;
}

int _int(dynamic v, int fallback) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}') ?? fallback;
}

List<String> _stringList(dynamic v) {
  if (v is Iterable) {
    return v.map((dynamic e) => '$e').toList(growable: false);
  }
  return const <String>[];
}
