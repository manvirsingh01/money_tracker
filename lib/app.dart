import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth/auth_service.dart';
import 'data/firestore_repository.dart';
import 'data/local_repository.dart';
import 'models/models.dart';
import 'state/finance_store.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/sign_in_screen.dart';
import 'ui/theme.dart';

class MoneyTrackerApp extends StatelessWidget {
  const MoneyTrackerApp({super.key, required this.auth, required this.prefs});

  final AuthService auth;
  final SharedPreferences prefs;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: auth,
      child: Consumer<AuthService>(builder: (context, auth, _) {
        final user = auth.user;
        if (user == null) {
          return const _ThemedApp(settings: AppSettings(), home: SignInScreen());
        }
        return ChangeNotifierProvider<FinanceStore>(
          key: ValueKey(user.storageKey),
          create: (_) => FinanceStore(
            user is GoogleUser ? FirestoreRepository(user.storageKey) : LocalRepository(prefs),
          ),
          child: Consumer<FinanceStore>(
            builder: (_, store, _) => _ThemedApp(settings: store.settings, home: const HomeShell()),
          ),
        );
      }),
    );
  }
}

class _ThemedApp extends StatelessWidget {
  const _ThemedApp({required this.settings, required this.home});
  final AppSettings settings;
  final Widget home;

  @override
  Widget build(BuildContext context) {
    final platform = switch (settings.designStyle) {
      'material' => TargetPlatform.android,
      'cupertino' => TargetPlatform.iOS,
      _ => defaultTargetPlatform,
    };
    final seed = Color(settings.seedColor);
    return MaterialApp(
      title: 'Money Tracker',
      debugShowCheckedModeBanner: false,
      themeMode: switch (settings.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      theme: buildTheme(brightness: Brightness.light, seed: seed, platform: platform),
      darkTheme: buildTheme(brightness: Brightness.dark, seed: seed, platform: platform),
      themeAnimationDuration: const Duration(milliseconds: 400),
      home: home,
    );
  }
}
