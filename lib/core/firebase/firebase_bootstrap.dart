import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Result of starting Firebase, so the first screen can be honest about the
/// state of the project instead of showing an empty feed.
enum FirebaseStatus {
  /// `initializeApp()` succeeded and Firestore/Storage are usable.
  ready,

  /// No `google-services.json` / `GoogleService-Info.plist` in the platform
  /// folders yet — the developer has not linked a Firebase project.
  notConfigured,

  /// Firebase was configured but startup threw (bad plist, wrong bundle id).
  failed,
}

class FirebaseBootstrapResult {
  const FirebaseBootstrapResult(
    this.status, {
    this.message,
    this.isSignedIn = false,
  });

  final FirebaseStatus status;
  final String? message;

  /// Whether a session exists. Public reads (courses/templates) work without
  /// one; per-user writes (`users/{uid}/projects`) need it.
  final bool isSignedIn;

  bool get isReady => status == FirebaseStatus.ready;
}

/// Initialises Firebase from the native config files
/// (`android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`),
/// then makes sure the user has *some* session.
///
/// Anonymous auth is the right default here: it gives every device a stable uid
/// for drafts and exports without a sign-up wall, and a later email/Google
/// sign-in can upgrade the same account instead of losing the user's projects.
Future<FirebaseBootstrapResult> bootstrapFirebase() async {
  // Web is not a shipping target — it exists only so the UI can be reviewed in
  // a browser. Without a Firebase *web* config the JS SDK cannot start, and
  // that is expected; mobile builds read the native config files below.
  if (kIsWeb) {
    return const FirebaseBootstrapResult(
      FirebaseStatus.notConfigured,
      message: 'web preview target: no Firebase web config',
    );
  }

  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } on FirebaseException catch (e) {
    // The common case: the platform config file is missing.
    debugPrint('Firebase.initializeApp failed: ${e.code} ${e.message}');
    return FirebaseBootstrapResult(
      FirebaseStatus.notConfigured,
      message: '${e.code}: ${e.message ?? 'no details'}',
    );
  } catch (e) {
    debugPrint('Firebase.initializeApp failed: $e');
    return FirebaseBootstrapResult(FirebaseStatus.failed, message: '$e');
  }

  bool signedIn = false;
  try {
    final FirebaseAuth auth = FirebaseAuth.instance;
    if (auth.currentUser == null) {
      await auth.signInAnonymously();
    }
    signedIn = auth.currentUser != null;
  } on FirebaseAuthException catch (e) {
    // Anonymous provider disabled in the console, or no network. Browsing still
    // works because courses/templates are public reads.
    debugPrint('Anonymous sign-in unavailable (${e.code}): ${e.message}');
  } catch (e) {
    debugPrint('Anonymous sign-in failed: $e');
  }

  return FirebaseBootstrapResult(
    FirebaseStatus.ready,
    isSignedIn: signedIn,
  );
}
