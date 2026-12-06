import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shared handles so the screen can be swapped for fakes in tests.
final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

final storageProvider = Provider<FirebaseStorage>(
  (ref) => FirebaseStorage.instance,
);

const String templatesCollection = 'templates';
const String coursesCollection = 'courses';

/// The five launch templates — the same documents `tool/seed` writes.
///
/// Document ids are the slug, so this screen and the Node seeder overwrite the
/// same documents instead of creating duplicates. Field names match
/// `TemplateDto.fromDoc`, which is what the feed and the editor read: a
/// document with `title`/`imageUrl` (the old shape) parses as an unnamed
/// template with an empty `manifestPath`, which is what raised
/// ManifestUnavailableException.
const List<Map<String, Object?>> templateSeeds = <Map<String, Object?>>[
  <String, Object?>{
    'name': 'KGF Action Look',
    'slug': 'kgf_action',
    'category': 'action',
    'description':
        'Teal shadows, amber highlights and hard contrast — the Kannada '
            'blockbuster grade. Built for fast cuts on punches and dust.',
    'isPremium': true,
    'minClips': 4,
    'maxClips': 5,
    'manifestPath': 'templates/kgf_action/v1/manifest.json',
    'coverImageUrl': null,
    'previewVideoUrl': null,
    'minAppVersion': '0.1.0',
    'downloadCount': 0,
    'order': 10,
    'tags': <String>['action', 'teal-orange', 'high-contrast'],
  },
  <String, Object?>{
    'name': 'Interstellar Sci-Fi Look',
    'slug': 'interstellar_scifi',
    'category': 'scifi',
    'description':
        'Cool desaturated steel with a soft highlight roll-off. Slow pacing, '
            'long dissolves, a low drone under everything.',
    'isPremium': true,
    'minClips': 3,
    'maxClips': 4,
    'manifestPath': 'templates/interstellar_scifi/v1/manifest.json',
    'coverImageUrl': null,
    'previewVideoUrl': null,
    'minAppVersion': '0.1.0',
    'downloadCount': 0,
    'order': 20,
    'tags': <String>['sci-fi', 'desaturated', 'slow-burn'],
  },
  <String, Object?>{
    'name': 'Romantic Bollywood Look',
    'slug': 'romantic_bollywood',
    'category': 'romantic',
    'description':
        'Warm skin tones, lifted blacks and a gentle bloom — the monsoon-song '
            'grade. Best on golden-hour and wedding footage.',
    'isPremium': true,
    'minClips': 3,
    'maxClips': 5,
    'manifestPath': 'templates/romantic_bollywood/v1/manifest.json',
    'coverImageUrl': null,
    'previewVideoUrl': null,
    'minAppVersion': '0.1.0',
    'downloadCount': 0,
    'order': 30,
    'tags': <String>['romantic', 'warm', 'wedding'],
  },
  <String, Object?>{
    'name': 'Tarantino Crime Look',
    'slug': 'tarantino_crime',
    'category': 'crime',
    'description':
        'Grungy green-yellow cast, crushed blacks and a hard cut on every '
            'beat. Made for dialogue-heavy reels.',
    'isPremium': true,
    'minClips': 3,
    'maxClips': 5,
    'manifestPath': 'templates/tarantino_crime/v1/manifest.json',
    'coverImageUrl': null,
    'previewVideoUrl': null,
    'minAppVersion': '0.1.0',
    'downloadCount': 0,
    'order': 40,
    'tags': <String>['crime', 'grunge', 'hard-cuts'],
  },
  <String, Object?>{
    'name': 'Retro Bollywood 90s',
    'slug': 'retro_bollywood',
    'category': 'retro',
    'description':
        'Free template: warm halation, soft grain and a slow zoom — the 90s '
            'print look. Good first run on 3 clips.',
    'isPremium': false,
    'minClips': 3,
    'maxClips': 3,
    'manifestPath': 'templates/retro_bollywood/v1/manifest.json',
    'coverImageUrl': null,
    'previewVideoUrl': null,
    'minAppVersion': '0.1.0',
    'downloadCount': 0,
    'order': 50,
    'tags': <String>['retro', 'free', 'grain'],
  },
];

/// Render recipes uploaded to Storage at each template's `manifestPath`.
///
/// Same JSON `tool/seed` writes — `test/seed_catalogue_contract_test.dart`
/// checks that every manifest the catalogue ships stays parseable by
/// `TemplateManifest.fromJson`.
const Map<String, String> templateManifests = <String, String>{
  'kgf_action': r'''{"version":1,"clips":{"min":4,"max":5,"maxSecondsPerClip":2.2},"grade":{"lutPath":"luts/kgf_action.cube","lutMix":1,"contrast":1.12,"saturation":0.86,"brightness":-0.02,"vignette":true},"transition":{"type":"flash","duration":0.18},"timing":{"speed":0.9,"beatPerClip":2.2},"sfx":[{"file":"sfx/whoosh_low.m4a","atClip":1,"gain":0.4},{"file":"sfx/impact_boom.m4a","atClip":3,"gain":0.35}],"title":{"styleId":"bold_condensed","defaultText":"CHAPTER ONE","position":"lowerThird"},"music":{"file":"music/epic_bed.m4a","gain":0.5,"duckUnderDialogue":true},"export":{"width":1920,"height":1080,"fps":30,"bitrateKbps":12000,"audioBitrateKbps":192}}''',
  'interstellar_scifi':
      r'''{"version":1,"clips":{"min":3,"max":4,"maxSecondsPerClip":4},"grade":{"lutPath":"luts/interstellar_scifi.cube","lutMix":0.9,"contrast":1.04,"saturation":0.62,"brightness":0.01,"vignette":true},"transition":{"type":"fade","duration":0.6},"timing":{"speed":0.8,"beatPerClip":3.6},"sfx":[{"file":"sfx/drone_swell.m4a","atClip":1,"gain":0.3}],"title":{"styleId":"thin_serif_upper","defaultText":"BEYOND","position":"center"},"music":{"file":"music/organ_drone.m4a","gain":0.45,"duckUnderDialogue":true},"export":{"width":1920,"height":1080,"fps":24,"bitrateKbps":10000,"audioBitrateKbps":192}}''',
  'romantic_bollywood':
      r'''{"version":1,"clips":{"min":3,"max":5,"maxSecondsPerClip":3},"grade":{"lutPath":"luts/romantic_bollywood.cube","lutMix":0.85,"contrast":0.98,"saturation":1.12,"brightness":0.03,"vignette":false},"transition":{"type":"smoothleft","duration":0.45},"timing":{"speed":1,"beatPerClip":2.8},"sfx":[],"title":{"styleId":"script_thin","defaultText":"forever","position":"lowerThird"},"music":{"file":"music/strings_soft.m4a","gain":0.55,"duckUnderDialogue":true},"export":{"width":1920,"height":1080,"fps":30,"bitrateKbps":12000,"audioBitrateKbps":192}}''',
  'tarantino_crime':
      r'''{"version":1,"clips":{"min":3,"max":5,"maxSecondsPerClip":2},"grade":{"lutPath":"luts/tarantino_crime.cube","lutMix":1,"contrast":1.18,"saturation":0.78,"brightness":-0.03,"vignette":true},"transition":{"type":"fadeblack","duration":0.12},"timing":{"speed":1,"beatPerClip":1.8},"sfx":[{"file":"sfx/vinyl_needle.m4a","atClip":1,"gain":0.28}],"title":{"styleId":"bold_condensed","defaultText":"CHAPTER TWO","position":"lowerThird"},"music":{"file":"music/surf_rock.m4a","gain":0.6,"duckUnderDialogue":true},"export":{"width":1920,"height":1080,"fps":24,"bitrateKbps":11000,"audioBitrateKbps":192}}''',
  'retro_bollywood':
      r'''{"version":1,"clips":{"min":3,"max":3,"maxSecondsPerClip":3.5},"grade":{"lutPath":"luts/retro_bollywood.cube","lutMix":0.8,"contrast":1.02,"saturation":1.06,"brightness":0.02,"vignette":false},"transition":{"type":"circlecrop","duration":0.4},"timing":{"speed":0.95,"beatPerClip":3.2},"sfx":[],"title":{"styleId":"retro_fill","defaultText":"EK BAAR","position":"top"},"music":{"file":"music/retro_bed.m4a","gain":0.5,"duckUnderDialogue":true},"export":{"width":1920,"height":1080,"fps":30,"bitrateKbps":12000,"audioBitrateKbps":192}}''',
};

/// Two courses.
const List<Map<String, Object>> courseSeeds = <Map<String, Object>>[
  <String, Object>{
    'title': 'Getting Started with Templates',
    'description': 'How to pick, edit and share a template.',
    'instructorName': 'Alex Morgan',
    'level': 'beginner',
    'isPublished': true,
  },
  <String, Object>{
    'title': 'Designing for Small Screens',
    'description': 'Layout, type and spacing on a phone.',
    'instructorName': 'Priya Nair',
    'level': 'intermediate',
    'isPublished': true,
  },
];

class SeedDataScreen extends ConsumerStatefulWidget {
  const SeedDataScreen({super.key});

  @override
  ConsumerState<SeedDataScreen> createState() => _SeedDataScreenState();
}

class _SeedDataScreenState extends ConsumerState<SeedDataScreen> {
  bool _isSeeding = false;
  String? _message;
  bool _isError = false;

  Future<void> _seed() async {
    setState(() {
      _isSeeding = true;
      _message = null;
      _isError = false;
    });

    try {
      final FirebaseFirestore firestore = ref.read(firestoreProvider);
      final FirebaseStorage storage = ref.read(storageProvider);

      // Manifests first: a document whose manifestPath points at nothing is
      // exactly the state that broke the editor, so the documents only land
      // once every manifest is in Storage.
      for (final Map<String, Object?> seed in templateSeeds) {
        final String slug = seed['slug']! as String;
        final String path = seed['manifestPath']! as String;

        await storage.ref(path).putString(
              templateManifests[slug]!,
              format: PutStringFormat.raw,
              metadata: SettableMetadata(contentType: 'application/json'),
            );
      }

      // One batch: either all documents land or none do.
      final WriteBatch batch = firestore.batch();

      for (final Map<String, Object?> seed in templateSeeds) {
        final String slug = seed['slug']! as String;
        batch.set(
          firestore.collection(templatesCollection).doc(slug),
          <String, dynamic>{
            ...seed,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
        );
      }
      for (int i = 0; i < courseSeeds.length; i++) {
        batch.set(
          firestore.collection(coursesCollection).doc('seed_course_${i + 1}'),
          courseSeeds[i],
        );
      }

      await batch.commit();

      if (!mounted) return;
      setState(() {
        _message = 'Uploaded ${templateManifests.length} manifests to Storage '
            'and wrote ${templateSeeds.length} templates and '
            '${courseSeeds.length} courses. Open a template to try the editor.';
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _message = _explain(error);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _message = 'Could not seed: $error';
      });
    } finally {
      if (mounted) {
        setState(() => _isSeeding = false);
      }
    }
  }

  /// Turns the two failures this screen actually hits into instructions.
  String _explain(FirebaseException error) {
    final String code = error.code;
    if (code == 'unauthorized' || code == 'permission-denied') {
      return 'Storage refused the manifest upload ($code). Its rules must '
          'allow writes to "templates/**" for this account — or upload the '
          'manifests by hand / run tool/seed with a service account, which '
          'bypasses the rules.';
    }
    return 'Firebase error "$code": ${error.message ?? 'no details'}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Seed test data')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'Writes the launch catalogue to Firebase',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                '${templateManifests.length} manifests to Storage and '
                '${templateSeeds.length} documents in "$templatesCollection", '
                'plus ${courseSeeds.length} in "$coursesCollection". '
                'Document ids are the template slug, so running it again '
                'overwrites rather than duplicates.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _isSeeding ? null : _seed,
                child: _isSeeding
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Add test data'),
              ),
              if (_message != null) ...<Widget>[
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _isError
                        ? colors.errorContainer
                        : colors.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(
                        _isError
                            ? Icons.error_outline
                            : Icons.check_circle_outline,
                        color: _isError
                            ? colors.onErrorContainer
                            : colors.onSecondaryContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _message!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: _isError
                                ? colors.onErrorContainer
                                : colors.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
