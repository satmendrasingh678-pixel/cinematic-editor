/// Domain entity: a course in the Learn module.
///
/// Course videos are never bundled — only [Lesson.hlsPath] (a Cloud Storage
/// path) is stored, so the APK/IPA stays small and lessons can be updated
/// without an app release.
class Course {
  const Course({
    required this.id,
    required this.title,
    required this.description,
    required this.level,
    required this.isPremium,
    required this.lessonCount,
    required this.order,
    required this.tags,
    this.coverImageUrl,
    this.language = 'hi',
    this.totalDurationSeconds = 0,
    this.instructorName,
  });

  final String id;
  final String title;
  final String description;
  final CourseLevel level;
  final bool isPremium;
  final int lessonCount;
  final int order;
  final List<String> tags;

  final String? coverImageUrl;

  /// BCP-47 language code of the course audio: `hi`, `en`, ...
  final String language;

  final int totalDurationSeconds;
  final String? instructorName;

  bool get hasCover => coverImageUrl != null && coverImageUrl!.isNotEmpty;

  @override
  bool operator ==(Object other) => other is Course && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

enum CourseLevel {
  beginner('beginner', 'Beginner'),
  intermediate('intermediate', 'Intermediate'),
  advanced('advanced', 'Advanced');

  const CourseLevel(this.slug, this.label);

  final String slug;
  final String label;

  static CourseLevel parse(String? raw) {
    for (final CourseLevel l in values) {
      if (l.slug == raw) return l;
    }
    return beginner;
  }
}

/// One video lesson inside a course. Subcollection: `courses/{id}/lessons`.
class Lesson {
  const Lesson({
    required this.id,
    required this.courseId,
    required this.title,
    required this.order,
    required this.durationSeconds,
    required this.isFree,
    this.summary,
    this.hlsPath,
    this.thumbnailUrl,
  });

  final String id;
  final String courseId;
  final String title;
  final int order;
  final int durationSeconds;

  /// Free lessons are the funnel; premium lessons are entitlement-gated.
  final bool isFree;

  final String? summary;

  /// Storage path of the HLS playlist, e.g.
  /// `courses/01-cinematic-basics/l01/hls/index.m3u8`. Null until the video is
  /// uploaded — the player must show "coming soon" rather than fail.
  final String? hlsPath;

  final String? thumbnailUrl;

  bool get isPlayable => hlsPath != null && hlsPath!.isNotEmpty;

  @override
  bool operator ==(Object other) => other is Lesson && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
