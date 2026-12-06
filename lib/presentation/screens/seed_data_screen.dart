import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Firestore handle so the screen can be swapped for a fake in tests.
final firestoreProvider = Provider<FirebaseFirestore>(
  (ref) => FirebaseFirestore.instance,
);

const String templatesCollection = 'templates';
const String coursesCollection = 'courses';

/// Three templates. Document ids are fixed, so pressing the button twice
/// overwrites the same documents instead of creating duplicates.
const List<Map<String, Object>> templateSeeds = <Map<String, Object>>[
  <String, Object>{
    'title': 'Pitch Deck Outline',
    'description': 'A ten-slide structure for an investor pitch.',
    'category': 'Business',
    'isPremium': false,
    'imageUrl': 'https://picsum.photos/200',
  },
  <String, Object>{
    'title': 'Weekly Lesson Plan',
    'description': 'A ready-to-fill plan for a week of lessons.',
    'category': 'Education',
    'isPremium': false,
    'imageUrl': 'https://picsum.photos/200',
  },
  <String, Object>{
    'title': 'Product Launch Checklist',
    'description': 'Everything to confirm before a release goes live.',
    'category': 'Product',
    'isPremium': true,
    'imageUrl': 'https://picsum.photos/200',
  },
];

/// Two courses.
const List<Map<String, Object>> courseSeeds = <Map<String, Object>>[
  <String, Object>{
    'title': 'Getting Started with Templates',
    'description': 'How to pick, edit and share a template.',
    'instructor': 'Alex Morgan',
    'level': 'Beginner',
    'isPublished': true,
  },
  <String, Object>{
    'title': 'Designing for Small Screens',
    'description': 'Layout, type and spacing on a phone.',
    'instructor': 'Priya Nair',
    'level': 'Intermediate',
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

      // One batch: either all five documents land or none do.
      final WriteBatch batch = firestore.batch();

      for (int i = 0; i < templateSeeds.length; i++) {
        batch.set(
          firestore
              .collection(templatesCollection)
              .doc('seed_template_${i + 1}'),
          templateSeeds[i],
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
        _message = 'Added ${templateSeeds.length} templates and '
            '${courseSeeds.length} courses. Reopen the app to see them.';
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      setState(() {
        _isError = true;
        _message = error.code == 'permission-denied'
            ? 'Firestore refused the write (permission-denied). Your rules '
                'must allow writes to "$templatesCollection" and '
                '"$coursesCollection" for a signed-in user.'
            : 'Firestore error "${error.code}": ${error.message ?? 'no details'}';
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
                'Writes test documents to Firestore',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                '${templateSeeds.length} documents in "$templatesCollection", '
                '${courseSeeds.length} in "$coursesCollection". '
                'Document ids are fixed, so running it again overwrites them '
                'rather than adding duplicates.',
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
