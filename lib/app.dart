import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/router/app_router.dart';
import 'core/theme/theme.dart';

class CinematicApp extends ConsumerWidget {
  const CinematicApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GoRouter router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'Cinematic Editor',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      // The product is dark-only by design: colour grading is judged against a
      // neutral theatre background, a light theme would lie about the LUT.
      darkTheme: buildAppTheme(),
      themeMode: ThemeMode.dark,
      routerConfig: router,
    );
  }
}
