import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/domain/entities/template_manifest.dart';

/// Contract between the seeding tool (`tool/seed/data/templates.js`) and the
/// app. `test/fixtures/seed_catalogue.json` is generated from that file; the
/// `tool/seed/contract.test.js` test fails if the fixture drifts from it.
///
/// What this proves: every template shipped to Firestore has a manifest this
/// app can read, that its clip range agrees with the Firestore document, and
/// that it only names FFmpeg features the render stage supports.
void main() {
  late Map<String, dynamic> catalogue;
  late List<Map<String, dynamic>> templates;

  /// FFmpeg `xfade` transitions the render stage accepts (Part 4 filtergraph).
  const Set<String> supportedTransitions = <String>{
    'fade',
    'fadeblack',
    'fadewhite',
    'flash',
    'dissolve',
    'smoothleft',
    'smoothright',
    'wipeleft',
    'wiperight',
    'wipeup',
    'wipedown',
    'circleopen',
    'circleclose',
    'circlecrop',
    'slideleft',
    'slideright',
  };

  setUpAll(() {
    catalogue = jsonDecode(
      File('test/fixtures/seed_catalogue.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    templates = (catalogue['templates'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  });

  test('the catalogue has the 5 launch templates', () {
    expect(templates, hasLength(5));
    expect(
      templates.map((Map<String, dynamic> t) => t['slug']).toSet(),
      hasLength(5),
      reason: 'slugs are asset folder names — they must be unique',
    );
  });

  test('every manifest is one this app can read and render', () {
    for (final Map<String, dynamic> entry in templates) {
      final String slug = entry['slug'] as String;
      final Map<String, dynamic> doc = entry['doc'] as Map<String, dynamic>;
      final Map<String, dynamic> manifestJson =
          entry['manifest'] as Map<String, dynamic>;

      final TemplateManifest manifest = TemplateManifest.fromJson(manifestJson);

      // The app pre-fills the clip picker from the manifest, then Firestore
      // gates how many clips may be imported. Drift here shows the user one
      // number and enforces another.
      expect(manifest.clips.min, doc['minClips'], reason: slug);
      expect(manifest.clips.max, doc['maxClips'], reason: slug);
      expect(
        doc['manifestPath'],
        'templates/$slug/v${manifest.version}/manifest.json',
      );

      expect(
        supportedTransitions,
        contains(manifest.transition.type),
        reason: '$slug: unknown xfade type fails at export time',
      );
      expect(
        manifest.transition.duration,
        inInclusiveRange(0.05, 1.0),
        reason: slug,
      );

      // Export floor: the brief promises 1080p, so no template may ship below.
      expect(manifest.export.width, greaterThanOrEqualTo(1920), reason: slug);
      expect(manifest.export.height, greaterThanOrEqualTo(1080), reason: slug);
      expect(manifest.export.fps, anyOf(24, 30, 60), reason: slug);
      expect(
        manifest.export.bitrateKbps,
        greaterThanOrEqualTo(8000),
        reason: slug,
      );

      expect(manifest.timing.speed, inInclusiveRange(0.25, 4.0), reason: slug);
      expect(manifest.clips.maxSecondsPerClip, greaterThan(0), reason: slug);

      for (final SfxCue cue in manifest.sfx) {
        expect(
          cue.atClip,
          inInclusiveRange(1, manifest.clips.max),
          reason: '$slug: cue fires after a clip that is never imported',
        );
        expect(cue.gain, inInclusiveRange(0.0, 1.0), reason: slug);
        expect(cue.file, startsWith('sfx/'), reason: slug);
      }

      if (manifest.music != null) {
        expect(manifest.music!.file, startsWith('music/'), reason: slug);
        expect(manifest.music!.gain, inInclusiveRange(0.0, 1.0), reason: slug);
      }

      if (manifest.grade.lutPath != null) {
        expect(manifest.grade.lutPath, startsWith('luts/'), reason: slug);
        expect(manifest.grade.lutPath, endsWith('.cube'), reason: slug);
      }
      expect(manifest.grade.lutMix, inInclusiveRange(0.0, 1.0), reason: slug);
      expect(manifest.grade.contrast, greaterThan(0), reason: slug);
      expect(manifest.grade.saturation, greaterThanOrEqualTo(0), reason: slug);

      // Relative paths only: an absolute path escapes the asset folder and
      // would be read from an unbounded location on device.
      final Iterable<String> assetPaths = <String>[
        if (manifest.grade.lutPath != null) manifest.grade.lutPath!,
        if (manifest.music != null) manifest.music!.file,
        ...manifest.sfx.map((SfxCue c) => c.file),
      ];
      for (final String path in assetPaths) {
        expect(path, isNot(startsWith('/')), reason: slug);
        expect(path, isNot(contains('..')), reason: slug);
        expect(path, isNot(contains(':')), reason: slug);
      }
    }
  });
}
