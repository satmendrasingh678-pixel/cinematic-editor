import 'package:cloud_firestore/cloud_firestore.dart';

import '../../domain/entities/template.dart';

/// Firestore ⇄ [Template] mapping.
///
/// Kept out of the entity so the domain layer has zero Firebase imports.
/// Parsing is defensive: a malformed document must not crash the feed.
class TemplateDto {
  const TemplateDto(this.entity);

  final Template entity;

  factory TemplateDto.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final Map<String, dynamic> d = doc.data() ?? <String, dynamic>{};
    final int minClips = _int(d['minClips'], 3);
    final int maxClips = _int(d['maxClips'], 5);

    return TemplateDto(
      Template(
        id: doc.id,
        name: _string(d['name']) ?? doc.id,
        slug: _string(d['slug']) ?? doc.id,
        category: TemplateCategory.parse(_string(d['category'])),
        description: _string(d['description']) ?? '',
        isPremium: d['isPremium'] == true,
        minClips: minClips,
        maxClips: maxClips < minClips ? minClips : maxClips,
        manifestPath: _string(d['manifestPath']) ?? '',
        manifestJson: _string(d['manifestJson']),
        coverImageUrl: _string(d['coverImageUrl']),
        previewVideoUrl: _string(d['previewVideoUrl']),
        minAppVersion: _string(d['minAppVersion']) ?? '0.1.0',
        downloadCount: _int(d['downloadCount'], 0),
        order: _int(d['order'], 0),
        tags: _stringList(d['tags']),
      ),
    );
  }

  Template get value => entity;

  /// Only used by the seed script's shape check and by admin tooling.
  Map<String, dynamic> toMap() {
    final Template t = entity;
    return <String, dynamic>{
      'name': t.name,
      'slug': t.slug,
      'category': t.category.slug,
      'description': t.description,
      'isPremium': t.isPremium,
      'minClips': t.minClips,
      'maxClips': t.maxClips,
      'manifestPath': t.manifestPath,
      'manifestJson': t.manifestJson,
      'coverImageUrl': t.coverImageUrl,
      'previewVideoUrl': t.previewVideoUrl,
      'minAppVersion': t.minAppVersion,
      'downloadCount': t.downloadCount,
      'order': t.order,
      'tags': t.tags,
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
