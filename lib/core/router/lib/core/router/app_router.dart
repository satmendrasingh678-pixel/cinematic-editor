import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../presentation/screens/backend_status/backend_status_screen.dart';
import '../../presentation/screens/editor/timeline_editor_screen.dart';
import '../../presentation/screens/home/home_screen.dart';
import '../../presentation/screens/template_preview/template_preview_screen.dart';
import 'package:cinematic_editor/presentation/screens/seed_data_screen.dart';

/// Route paths in one place so navigation calls never contain raw strings.
abstract final class AppRoutes {
  static const String home = '/';
  static const String status = '/status';
  static const String template = '/template';
  static const String editor = '/editor';

  static String templateById(String id) => '$template/$id';
}

final routerProvider = Provider<GoRouter>((Ref ref) {
  return GoRouter(
    initialLocation: AppRoutes.home,
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.home,
        name: 'home',
        builder: (BuildContext context, GoRouterState state) =>
            const HomeScreen(),
        GoRoute(
  path: '/seed',
  name: 'seedData',
  builder: (BuildContext context, GoRouterState state) =>
      const SeedDataScreen(),
),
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
        // The edit is handed over as `extra` so there is no global "current
        // template" state to leak between sessions.
        redirect: (BuildContext context, GoRouterState state) =>
            state.extra is EditorLaunch ? null : AppRoutes.home,
        builder: (BuildContext context, GoRouterState state) {
          final EditorLaunch launch = state.extra! as EditorLaunch;
          return TimelineEditorScreen(launch: launch);
        },
      ),
    ],
    errorBuilder: (BuildContext context, GoRouterState state) => Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: Text('Route not found: ${state.uri}'),
      ),
    ),
  );
});
