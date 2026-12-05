import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_bootstrap.dart';
import '../../../core/theme/theme.dart';
import '../../../domain/entities/course.dart';
import '../../../domain/entities/template.dart';
import '../../providers/content_providers.dart';

/// First screen of the app while Parts 3–4 are being built.
///
/// It is a real diagnostic, not a placeholder: it proves the Firebase wiring and
/// shows live document counts, so after running the seed script you can see 5
/// templates and 3 courses arrive straight from Firestore.
class BackendStatusScreen extends ConsumerWidget {
  const BackendStatusScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FirebaseBootstrapResult status = ref.watch(firebaseStatusProvider);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.xl,
            AppSpace.xl,
            AppSpace.xl,
            AppSpace.xxxl,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const _Eyebrow('CINEMATIC EDITOR · PARTS 1–2'),
              const SizedBox(height: AppSpace.lg),
              Text('Backend\nstatus', style: AppType.display34),
              const SizedBox(height: AppSpace.md),
              Text(
                'Courses, templates and the render pipeline all read from the '
                'same project. Nothing here is mocked: these numbers come from '
                'your Firestore.',
                style: AppType.body14Muted,
              ),
              const SizedBox(height: AppSpace.xl),
              _StatusRow(status: status),
              const SizedBox(height: AppSpace.xl),
              if (status.isReady)
                const _LiveContent()
              else
                _SetupChecklist(detail: status.message),
            ],
          ),
        ),
      ),
    );
  }
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(width: 24, height: 2, color: AppColors.accent),
        const SizedBox(width: AppSpace.sm),
        Text(text, style: AppType.label12),
      ],
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.status});

  final FirebaseBootstrapResult status;

  @override
  Widget build(BuildContext context) {
    final (Color colour, String title, String subtitle) = switch (status.status) {
      FirebaseStatus.ready => (
          AppColors.success,
          'Firestore connected',
          status.isSignedIn
              ? 'Session ready — drafts can be saved per user.'
              : 'Read-only mode: anonymous sign-in is disabled.',
        ),
      FirebaseStatus.notConfigured => (
          AppColors.accent,
          'Firebase not linked yet',
          'No google-services.json / GoogleService-Info.plist found.',
        ),
      FirebaseStatus.failed => (
          AppColors.danger,
          'Firebase failed to start',
          status.message ?? 'Unknown error',
        ),
    };

    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.largeAll,
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            margin: const EdgeInsets.only(top: 6),
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppType.title17),
                const SizedBox(height: AppSpace.xs),
                Text(subtitle, style: AppType.body14Muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Live Firestore content — the visible proof that seeding worked.
class _LiveContent extends ConsumerWidget {
  const _LiveContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Template>> templates = ref.watch(templatesProvider);
    final AsyncValue<List<Course>> courses = ref.watch(coursesProvider);

    // Riverpod 3 keeps `isLoading` true when a stream fails before emitting
    // any data, so the error must win over the loading skeleton — otherwise a
    // Firestore failure leaves the screen spinning forever with no Retry.
    final Object? error = templates.error ?? courses.error;
    if (error != null) {
      return _ErrorBlock(
        message: '$error',
        onRetry: () {
          ref.invalidate(templatesProvider);
          ref.invalidate(coursesProvider);
        },
      );
    }

    if (templates.isLoading || courses.isLoading) {
      return const _LoadingBlock();
    }

    final List<Template> templateList = templates.value ?? const <Template>[];
    final List<Course> courseList = courses.value ?? const <Course>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _StatTile(
                value: '${templateList.length}',
                label: 'TEMPLATES',
                note: templateList.isEmpty ? 'run the seed script' : 'in Firestore',
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: _StatTile(
                value: '${courseList.length}',
                label: 'COURSES',
                note: courseList.isEmpty ? 'run the seed script' : 'in Firestore',
              ),
            ),
          ],
        ),
        if (templateList.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.xl),
          const _SectionLabel('TEMPLATES'),
          const SizedBox(height: AppSpace.sm),
          for (final Template t in templateList) _ListRow(
            title: t.name,
            trailing: t.isPremium ? 'PRO' : 'FREE',
            subtitle: '${t.category.label} · ${t.minClips}–${t.maxClips} clips',
          ),
        ],
        if (courseList.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.xl),
          const _SectionLabel('COURSES'),
          const SizedBox(height: AppSpace.sm),
          for (final Course c in courseList) _ListRow(
            title: c.title,
            trailing: '${c.lessonCount} lessons',
            subtitle: '${c.level.label} · ${c.language.toUpperCase()}',
          ),
        ],
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.value,
    required this.label,
    required this.note,
  });

  final String value;
  final String label;
  final String note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.largeAll,
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            value,
            style: AppType.display34.copyWith(color: AppColors.accent),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(label, style: AppType.label12),
          const SizedBox(height: AppSpace.xs),
          Text(note, style: AppType.numeric11Muted),
        ],
      ),
    );
  }
}

class _ListRow extends StatelessWidget {
  const _ListRow({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppType.title17),
                const SizedBox(height: 2),
                Text(subtitle, style: AppType.body14Muted),
              ],
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Text(trailing, style: AppType.numeric11Muted),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: AppType.label12);
  }
}

class _LoadingBlock extends StatelessWidget {
  const _LoadingBlock();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        for (int i = 0; i < 3; i++)
          Container(
            height: 56,
            margin: const EdgeInsets.only(bottom: AppSpace.md),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadius.largeAll,
            ),
          ),
      ],
    );
  }
}

class _ErrorBlock extends StatelessWidget {
  const _ErrorBlock({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.largeAll,
        border: Border.all(color: AppColors.danger),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Could not read Firestore', style: AppType.title17),
          const SizedBox(height: AppSpace.sm),
          Text(message, style: AppType.body14Muted),
          const SizedBox(height: AppSpace.md),
          OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

/// Shown until the Firebase project is linked. Each step is the exact command
/// or console action, so there is nothing to guess.
class _SetupChecklist extends StatelessWidget {
  const _SetupChecklist({this.detail});

  final String? detail;

  @override
  Widget build(BuildContext context) {
    const List<(String, String)> steps = <(String, String)>[
      ('Link the project', 'flutterfire configure --project=<your-id>'),
      ('Auth', 'Firebase console → Authentication → enable Anonymous'),
      ('Rules', 'firebase deploy --only firestore:rules,storage'),
      ('Seed content', 'cd tool/seed && npm install && npm run seed'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(AppSpace.lg),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppRadius.largeAll,
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('To finish setup', style: AppType.title17),
              const SizedBox(height: AppSpace.md),
              for (int i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${i + 1}',
                        style: AppType.numeric13.copyWith(
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(steps[i].$1, style: AppType.title17),
                            const SizedBox(height: 2),
                            Text(steps[i].$2, style: AppType.numeric13),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (detail != null) ...<Widget>[
          const SizedBox(height: AppSpace.md),
          Text('Details: $detail', style: AppType.numeric11Muted),
        ],
      ],
    );
  }
}
