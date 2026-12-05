import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/theme.dart';
import '../../../domain/entities/course.dart';
import '../../../domain/entities/template.dart';
import '../../providers/content_providers.dart';
import '../../widgets/template_card.dart';
import 'package:go_router/go_router.dart';

/// Home: pick a look, or learn the craft.
///
/// One job per section — the template rail is the entry point to the editor,
/// the Learn list is the entry point to the courses — and every async section
/// has three visible states (loading, empty, error) so a half-configured
/// backend never shows a blank screen.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Template>> templates =
        ref.watch(templatesProvider);
    final AsyncValue<List<Course>> courses = ref.watch(coursesProvider);

    return Scaffold( 
      backgroundColor: AppColors.bg,
  floatingActionButton: FloatingActionButton.extended(
    onPressed: () => context.push('/seed'),
    icon: const Icon(Icons.dataset_outlined),
    label: const Text('Seed test data'),
  ),
  body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.accent,
          backgroundColor: AppColors.surfaceRaised,
          onRefresh: () async {
            ref.invalidate(templatesProvider);
            ref.invalidate(coursesProvider);
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: _Header(
                  onStatus: () => context.push('/status'),
                ),
              ),
              SliverToBoxAdapter(
                child: _SectionTitle(
                  title: 'Cinematic templates',
                  subtitle: 'A look, a transition and a sound bed in one tap.',
                  trailing: '${templates.value?.length ?? 0}',
                ),
              ),
              SliverToBoxAdapter(
                child: _TemplateRail(asyncTemplates: templates),
              ),
              const SliverToBoxAdapter(
                child: _SectionTitle(
                  title: 'Learn the craft',
                  subtitle: 'Hollywood and Bollywood editing, lesson by lesson.',
                ),
              ),
              _CourseList(asyncCourses: courses),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.xxxl)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onStatus});

  final VoidCallback onStatus;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'CINEMATIC EDITOR',
                  style: AppType.label12.copyWith(
                    color: AppColors.accent,
                    letterSpacing: 2.4,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Backend status',
                onPressed: onStatus,
                icon: const Icon(Icons.sensors_outlined,
                    color: AppColors.muted, size: 20),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Text('Edit like\nthe movies.', style: AppType.display34),
          const SizedBox(height: AppSpace.sm),
          Text(
            'Import clips, pick a look, and the template grades, '
            'transitions and scores them for you.',
            style: AppType.body14Muted,
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xl,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppType.title20),
                const SizedBox(height: 2),
                Text(subtitle, style: AppType.body14Muted),
              ],
            ),
          ),
          if (trailing != null)
            Text(trailing!, style: AppType.numeric13),
        ],
      ),
    );
  }
}

/// Horizontal poster rail. Height is fixed so the sliver does not jump when the
/// list arrives.
class _TemplateRail extends StatelessWidget {
  const _TemplateRail({required this.asyncTemplates});

  final AsyncValue<List<Template>> asyncTemplates;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 300,
      child: asyncTemplates.when(
        loading: () => const _RailSkeleton(),
        error: (Object error, StackTrace stack) => _RailError(
          message: '$error',
          onRetry: () {},
        ),
        data: (List<Template> templates) {
          if (templates.isEmpty) {
            return const _RailEmpty();
          }
          final List<Template> ordered = <Template>[...templates]
            ..sort((Template a, Template b) => a.order.compareTo(b.order));
          return ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            itemCount: ordered.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpace.md),
            itemBuilder: (BuildContext context, int index) {
              final Template template = ordered[index];
              return TemplateCard(
                template: template,
                onTap: () => context.push('/template/${template.id}'),
              );
            },
          );
        },
      ),
    );
  }
}

class _RailSkeleton extends StatelessWidget {
  const _RailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      itemCount: 3,
      separatorBuilder: (_, _) => const SizedBox(width: AppSpace.md),
      itemBuilder: (_, _) => Container(
        width: 208,
        decoration: const BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppRadius.largeAll,
        ),
      ),
    );
  }
}

class _RailEmpty extends StatelessWidget {
  const _RailEmpty();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      child: _Notice(
        icon: Icons.movie_filter_outlined,
        title: 'No templates yet',
        body: 'Run the seed script to publish the launch looks.',
      ),
    );
  }
}

class _RailError extends StatelessWidget {
  const _RailError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
      child: _Notice(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load templates',
        body: message,
      ),
    );
  }
}

class _CourseList extends ConsumerWidget {
  const _CourseList({required this.asyncCourses});

  final AsyncValue<List<Course>> asyncCourses;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return asyncCourses.when(
      loading: () => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpace.lg),
          child: _Notice(
            icon: Icons.play_circle_outline,
            title: 'Loading courses',
            body: 'Reading the Learn collection.',
          ),
        ),
      ),
      error: (Object error, StackTrace stack) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
          child: _Notice(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load courses',
            body: '$error',
            action: TextButton(
              onPressed: () => ref.invalidate(coursesProvider),
              child: Text('Retry', style: AppType.body14.copyWith(
                color: AppColors.accent,
              )),
            ),
          ),
        ),
      ),
      data: (List<Course> courses) {
        if (courses.isEmpty) {
          return const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpace.lg),
              child: _Notice(
                icon: Icons.school_outlined,
                title: 'No courses yet',
                body: 'Run the seed script to publish the launch courses.',
              ),
            ),
          );
        }
        final List<Course> ordered = <Course>[...courses]
          ..sort((Course a, Course b) => a.order.compareTo(b.order));
        return SliverList.separated(
          itemCount: ordered.length,
          separatorBuilder: (_, _) => const Divider(
            height: 1,
            color: AppColors.border,
            indent: AppSpace.lg,
            endIndent: AppSpace.lg,
          ),
          itemBuilder: (BuildContext context, int index) =>
              _CourseRow(course: ordered[index]),
        );
      },
    );
  }
}

class _CourseRow extends StatelessWidget {
  const _CourseRow({required this.course});

  final Course course;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md,
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.surfaceRaised,
              borderRadius: AppRadius.smallAll,
            ),
            child: const Icon(Icons.play_arrow_rounded,
                color: AppColors.accent, size: 26),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(course.title, style: AppType.title17),
                const SizedBox(height: 2),
                Text(
                  '${course.level.label} · ${course.lessonCount} lessons',
                  style: AppType.body14Muted,
                ),
              ],
            ),
          ),
          if (course.isPremium)
            Text('PRO', style: AppType.label12.copyWith(color: AppColors.accent)),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadius.largeAll,
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: AppColors.muted, size: 22),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(title, style: AppType.title17),
                const SizedBox(height: 2),
                Text(body, style: AppType.body14Muted),
                if (action != null) ...<Widget>[
                  const SizedBox(height: AppSpace.sm),
                  action!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
String? _asText(Object? value) => value is String ? value : null;
