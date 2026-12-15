import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_service.dart';
import '../../secure/backup_service.dart';
import '../../secure/security_prefs.dart';
import '../../split/split_store.dart';
import '../../state/finance_store.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import 'onboarding_screen.dart';
import 'security_screen.dart';

/// First run for a Google account on this phone: if an encrypted backup
/// exists (e.g. the user changed phones), offer to restore it before setup.
class FirstRunGate extends StatefulWidget {
  const FirstRunGate({super.key});

  @override
  State<FirstRunGate> createState() => _FirstRunGateState();
}

class _FirstRunGateState extends State<FirstRunGate> {
  static final _checked = <String>{}; // once per account per app run
  BackupListing? _found;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthService>().user;
    if (user is! GoogleUser || _checked.contains(user.storageKey)) {
      _checking = false;
      return;
    }
    _checked.add(user.storageKey);
    BackupService(uid: user.storageKey, prefs: context.read<SecurityPrefs>())
        .find()
        .timeout(const Duration(seconds: 15))
        .then((l) => mounted ? setState(() {
              _found = l;
              _checking = false;
            }) : null, onError: (_) => mounted ? setState(() => _checking = false) : null);
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final found = _found;
    if (found == null) return const OnboardingScreen();
    final t = context.mt;
    final uid = (context.read<AuthService>().user as GoogleUser).storageKey;
    final when = found.createdAt;
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Penny(mood: PennyMood.cheer, size: 130),
                const SizedBox(height: 18),
                Text('Welcome back!', style: MtText.title(t.ink), textAlign: TextAlign.center),
                const SizedBox(height: 10),
                Text(
                  'We found your end-to-end encrypted backup'
                  '${when == null ? '' : ' from ${when.day}/${when.month}/${when.year}'}. '
                  'Unlock it with your passphrase or recovery code to bring your data to this phone.',
                  style: MtText.bodyLarge(t.muted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 26),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RestoreScreen(uid: uid))),
                  child: const Text('Restore my data'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  onPressed: () => setState(() => _found = null),
                  child: const Text('Start fresh instead'),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Runs the daily encrypted backup when the app opens or comes back.
class AutoBackup extends StatefulWidget {
  const AutoBackup({super.key, required this.child});
  final Widget child;

  @override
  State<AutoBackup> createState() => _AutoBackupState();
}

class _AutoBackupState extends State<AutoBackup> with WidgetsBindingObserver {
  bool _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _run();
  }

  Future<void> _run() async {
    if (_running || !mounted) return;
    final user = context.read<AuthService>().user;
    final store = context.read<FinanceStore>();
    if (user is! GoogleUser || !store.ready || !store.settings.onboarded) return;
    _running = true;
    await BackupService(uid: user.storageKey, prefs: context.read<SecurityPrefs>()).backupIfDue(store, split: context.read<SplitStore>());
    _running = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
