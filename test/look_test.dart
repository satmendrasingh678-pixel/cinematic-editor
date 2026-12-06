import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cinematic_editor/core/video/ffmpeg_command_builder.dart';
import 'package:cinematic_editor/domain/entities/editor_project.dart';
import 'package:cinematic_editor/domain/entities/look.dart';
import 'package:cinematic_editor/domain/entities/template.dart';
import 'package:cinematic_editor/domain/entities/template_manifest.dart';
import 'package:cinematic_editor/domain/entities/timeline_clip.dart';

const FfmpegCommandBuilder builder = FfmpegCommandBuilder();

const LookPreset ember = LookPreset(
  id: 'look_ember',
  name: 'Ember',
  mood: 'Rust shadows, hard gold highlights',
  shadowTint: 0xFF1A1008,
  highlightTint: 0xFFE2A24B,
);

TimelineClip _clip(String id, {double seconds = 2}) => TimelineClip(
      id: id,
      sourcePath: '/data/$id.mp4',
      sourceStart: const Duration(milliseconds: 500),
      sourceEnd: Duration(milliseconds: 500 + (seconds * 1000).round()),
      label: id,
    );

EditorProject _project({Look? look}) => EditorProject(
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
      look: look,
    );

/// The export args with the look LUT resolved, the way the render service
/// hands them to the builder.
List<String> _exportArgs(EditorProject project) {
  return builder
      .buildExport(
        ExportRequest(
          project: project,
          outputPath: '/data/out.mp4',
          encoder: VideoEncoders.android,
          assetPaths: <String, String>{
            if (project.look != null)
              project.look!.preset.relativePath:
                  '/data/cache/${project.look!.preset.id}.cube',
          },
        ),
      )
      .args;
}

List<String> _previewArgs(EditorProject project) {
  return builder
      .buildPreview(
        PreviewRequest(
          project: project,
          outputPath: '/data/preview.mp4',
          assetPaths: <String, String>{
            if (project.look != null)
              project.look!.preset.relativePath:
                  '/data/cache/${project.look!.preset.id}.cube',
          },
        ),
      )
      .args;
}

String _graph(List<String> args) =>
    args[args.indexOf('-filter_complex') + 1];

void main() {
  group('bundled looks', () {
    test('every preset names a LUT that is actually in the app bundle', () {
      expect(bundledLooks, hasLength(6));
      expect(
        bundledLooks.map((LookPreset preset) => preset.id).toSet(),
        hasLength(bundledLooks.length),
        reason: 'ids double as file names, so they must be unique',
      );

      for (final LookPreset preset in bundledLooks) {
        expect(preset.relativePath, 'luts/${preset.id}.cube');
        expect(preset.assetPath, 'assets/${preset.relativePath}');
        expect(
          File(preset.assetPath).existsSync(),
          isTrue,
          reason: '${preset.assetPath} is missing — run tool/generate_luts.py',
        );
      }
    });

    test('a look is only rendered once it is visible', () {
      const Look off = Look(preset: ember, intensity: 0);
      const Look faint = Look(preset: ember, intensity: Look.minActive);
      const Look full = Look(preset: ember, intensity: 1);

      expect(off.isActive, isFalse);
      expect(faint.isActive, isFalse);
      expect(full.isActive, isTrue);
    });

    test('intensity is clamped and keeps the preset', () {
      const Look look = Look(preset: ember, intensity: 0.5);

      expect(look.withIntensity(2).intensity, 1.0);
      expect(look.withIntensity(-1).intensity, 0.0);
      expect(look.withIntensity(0.25).preset.id, 'look_ember');
    });

    test('picking and clearing a look leaves the rest of the edit alone', () {
      final EditorProject project = _project();
      final EditorProject looked = project.withLook(
        const Look(preset: ember, intensity: 0.8),
      );

      expect(looked.look!.preset.id, 'look_ember');
      expect(looked.clips.length, project.clips.length);
      expect(looked.duration, project.duration);

      final EditorProject dialled = looked.withLookIntensity(0.3);
      expect(dialled.look!.intensity, 0.3);

      expect(looked.withLook(null).look, isNull);

      // A slider tick with no look picked must not invent one.
      expect(project.withLookIntensity(0.4).look, isNull);
    });
  });

  group('look filtergraph', () {
    test('no look builds the graph it built before the feature', () {
      final String graph = _graph(_exportArgs(_project()));

      expect(graph, isNot(contains('lut3d')));
      expect(graph, contains('[vbase]null[vtext]'));
    });

    test('a look adds one lut3d stage on the finished picture', () {
      final String graph = _graph(
        _exportArgs(
          _project(look: const Look(preset: ember, intensity: 1)),
        ),
      );

      expect(
        graph,
        contains(
          'lut3d=file=/data/cache/look_ember.cube:interp=trilinear[vlook]',
        ),
      );
      // Read from vbase, so the grade lands once across the whole film rather
      // than twice when two clips cross-fade.
      expect(graph, contains('[vbase]lut3d='));
      expect(graph, isNot(contains('blend=all_expr')));
      expect(graph.trimRight(), endsWith('[vout]'));
    });

    test('strength blends the graded frame with the untouched one', () {
      final String graph = _graph(
        _exportArgs(
          _project(look: const Look(preset: ember, intensity: 0.35)),
        ),
      );

      expect(graph, contains('[vbase]format=yuv444p[lkvbase]'));
      expect(graph, contains('[lkvbase]split[lkovbase][lkgvbase]'));
      expect(graph, contains('[lkgvbase]lut3d='));
      // A is the untouched branch and B the graded one: 0.35 lets a third of
      // the look through, which is what the slider says.
      expect(
        graph,
        contains(
          "[lkovbase][lgrvbase]blend=all_expr='A*(1-0.35)+B*0.35'[lkbvbase]",
        ),
      );
      expect(graph, contains('[lkbvbase]format=yuv420p[vlook]'));
    });

    test('a look below the visible threshold is skipped, not half-applied', () {
      final String graph = _graph(
        _exportArgs(
          _project(look: const Look(preset: ember, intensity: 0.01)),
        ),
      );

      expect(graph, isNot(contains('lut3d')));
      expect(graph, contains('[vbase]null[vtext]'));
    });

    test('the 3-second preview grades the same way the export does', () {
      final String graph = _graph(
        _previewArgs(
          _project(look: const Look(preset: ember, intensity: 1)),
        ),
      );

      expect(
        graph,
        contains(
          'lut3d=file=/data/cache/look_ember.cube:interp=trilinear[vlook]',
        ),
      );
    });

    test('an unresolved LUT is an error, not a silently ungraded export', () {
      expect(
        () => builder.buildExport(
          ExportRequest(
            project: _project(look: const Look(preset: ember, intensity: 1)),
            outputPath: '/data/out.mp4',
            encoder: VideoEncoders.android,
          ),
        ),
        throwsA(
          isA<ArgumentError>().having(
            (ArgumentError error) => error.message,
            'message',
            contains('look_ember'),
          ),
        ),
      );
    });
  });
}
