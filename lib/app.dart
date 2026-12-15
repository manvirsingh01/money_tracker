import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai/assistant.dart';
import 'auth/auth_service.dart';
import 'data/firestore_repository.dart';
import 'data/local_cipher.dart';
import 'data/local_repository.dart';
import 'models/models.dart';
import 'state/finance_store.dart';
import 'state/ui_state.dart';
import 'ui/screens/home_shell.dart';
import 'ui/screens/sign_in_screen.dart';
import 'ui/theme.dart';

class MoneyTrackerApp extends StatelessWidget {
  const MoneyTrackerApp({super.key, required this.auth, required this.prefs, this.cipher});

  final AuthService auth;
  final SharedPreferences prefs;

  /// Encrypts guest data on this device; null keeps it as plain JSON.
  final LocalCipher? cipher;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: auth,
      child: Consumer<AuthService>(builder: (context, auth, _) {
        final user = auth.user;
        if (user == null) {
          return const _ThemedApp(settings: AppSettings(), home: SignInScreen());
        }
        return MultiProvider(
          key: ValueKey(user.storageKey),
          providers: [
            ChangeNotifierProvider<FinanceStore>(
              create: (_) => FinanceStore(
                user is GoogleUser ? FirestoreRepository(user.storageKey) : LocalRepository(prefs, cipher: cipher),
              ),
            ),
            // Ask Penny's chat: per account, in memory only.
            ChangeNotifierProvider<AssistantStore>(create: (c) => AssistantStore(c.read<FinanceStore>())),
            // Above the navigator so pushed screens (all expenses, details) share the month.
            ChangeNotifierProvider<UiState>(create: (_) => UiState()),
          ],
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
    return MaterialApp(
      title: 'Penny',
      debugShowCheckedModeBanner: false,
      themeMode: switch (settings.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      theme: buildTheme(brightness: Brightness.light, platform: defaultTargetPlatform),
      darkTheme: buildTheme(brightness: Brightness.dark, platform: defaultTargetPlatform),
      // §6.3: all colours cross-fade over .5 s.
      themeAnimationDuration: const Duration(milliseconds: 500),
      themeAnimationCurve: Curves.ease,
      home: home,
    );
  }
}
