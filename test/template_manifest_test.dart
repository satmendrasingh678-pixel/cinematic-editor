import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/domain/entities/template_manifest.dart';

/// The manifest is edited by humans in a CMS, so parsing must degrade to the
/// documented defaults instead of throwing. These tests pin that contract.
void main() {
  group('defaults', () {
    test('an empty manifest yields the documented render defaults', () {
      final TemplateManifest m = TemplateManifest.fromJson(<String, dynamic>{});

      expect(m.version, 1);
      expect(m.clips.min, 3);
      expect(m.clips.max, 5);
      expect(m.clips.maxSecondsPerClip, 3.0);
      expect(m.grade.lutPath, isNull);
      expect(m.grade.lutMix, 1.0);
      expect(m.grade.contrast, 1.0);
      expect(m.grade.saturation, 1.0);
      expect(m.grade.brightness, 0.0);
      expect(m.grade.vignette, isFalse);
      expect(m.transition.type, 'fade');
      expect(m.transition.duration, 0.3);
      expect(m.timing.speed, 1.0);
      expect(m.timing.beatPerClip, 2.4);
      expect(m.sfx, isEmpty);
      expect(m.title.styleId, 'bold_condensed');
      expect(m.title.defaultText, '');
      expect(m.title.fontSizeRatio, 0.075);
      expect(m.title.position, TitlePosition.lowerThird);
      expect(m.music, isNull);
      expect(m.export.width, 1920);
      expect(m.export.height, 1080);
      expect(m.export.fps, 30);
      expect(m.export.bitrateKbps, 12000);
      expect(m.export.audioBitrateKbps, 192);
    });

    test('sections written as the wrong JSON type fall back, not throw', () {
      final TemplateManifest m = TemplateManifest.fromJson(<String, dynamic>{
        'clips': 'not-an-object',
        'grade': <dynamic>[],
        'sfx': <String, dynamic>{'file': 'sfx/x.m4a'},
        'title': 42,
      });

      expect(m.clips.max, 5);
      expect(m.grade.contrast, 1.0);
      expect(m.sfx, isEmpty, reason: 'a map is not a list of cues');
      expect(m.title.styleId, 'bold_condensed');
    });
  });

  group('lenient numbers', () {
    test('numbers written as strings are accepted', () {
      final TemplateManifest m = TemplateManifest.fromJson(<String, dynamic>{
        'version': '2',
        'clips': <String, dynamic>{
          'min': '4',
          'max': '5',
          'maxSecondsPerClip': '2.2',
        },
        'grade': <String, dynamic>{'contrast': '1.12', 'lutMix': '0.8'},
        'export': <String, dynamic>{
          'width': '3840',
          'height': '2160',
          'fps': '60',
        },
      });

      expect(m.version, 2);
      expect(m.clips.min, 4);
      expect(m.clips.maxSecondsPerClip, 2.2);
      expect(m.grade.contrast, 1.12);
      expect(m.grade.lutMix, 0.8);
      expect(m.export.width, 3840);
      expect(m.export.height, 2160);
      expect(m.export.fps, 60);
    });

    test('a fractional clip count truncates instead of throwing', () {
      final TemplateManifest m = TemplateManifest.fromJson(<String, dynamic>{
        'clips': <String, dynamic>{'min': 3.9, 'max': 5.1},
      });

      expect(m.clips.min, 3);
      expect(m.clips.max, 5);
    });
  });

  group('enums', () {
    test('title position parses known names and falls back to lowerThird', () {
      expect(TitlePosition.parse('center'), TitlePosition.center);
      expect(TitlePosition.parse('top'), TitlePosition.top);
      expect(TitlePosition.parse('lowerThird'), TitlePosition.lowerThird);
      expect(TitlePosition.parse('bottom'), TitlePosition.lowerThird);
      expect(TitlePosition.parse(null), TitlePosition.lowerThird);
    });
  });

  group('round trip', () {
    test('toJson then fromJson preserves every field of the seed catalogue', () {
      final Map<String, dynamic> catalogue = jsonDecode(
        File('test/fixtures/seed_catalogue.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final List<dynamic> templates = catalogue['templates'] as List<dynamic>;

      expect(templates, isNotEmpty);

      for (final dynamic entry in templates) {
        final Map<String, dynamic> manifestJson =
            (entry as Map<String, dynamic>)['manifest'] as Map<String, dynamic>;
        final TemplateManifest first = TemplateManifest.fromJson(manifestJson);
        final TemplateManifest second = TemplateManifest.fromJson(
          first.toJson(),
        );

        expect(
          second.toJson(),
          equals(first.toJson()),
          reason:
              '${entry['slug']}: serialising a parsed manifest must be lossless',
        );
      }
    });
  });
}
