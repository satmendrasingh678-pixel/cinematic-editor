import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'presentation/providers/content_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (kIsWeb) {
    // Flutter paints web UI on a canvas; turning the semantics tree on keeps the
    // browser preview readable (and screen-reader friendly) at no cost.
    SemanticsBinding.instance.ensureSemantics();
  }

  final FirebaseBootstrapResult bootstrap = await bootstrapFirebase();

  runApp(
    ProviderScope(
      overrides: [
        firebaseStatusProvider.overrideWithValue(bootstrap),
      ],
      child: const CinematicApp(),
    ),
  );
}
