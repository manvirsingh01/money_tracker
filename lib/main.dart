import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'auth/auth_service.dart';
import 'data/local_cipher.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // A widget that throws while building shows a small, readable message
  // instead of a blank grey screen in release builds.
  if (kReleaseMode) {
    ErrorWidget.builder = (details) => const Material(
          color: Colors.transparent,
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text("Something on this screen couldn't be shown.", textAlign: TextAlign.center),
            ),
          ),
        );
  }

  var firebaseReady = false;
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    firebaseReady = true;
  } catch (e) {
    // No google-services.json / GoogleService-Info.plist yet: run in guest mode.
    debugPrint('Firebase not configured, running in guest mode: $e');
  }

  final prefs = await SharedPreferences.getInstance();
  final auth = AuthService(firebaseReady: firebaseReady, prefs: prefs);
  await auth.init();
  // Device key for encrypting guest data at rest (security audit #6).
  final cipher = await LocalCipher.load();

  runApp(MoneyTrackerApp(auth: auth, prefs: prefs, cipher: cipher));
}
