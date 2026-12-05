/// Every Firestore collection/subcollection name in one place.
///
/// Nothing else in the app is allowed to type a collection name as a string
/// literal, so a rename is one edit instead of a search-and-replace.
abstract final class FirestorePaths {
  static const String users = 'users';
  static const String courses = 'courses';
  static const String lessons = 'lessons';
  static const String templates = 'templates';
  static const String projects = 'projects';
  static const String exports = 'exports';
  static const String entitlements = 'entitlements';

  static String user(String uid) => '$users/$uid';
  static String userProjects(String uid) => '$users/$uid/$projects';
  static String userExports(String uid) => '$users/$uid/$exports';
  static String userEntitlements(String uid) => '$users/$uid/$entitlements';
  static String courseLessons(String courseId) => '$courses/$courseId/$lessons';
}

/// Cloud Storage prefixes. Keeping them beside the Firestore paths makes the
/// seed script and the app agree on where template assets live.
abstract final class StoragePaths {
  static String templateManifest(String slug, int version) =>
      'templates/$slug/v$version/manifest.json';

  static String templateAsset(String slug, int version, String relative) =>
      'templates/$slug/v$version/$relative';

  static String lessonHls(String courseId, String lessonId) =>
      'courses/$courseId/$lessonId/hls/index.m3u8';

  static String exportFile(String uid, String exportId) =>
      'users/$uid/exports/$exportId.mp4';
}
