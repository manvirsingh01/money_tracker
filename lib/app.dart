import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai/assistant.dart';
import 'auth/auth_service.dart';
import 'data/local_cipher.dart';
import 'data/local_repository.dart';
import 'models/models.dart';
import 'secure/app_lock.dart';
import 'secure/cloud_backup.dart';
import 'secure/security_prefs.dart';
import 'split/split_store.dart';
import 'ui/screens/restore_offer.dart';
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
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider<SecurityPrefs>(create: (_) => SecurityPrefs(prefs)),
      ],
      child: Consumer<AuthService>(builder: (context, auth, _) {
        final user = auth.user;
        if (user == null) {
          return const _ThemedApp(settings: AppSettings(), home: SignInScreen());
        }
        // Everything lives on this phone, encrypted. A Google account is only
        // used for the optional end-to-end encrypted backup.
        if (user is GoogleUser && !context.read<SecurityPrefs>().migrated(user.storageKey)) {
          return _ThemedApp(
            settings: const AppSettings(),
            home: _MoveToDevice(key: ValueKey(user.storageKey), user: user, prefs: prefs, cipher: cipher),
          );
        }
        return MultiProvider(
          key: ValueKey(user.storageKey),
          providers: [
            ChangeNotifierProvider<FinanceStore>(
              create: (_) => FinanceStore(LocalRepository(prefs, namespace: user.localNamespace, cipher: cipher)),
            ),
            // Split bills: on this phone, encrypted with the same key.
            ChangeNotifierProvider<SplitStore>(
              create: (c) => SplitStore(prefs,
                  namespace: user.localNamespace,
                  cipher: cipher,
                  finance: c.read<FinanceStore>(),
                  defaultName: user is GoogleUser ? user.displayName.split(' ').first : null),
            ),
            // Ask Penny's chat: per account, in memory only.
            ChangeNotifierProvider<AssistantStore>(
              create: (c) => AssistantStore(c.read<FinanceStore>(), split: c.read<SplitStore>()),
            ),
            // Above the navigator so pushed screens (all expenses, details) share the month.
            ChangeNotifierProvider<UiState>(create: (_) => UiState()),
          ],
          child: Consumer<FinanceStore>(
            builder: (_, store, _) => _ThemedApp(settings: store.settings, home: const AppLockGate(child: AutoBackup(child: HomeShell()))),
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

/// One-time move for accounts from before 1.4, whose data was kept readable
/// in Firestore: copy it onto this phone (encrypted), then use only that.
/// The readable cloud copy can be deleted in Privacy & security.
class _MoveToDevice extends StatefulWidget {
  const _MoveToDevice({super.key, required this.user, required this.prefs, required this.cipher});
  final GoogleUser user;
  final SharedPreferences prefs;
  final LocalCipher? cipher;

  @override
  State<_MoveToDevice> createState() => _MoveToDeviceState();
}

class _MoveToDeviceState extends State<_MoveToDevice> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _failed = false);
    final sec = context.read<SecurityPrefs>();
    final uid = widget.user.storageKey;
    try {
      if (!LocalRepository.hasData(widget.prefs, widget.user.localNamespace)) {
        await LegacyCloud.moveToDevice(uid, LocalRepository(widget.prefs, namespace: widget.user.localNamespace, cipher: widget.cipher));
      }
      await sec.setMigrated(uid);
      if (mounted) context.read<AuthService>().refresh();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_failed) ...[
                const Icon(Icons.cloud_off_rounded, size: 56),
                const SizedBox(height: 16),
                const Text("Couldn't reach your old cloud data", textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                const Text('Penny now keeps your data on this phone, encrypted. Connect to the internet once so it can be moved here.',
                    textAlign: TextAlign.center),
                const SizedBox(height: 20),
                FilledButton(onPressed: _run, child: const Text('Try again')),
              ] else ...[
                const CircularProgressIndicator(),
                const SizedBox(height: 20),
                const Text('Moving your data onto this phone…', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                const Text('From now on it is stored here, encrypted.', textAlign: TextAlign.center),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
