import '../entities/template.dart';
import '../entities/template_manifest.dart';

/// Port the presentation layer talks to. The Firestore/Storage implementation
/// lives in `data/repositories/firestore_template_repository.dart`.
abstract interface class TemplateRepository {
  /// Live list ordered by `order` ascending. The Templates rail subscribes to
  /// this so a newly published template appears without a restart.
  Stream<List<Template>> watchTemplates({TemplateCategory? category});

  Future<Template?> findById(String id);

  /// Downloads and parses the versioned manifest for [template].
  ///
  /// Results are cached in memory for the process lifetime: the same template
  /// is opened repeatedly (preview → editor → export) and the manifest is a
  /// few KB that never changes within a version.
  Future<TemplateManifest> loadManifest(Template template);
}

/// Thrown when a template document points at a manifest that is not in
/// Storage (typically a half-finished CMS publish).
class ManifestUnavailableException implements Exception {
  const ManifestUnavailableException(this.path);

  final String path;

  @override
  String toString() => 'ManifestUnavailableException($path)';
}
