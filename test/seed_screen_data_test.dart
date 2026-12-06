import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/presentation/screens/seed_data_screen.dart';

/// The in-app seeder is the way a template reaches Firestore without a shell,
/// so its catalogue has to agree with itself: every document must point at a
/// manifest the app can parse, with the same clip range as the document.
void main() {
  test('every seeded template ships a manifest the app can read', () {
    expect(templateSeeds, isNotEmpty);
    expect(
      templateSeeds.map((Map<String, Object?> s) => s['slug']).toSet(),
      hasLength(templateSeeds.length),
      reason: 'slugs are Storage folder names — they must be unique',
    );

    for (final Map<String, Object?> seed in templateSeeds) {
      final String slug = seed['slug']! as String;

      expect(seed['name'], isA<String>(), reason: slug);
      expect(seed['category'], isA<String>(), reason: slug);
      expect(
        seed['manifestPath'],
        'templates/$slug/v1/manifest.json',
        reason: slug,
      );

      final String? json = templateManifests[slug];
      expect(json, isNotNull, reason: '$slug has no manifest to upload');

      final TemplateManifest manifest = TemplateManifest.fromJson(
        jsonDecode(json!) as Map<String, dynamic>,
      );
      expect(manifest.clips.min, seed['minClips'], reason: slug);
      expect(manifest.clips.max, seed['maxClips'], reason: slug);
      expect(manifest.export.width, greaterThanOrEqualTo(1920), reason: slug);
      expect(manifest.export.height, greaterThanOrEqualTo(1080), reason: slug);
    }
  });
}
