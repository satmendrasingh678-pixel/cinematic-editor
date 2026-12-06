import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/core/video/ffmpeg_command_builder.dart';
import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/text_overlay.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';

const FfmpegCommandBuilder builder = FfmpegCommandBuilder();
const String fontPath = '/data/user/0/app/cache/asset_fonts_Inter.ttf';

TimelineClip _clip(String id, {double seconds = 2}) => TimelineClip(
      id: id,
      sourcePath: '/data/$id.mp4',
      sourceStart: const Duration(milliseconds: 500),
      sourceEnd: Duration(milliseconds: 500 + (seconds * 1000).round()),
      label: id,
    );

EditorProject _project(List<TextOverlay> overlays) => EditorProject(
      id: 'p',
      template: const Template(
        id: 'kgf_action',
        name: 'KGF',
        slug: 'kgf_action',
        category: TemplateCategory.action,
        description: '',
        isPremium: false,
        minClips: 1,
        maxClips: 5,
        manifestPath: 'templates/kgf_action/v1/manifest.json',
        downloadCount: 0,
        order: 1,
        tags: <String>[],
      ),
      manifest: TemplateManifest.fromJson(<String, dynamic>{
        'transition': <String, dynamic>{'type': 'flash', 'duration': 0.3},
      }),
      clips: <TimelineClip>[_clip('a'), _clip('b')],
      overlays: overlays,
    );

TextOverlay _overlay({
  String id = 'text_1',
  String text = 'GOOD MORNING',
  Duration start = const Duration(seconds: 1),
  Duration end = const Duration(seconds: 3),
  double x = 0.5,
  double y = 0.82,
  int color = 0xFFFFFFFF,
  double sizeRatio = 0.085,
  bool outline = true,
}) {
  return TextOverlay(
    id: id,
    text: text,
    start: start,
    end: end,
    x: x,
    y: y,
    color: color,
    sizeRatio: sizeRatio,
    outline: outline,
  );
}

String _export(
  EditorProject project, {
  String? font = fontPath,
  Map<String, String>? textPaths,
}) {
  final Map<String, String> paths = textPaths ??
      <String, String>{
        for (final TextOverlay overlay in project.visibleOverlays)
          overlay.id: '/data/text_${overlay.id}.txt',
      };
  final List<String> args = builder
      .buildExport(
        ExportRequest(
          project: project,
          outputPath: '/data/out.mp4',
          encoder: VideoEncoders.android,
          fontPath: font,
          overlayTextPaths: paths,
        ),
      )
      .args;
  return args[args.indexOf('-filter_complex') + 1];
}

void main() {
  group('TextOverlay', () {
    test('is on screen for its own window only', () {
      final TextOverlay overlay = _overlay(
        start: const Duration(seconds: 1),
        end: const Duration(seconds: 3),
      );

      expect(overlay.visibleAt(const Duration(milliseconds: 999)), isFalse);
      expect(overlay.visibleAt(const Duration(seconds: 1)), isTrue);
      expect(overlay.visibleAt(const Duration(milliseconds: 2999)), isTrue);
      expect(overlay.visibleAt(const Duration(seconds: 3)), isFalse);
    });

    test('colours are exposed in the forms the UI and drawtext need', () {
      final TextOverlay overlay = _overlay(color: 0xFFE8B44A);

      expect(overlay.hexColor, '#E8B44A');
      expect(overlay.ffmpegColor, '0xe8b44a');
    });

    test('a drag cannot push text out of reach', () {
      final TextOverlay overlay = _overlay(x: 0.5, y: 0.5);

      final TextOverlay far = overlay.movedTo(1.8, -0.4);

      expect(far.x, 1.0);
      expect(far.y, 0.0);
      expect(overlay.movedTo(0.25, 0.75).x, 0.25);
    });

    test('retiming keeps the length and stops at the end of the film', () {
      final TextOverlay overlay = _overlay(
        start: const Duration(seconds: 1),
        end: const Duration(seconds: 3),
        );

      final TextOverlay late = overlay.retimed(
        const Duration(seconds: 7),
        const Duration(seconds: 8),
      );

      expect(late.start, const Duration(seconds: 7));
      expect(late.end, const Duration(seconds: 8));
      expect(late.duration, const Duration(seconds: 1));
    });

    test('blank text is detected so it never reaches the render', () {
      expect(_overlay(text: '   ').isBlank, isTrue);
      expect(_overlay(text: 'Hi').isBlank, isFalse);
    });
  });

  group('EditorProject overlays', () {
    test('add, update and remove keep draw order', () {
      final EditorProject project = _project(<TextOverlay>[
        _overlay(id: 'a', text: 'first'),
      ]);

      final EditorProject added = project.addOverlay(_overlay(id: 'b'));
      expect(added.overlays.map((TextOverlay o) => o.id), <String>['a', 'b']);

      final EditorProject updated = added.updateOverlay(
        _overlay(id: 'a', text: 'changed'),
      );
      expect(updated.overlayById('a')?.text, 'changed');
      expect(updated.overlays.length, 2);

      expect(updated.removeOverlay('a').overlays.length, 1);
      expect(updated.removeOverlay('a').overlays.first.id, 'b');
    });

    test('unknown ids are a no-op instead of a silent overwrite', () {
      final EditorProject project = _project(<TextOverlay>[_overlay(id: 'a')]);

      expect(identical(project.updateOverlay(_overlay(id: 'zzz')), project),
          isTrue);
    });

    test('blank overlays are filtered out of the monitor and the render', () {
      final EditorProject project = _project(<TextOverlay>[
        _overlay(id: 'a', text: ''),
        _overlay(id: 'b', text: 'Real'),
      ]);

      expect(project.visibleOverlays.map((TextOverlay o) => o.id), <String>['b']);
      expect(project.overlaysAt(const Duration(seconds: 2)), hasLength(1));
      expect(project.overlaysAt(const Duration(seconds: 5)), isEmpty);
    });
  });

  group('drawtext', () {
    test('burns the text with the colour, size and window it was given', () {
      final EditorProject project = _project(<TextOverlay>[
        _overlay(
          text: 'GOOD MORNING',
          start: const Duration(milliseconds: 1500),
          end: const Duration(milliseconds: 3500),
          color: 0xFFE8B44A,
        ),
      ]);

      final String graph = _export(project);
      final int size = (project.export.height * 0.085).round();

      expect(graph, contains('drawtext='));
      expect(graph, contains('fontfile=$fontPath'));
      // The wording arrives as a file, so quotes and colons reach FFmpeg
      // exactly as typed.
      expect(graph, contains('textfile=/data/text_text_1.txt'));
      expect(graph, isNot(contains("text='")));
      expect(graph, contains(':fontcolor=0xe8b44a'));
      expect(graph, contains(':fontsize=$size'));
      expect(graph, contains("enable='between(t,1.5,3.5)'"));
      // Positioned by fraction of the frame, not by pixels.
      expect(graph, contains('w*0.5-text_w/2'));
      expect(graph, contains('h*0.82-text_h/2'));
    });

    test('text is drawn after the picture is assembled and ends on vout', () {
      final String graph = _export(
        _project(<TextOverlay>[_overlay(id: 'a'), _overlay(id: 'b')]),
      );

      expect(graph, contains('format=yuv420p[vbase]'));
      expect(RegExp('drawtext=').allMatches(graph).length, 2);
      expect(graph, endsWith('[vout]'));
    });

    test('an overlay with no text file is an error, not a dropped caption', () {
      expect(
        () => _export(
          _project(<TextOverlay>[_overlay(id: 'a')]),
          textPaths: const <String, String>{},
        ),
        throwsArgumentError,
      );
    });

    test('a project without text keeps the original graph', () {
      final String graph = _export(_project(const <TextOverlay>[]));

      expect(graph, isNot(contains('drawtext')));
      expect(graph, contains('format=yuv420p[vbase]'));
      // The picture passes through the text stage untouched and still ends on
      // the label the encode step maps.
      expect(graph, contains('[vbase]null[vtext]'));
      expect(graph.trimRight(), endsWith('[vout]'));
    });

    test('text without a font is an error, never a silent drop', () {
      expect(
        () => _export(_project(<TextOverlay>[_overlay()]), font: null),
        throwsArgumentError,
      );
      // ...but a project with no text still exports without the font.
      expect(_export(_project(const <TextOverlay>[]), font: null),
          contains('format=yuv420p'));
    });
  });
}
