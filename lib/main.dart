import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'auth/auth_service.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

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

  runApp(MoneyTrackerApp(auth: auth, prefs: prefs));
}
