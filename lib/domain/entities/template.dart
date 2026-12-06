/// Domain entity: a cinematic preset ("KGF Action Look", "Interstellar Sci-Fi").
///
/// This is pure Dart with no Firebase import — the Firestore mapping lives in
/// `data/models/template_dto.dart` so the domain layer stays testable.
///
/// A template is *data, not code*: the actual look (LUT, transitions, SFX,
/// title style) lives in a versioned manifest JSON. It is read from Cloud
/// Storage at [manifestPath], or straight from [manifestJson] when the document
/// embeds it — projects without a Storage bucket (Storage needs the Blaze
/// plan) still open in the editor that way. Adding template number 51 therefore
/// needs no app release.
class Template {
  const Template({
    required this.id,
    required this.name,
    required this.slug,
    required this.category,
    required this.description,
    required this.isPremium,
    required this.minClips,
    required this.maxClips,
    required this.manifestPath,
    required this.downloadCount,
    required this.order,
    required this.tags,
    this.manifestJson,
    this.coverImageUrl,
    this.previewVideoUrl,
    this.minAppVersion = '0.1.0',
  });

  final String id;
  final String name;

  /// Stable machine name, e.g. `kgf_action`. Used for asset paths.
  final String slug;

  final TemplateCategory category;
  final String description;
  final bool isPremium;

  /// How many gallery clips this template expects (the brief says 3–5).
  final int minClips;
  final int maxClips;

  /// Storage path of the manifest JSON, e.g.
  /// `templates/kgf_action/v1/manifest.json`.
  final String manifestPath;

  /// The manifest itself, when the Firestore document embeds it as a JSON
  /// string. Preferred over [manifestPath] so a project with no Storage bucket
  /// can still run the editor.
  final String? manifestJson;

  /// Plain URLs, nullable until real artwork is uploaded — the UI must render
  /// a generated gradient cover instead of a broken image when they are null.
  final String? coverImageUrl;
  final String? previewVideoUrl;

  final String minAppVersion;
  final int downloadCount;

  /// Manual ordering in the Templates rail (ascending).
  final int order;

  final List<String> tags;

  bool get hasCover => coverImageUrl != null && coverImageUrl!.isNotEmpty;

  bool get hasPreview =>
      previewVideoUrl != null && previewVideoUrl!.isNotEmpty;

  @override
  bool operator ==(Object other) => other is Template && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Categories the Templates rail groups by.
enum TemplateCategory {
  action('action', 'Action'),
  scifi('scifi', 'Sci-Fi'),
  romantic('romantic', 'Romantic'),
  crime('crime', 'Crime'),
  drama('drama', 'Drama'),
  retro('retro', 'Retro'),
  wedding('wedding', 'Wedding'),
  other('other', 'Other');

  const TemplateCategory(this.slug, this.label);

  final String slug;
  final String label;

  /// Never throws: an unknown slug from Firestore becomes [other] so a bad
  /// document can not crash the feed.
  static TemplateCategory parse(String? raw) {
    if (raw == null) return other;
    for (final TemplateCategory c in values) {
      if (c.slug == raw) return c;
    }
    return other;
  }
}
