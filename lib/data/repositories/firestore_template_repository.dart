import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../../core/constants/firestore_paths.dart';
import '../../domain/entities/template.dart';
import '../../domain/entities/template_manifest.dart';
import '../../domain/repositories/template_repository.dart';
import '../models/template_dto.dart';

class FirestoreTemplateRepository implements TemplateRepository {
  FirestoreTemplateRepository(this._firestore, this._storage);

  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;

  /// manifestPath → parsed manifest (process lifetime cache).
  final Map<String, TemplateManifest> _manifestCache = <String, TemplateManifest>{};

  @override
  Stream<List<Template>> watchTemplates({TemplateCategory? category}) {
    // No orderBy: Firestore silently omits documents that lack the ordered
    // field, so a seeded document without `order` would never reach the feed.
    // Ordering happens below instead, where a missing field is just a default.
    Query<Map<String, dynamic>> query =
        _firestore.collection(FirestorePaths.templates);

    if (category != null) {
      query = query.where('category', isEqualTo: category.slug);
    }

    return query.snapshots().map(
          (QuerySnapshot<Map<String, dynamic>> snap) {
            final List<Template> templates = snap.docs
                .map(TemplateDto.fromDoc)
                .map((TemplateDto dto) => dto.value)
                .toList();
            templates.sort(
              (Template a, Template b) => a.order.compareTo(b.order),
            );
            return List<Template>.unmodifiable(templates);
          },
        );
  }

  @override
  Future<Template?> findById(String id) async {
    final DocumentSnapshot<Map<String, dynamic>> doc =
        await _firestore.collection(FirestorePaths.templates).doc(id).get();
    if (!doc.exists) return null;
    return TemplateDto.fromDoc(doc).value;
  }

  @override
  Future<TemplateManifest> loadManifest(Template template) async {
    // An embedded manifest wins over the Storage copy: it keeps the editor
    // usable on a project with no Storage bucket (Storage needs Blaze).
    final String? inline = template.manifestJson;
    if (inline != null && inline.trim().isNotEmpty) {
      final String cacheKey = '${template.id}:inline';
      final TemplateManifest? cachedInline = _manifestCache[cacheKey];
      if (cachedInline != null) return cachedInline;

      final Object? decodedInline;
      try {
        decodedInline = jsonDecode(inline);
      } on FormatException {
        throw ManifestUnavailableException(
          '${template.id}:manifestJson (not valid JSON)',
        );
      }
      if (decodedInline is! Map<String, dynamic>) {
        throw ManifestUnavailableException(
          '${template.id}:manifestJson (not a JSON object)',
        );
      }

      final TemplateManifest manifest = TemplateManifest.fromJson(decodedInline);
      _manifestCache[cacheKey] = manifest;
      return manifest;
    }

    final String path = template.manifestPath;
    if (path.isEmpty) throw ManifestUnavailableException('${template.id}:empty');

    final TemplateManifest? cached = _manifestCache[path];
    if (cached != null) return cached;

    final Uint8List? bytes;
    try {
      bytes = await _storage.ref(path).getData(64 * 1024);
    } on FirebaseException catch (e) {
      throw ManifestUnavailableException('$path (${e.code})');
    }
    if (bytes == null) throw ManifestUnavailableException(path);

    final Object? decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) {
      throw ManifestUnavailableException('$path (not a JSON object)');
    }

    final TemplateManifest manifest = TemplateManifest.fromJson(decoded);
    _manifestCache[path] = manifest;
    return manifest;
  }
}
