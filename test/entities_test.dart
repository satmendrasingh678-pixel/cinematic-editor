import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/domain/entities/course.dart';
import 'package:cinematic_editor/domain/entities/template.dart';

Template _template({String id = 't1', String? cover, String? preview}) =>
    Template(
      id: id,
      name: 'KGF Action Look',
      slug: 'kgf_action',
      category: TemplateCategory.action,
      description: 'Teal shadows, amber highlights.',
      isPremium: true,
      minClips: 4,
      maxClips: 5,
      manifestPath: 'templates/kgf_action/v1/manifest.json',
      coverImageUrl: cover,
      previewVideoUrl: preview,
      downloadCount: 0,
      order: 10,
      tags: const <String>['action'],
    );

Lesson _lesson({String? hlsPath}) => Lesson(
  id: 'l1',
  courseId: 'c1',
  title: 'Cutting on the beat',
  order: 1,
  durationSeconds: 600,
  isFree: true,
  hlsPath: hlsPath,
);

void main() {
  group('TemplateCategory.parse', () {
    test('maps known Firestore slugs', () {
      expect(TemplateCategory.parse('scifi'), TemplateCategory.scifi);
      expect(TemplateCategory.parse('wedding'), TemplateCategory.wedding);
    });

    test('an unknown or missing slug becomes other instead of throwing', () {
      expect(TemplateCategory.parse('documentary'), TemplateCategory.other);
      expect(TemplateCategory.parse(''), TemplateCategory.other);
      expect(TemplateCategory.parse(null), TemplateCategory.other);
    });
  });

  group('CourseLevel.parse', () {
    test('maps known slugs and falls back to beginner', () {
      expect(CourseLevel.parse('advanced'), CourseLevel.advanced);
      expect(CourseLevel.parse('expert'), CourseLevel.beginner);
      expect(CourseLevel.parse(null), CourseLevel.beginner);
    });
  });

  group('Template media presence', () {
    test(
      'null and empty URLs count as missing, so the UI shows its gradient',
      () {
        expect(_template().hasCover, isFalse);
        expect(_template(cover: '').hasCover, isFalse);
        expect(_template(cover: 'https://cdn/x.jpg').hasCover, isTrue);
        expect(_template(preview: '').hasPreview, isFalse);
        expect(_template(preview: 'https://cdn/x.mp4').hasPreview, isTrue);
      },
    );
  });

  group('identity', () {
    test(
      'templates compare by id, so a re-read replaces rather than duplicates',
      () {
        expect(
          _template(id: 'same'),
          equals(_template(id: 'same', cover: 'x')),
        );
        expect(_template(id: 'a'), isNot(equals(_template(id: 'b'))));
        expect(<Template>{
          _template(id: 'a'),
          _template(id: 'a'),
        }, hasLength(1));
      },
    );
  });

  group('Lesson.isPlayable', () {
    test('is false until an HLS playlist is uploaded', () {
      expect(_lesson().isPlayable, isFalse);
      expect(_lesson(hlsPath: '').isPlayable, isFalse);
      expect(
        _lesson(hlsPath: 'courses/c1/l1/hls/index.m3u8').isPlayable,
        isTrue,
      );
    });
  });
}
