import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/core/video/ffmpeg_command_builder.dart';
import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/sticker_overlay.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';

const FfmpegCommandBuilder builder = FfmpegCommandBuilder();

TimelineClip _clip(String id, {double seconds = 2}) => TimelineClip(
      id: id,
      sourcePath: '/data/$id.mp4',
      sourceStart: const Duration(milliseconds: 500),
      sourceEnd: Duration(milliseconds: 500 + (seconds * 1000).round()),
      label: id,
    );

EditorProject _project(List<StickerOverlay> stickers) => EditorProject(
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
      stickers: stickers,
    );

StickerOverlay _sticker({
  String id = 'sticker_1',
  String asset = 'assets/stickers/star.png',
  Duration start = const Duration(seconds: 1),
  Duration end = const Duration(seconds: 3),
  double x = 0.5,
  double y = 0.5,
  double scaleRatio = 0.3,
}) {
  return StickerOverlay(
    id: id,
    asset: asset,
    start: start,
    end: end,
    x: x,
    y: y,
    scaleRatio: scaleRatio,
  );
}

List<String> _exportArgs(
  EditorProject project, {
  Map<String, String>? stickerPaths,
}) {
  final Map<String, String> paths = stickerPaths ??
      <String, String>{
        for (final StickerOverlay sticker in project.stickers)
          sticker.id: '/data/cache/${sticker.id}.png',
      };
  return builder
      .buildExport(
        ExportRequest(
          project: project,
          outputPath: '/data/out.mp4',
          encoder: VideoEncoders.android,
          stickerPaths: paths,
        ),
      )
      .args;
}

String _graph(List<String> args) =>
    args[args.indexOf('-filter_complex') + 1];

void main() {
  group('StickerOverlay', () {
    test('is on screen for its own window only', () {
      final StickerOverlay sticker = _sticker(
        start: const Duration(seconds: 1),
        end: const Duration(seconds: 3),
      );

      expect(sticker.visibleAt(const Duration(milliseconds: 999)), isFalse);
      expect(sticker.visibleAt(const Duration(seconds: 1)), isTrue);
      expect(sticker.visibleAt(const Duration(milliseconds: 2999)), isTrue);
      expect(sticker.visibleAt(const Duration(seconds: 3)), isFalse);
    });

    test('a drag cannot push a sticker out of reach', () {
      final StickerOverlay sticker = _sticker();

      expect(sticker.movedTo(1.8, -0.4).x, 1.0);
      expect(sticker.movedTo(1.8, -0.4).y, 0.0);
      expect(sticker.movedTo(0.25, 0.75).x, 0.25);
    });

    test('pinch and presets are clamped to a readable size', () {
      final StickerOverlay sticker = _sticker(scaleRatio: 0.3);

      expect(sticker.scaledTo(0.001).scaleRatio, StickerOverlay.minScaleRatio);
      expect(sticker.scaledTo(8).scaleRatio, StickerOverlay.maxScaleRatio);
      expect(sticker.scaledTo(0.5).scaleRatio, 0.5);
    });

    test('a retime keeps its length and stops at the last frame', () {
      final StickerOverlay sticker = _sticker(
        start: const Duration(seconds: 1),
        end: const Duration(seconds: 3),
      );
      const Duration limit = Duration(milliseconds: 3700);

      final StickerOverlay late =
          sticker.retimed(const Duration(seconds: 3), limit);
      expect(late.start, const Duration(seconds: 3));
      expect(late.end, limit);

      final StickerOverlay early =
          sticker.retimed(const Duration(seconds: -1), limit);
      expect(early.start, Duration.zero);
      expect(early.duration, const Duration(seconds: 2));
    });

    test('the document keeps stickers in order and drops them by id', () {
      final EditorProject project = _project(<StickerOverlay>[
        _sticker(id: 's1', asset: 'assets/stickers/star.png'),
        _sticker(id: 's2', asset: 'assets/stickers/heart.png'),
      ]);

      expect(project.stickersAt(const Duration(seconds: 1)).length, 2);
      expect(project.stickersAt(const Duration(seconds: 9)), isEmpty);
      expect(project.stickerById('s2')!.asset, 'assets/stickers/heart.png');

      final EditorProject added = project.addSticker(_sticker(id: 's3'));
      expect(added.stickers.length, 3);

      final EditorProject removed = project.removeSticker('s1');
      expect(removed.stickers.length, 1);
      expect(removed.stickerById('s1'), isNull);

      // Updating an unknown id is a no-op, not a silent append.
      expect(project.updateSticker(_sticker(id: 'nope')).stickers.length, 2);
    });
  });

  group('sticker filtergraph', () {
    test('each sticker becomes a looped input with its own overlay', () {
      final EditorProject project = _project(<StickerOverlay>[
        _sticker(id: 's1', x: 0.25, y: 0.75, scaleRatio: 0.4),
        _sticker(
          id: 's2',
          asset: 'assets/stickers/heart.png',
          start: const Duration(seconds: 2),
          end: const Duration(milliseconds: 3700),
          scaleRatio: 0.2,
        ),
      ]);
      final List<String> args = _exportArgs(project);

      // One `-loop 1 -t <film length> -i <file>` per sticker, in document order.
      final int first = args.indexOf('/data/cache/s1.png');
      final int second = args.indexOf('/data/cache/s2.png');
      expect(first, greaterThan(0));
      expect(second, greaterThan(first));
      expect(args[first - 1], '-i');
      expect(args[first - 2], '3.7');

      final String graph = _graph(args);
      expect(graph, contains('scale2ref=w=ref_w*0.4:h=ow*ih/iw'));
      expect(graph, contains('main_w*0.25'));
      expect(graph, contains('main_h*0.75'));
      expect(graph, contains('scale2ref=w=ref_w*0.2:h=ow*ih/iw'));
      expect(graph, contains('between(t,1,3)'));
      expect(graph, contains('between(t,2,3.7)'));

      // The last sticker writes the graph's output label, which the encode
      // step maps.
      expect(graph.trimRight(), endsWith('[vout]'));
    });

    test('a sticker with no local image is an error, never a silent dropout',
        () {
      final EditorProject project = _project(<StickerOverlay>[_sticker()]);

      expect(
        () => _exportArgs(project, stickerPaths: const <String, String>{}),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('a project without stickers still produces the passthrough', () {
      final String graph = _graph(_exportArgs(_project(<StickerOverlay>[])));

      expect(graph, contains('[vtext]null[vout]'));
      expect(graph, isNot(contains('scale2ref')));
    });

    test('presets cover small, medium and large', () {
      expect(StickerOverlay.presetScales.length, 3);
      expect(
        StickerOverlay.presetScales.first,
        lessThan(StickerOverlay.presetScales.last),
      );
      for (final double preset in StickerOverlay.presetScales) {
        expect(
          preset,
          inInclusiveRange(
            StickerOverlay.minScaleRatio,
            StickerOverlay.maxScaleRatio,
          ),
        );
      }
      expect(bundledStickers.length, 8);
    });
  });
}
