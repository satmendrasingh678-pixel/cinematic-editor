import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../presentation/screens/backend_status/backend_status_screen.dart';
import '../../presentation/screens/editor/timeline_editor_screen.dart';
import '../../presentation/screens/home/home_screen.dart';
import '../../presentation/screens/seed_data_screen.dart';
import '../../presentation/screens/template_preview/template_preview_screen.dart';
import '../theme/theme.dart';

/// Route paths in one place so navigation calls never contain raw strings.
abstract final class AppRoutes {
  static const String home = '/';
  static const String status = '/status';
  static const String seed = '/seed';
  static const String template = '/template';
  static const String editor = '/editor';

  static String templateById(String id) => '$template/$id';
}

final GoRouter appRouter = GoRouter(
  initialLocation: AppRoutes.home,
  routes: <RouteBase>[
    GoRoute(
      path: AppRoutes.home,
      name: 'home',
      builder: (BuildContext context, GoRouterState state) =>
          const HomeScreen(),
    ),
    GoRoute(
      path: AppRoutes.seed,
      name: 'seedData',
      builder: (BuildContext context, GoRouterState state) =>
          const SeedDataScreen(),
    ),
    GoRoute(
      path: AppRoutes.status,
      name: 'status',
      builder: (BuildContext context, GoRouterState state) =>
          const BackendStatusScreen(),
    ),
    GoRoute(
      path: '${AppRoutes.template}/:id',
      name: 'template',
      builder: (BuildContext context, GoRouterState state) =>
          TemplatePreviewScreen(templateId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: AppRoutes.editor,
      name: 'editor',
      // The edit arrives as `extra`, so a reload without it goes home instead
      // of crashing on a null cast.
      redirect: (BuildContext context, GoRouterState state) =>
          state.extra is EditorLaunch ? null : AppRoutes.home,
      builder: (BuildContext context, GoRouterState state) {
        final EditorLaunch launch = state.extra! as EditorLaunch;
        return TimelineEditorScreen(launch: launch);
      },
    ),
  ],
  errorBuilder: (BuildContext context, GoRouterState state) => Scaffold(
    backgroundColor: AppColors.bg,
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Route not found: ${state.uri}',
              style: AppType.body14Muted,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpace.lg),
            FilledButton(
              onPressed: () => context.go(AppRoutes.home),
              child: const Text('Go home'),
            ),
          ],
        ),
      ),
    ),
  ),
);
