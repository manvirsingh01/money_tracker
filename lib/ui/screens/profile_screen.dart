import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_service.dart';
import '../../state/finance_store.dart';
import '../../update/update_service.dart';
import '../design/motion.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../widgets/common.dart';
import '../../secure/security_prefs.dart';
import 'import_screen.dart';
import 'security_screen.dart';
import 'lists_screens.dart';
import 'onboarding_screen.dart';
import 'setup_screen.dart';

/// Round avatar: the Google photo, or initials on the accent colour.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final user = context.watch<AuthService>().user;
    final photo = user?.photoUrl;
    final name = user?.displayName ?? 'Guest';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: t.accentSoft, shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: photo != null && photo.isNotEmpty
          ? Image.network(photo, width: size, height: size, fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _initials(name, t))
          : _initials(name, t),
    );
  }

  Widget _initials(String name, MtColors t) => Text(
        initialsOf(name),
        style: MtText.initials(t.accentInk).copyWith(fontSize: size * .34),
      );
}

/// Opened from the avatar on Home: who you are, your data, and settings.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final auth = context.watch<AuthService>();
    final store = context.watch<FinanceStore>();
    final user = auth.user;
    final google = user is GoogleUser;
    void push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(24, 8, 24, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          Rise(
            child: Column(children: [
              const ProfileAvatar(size: 96),
              const SizedBox(height: 14),
              Text(user?.displayName ?? 'Guest', style: MtText.section(t.ink), textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(
                google ? (user.email ?? 'Signed in with Google') : 'Guest · data only on this phone',
                style: MtText.small(t.muted),
                textAlign: TextAlign.center,
              ),
            ]),
          ),
          const SizedBox(height: 20),
          Rise(
            delay: const Duration(milliseconds: 60),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(20)),
              child: Row(children: [
                const Penny(mood: PennyMood.happy, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    google
                        ? (context.watch<SecurityPrefs>().backupOn(user.storageKey)
                            ? 'Your ${store.expenses.length} expenses are on this phone, with an end-to-end encrypted backup.'
                            : 'Your ${store.expenses.length} expenses are only on this phone. Turn on encrypted backup in Privacy & security.')
                        : 'You have ${store.expenses.length} expenses on this phone. Sign in with Google to back them up, end-to-end encrypted.',
                    style: MtText.body(t.accentInk),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 20),
          Rise(
            delay: const Duration(milliseconds: 120),
            child: _Group(children: [
              _Row('Privacy & security', 'Lock, backup', () => push(const SecurityScreen())),
              _Row('Import a statement', 'CSV, Excel', () => push(const ImportScreen())),
              _Row('Categories', '${store.categories.length}', () => push(const CategoriesScreen())),
              _Row('Payment modes', '${store.paymentModes.length}', () => push(const PaymentModesScreen())),
              _Row('All settings', null, () => push(const SetupScreen())),
            ]),
          ),
          const SizedBox(height: 14),
          Rise(
            delay: const Duration(milliseconds: 180),
            child: _Group(children: [
              _Row('Run setup & tour again', null, () => Navigator.of(context).push(MaterialPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (ctx) => OnboardingScreen(onDone: () => Navigator.of(ctx).pop()),
                  ))),
              if (UpdateService.enabled)
                _Row('Check for updates', null, () async {
                  toast(context, 'Checking for updates…');
                  final u = await UpdateService.check(ignoreSkipped: true);
                  if (!context.mounted) return;
                  if (u == null) {
                    toast(context, 'You have the latest version.');
                  } else {
                    await showUpdateDialog(context, u);
                  }
                }),
            ]),
          ),
          const SizedBox(height: 14),
          Rise(
            delay: const Duration(milliseconds: 240),
            child: _Group(children: [
              _Row(google ? 'Sign out' : 'Leave guest mode', null, () async {
                if (google) {
                  final ok = await confirm(
                    context,
                    title: 'Sign out?',
                    message: 'Your data stays on this phone. Back it up first if you plan to remove it.',
                    action: 'Sign out',
                  );
                  if (!ok || !context.mounted) return;
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  await auth.signOut();
                  return;
                }
                final choice = await showAdaptiveDialog<String>(
                  context: context,
                  builder: (ctx) => AlertDialog.adaptive(
                    title: const Text('Leave guest mode?'),
                    content: const Text(
                      'Guest data is kept only on this phone. Keep it if you will come back as guest, '
                      'or erase it so nobody else using this phone can see it.',
                    ),
                    actions: [
                      adaptiveAction(ctx, label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
                      adaptiveAction(ctx, label: 'Erase & leave', destructive: true, onPressed: () => Navigator.pop(ctx, 'erase')),
                      adaptiveAction(ctx, label: 'Keep & leave', onPressed: () => Navigator.pop(ctx, 'keep')),
                    ],
                  ),
                );
                if (choice == null || !context.mounted) return;
                Navigator.of(context).popUntil((r) => r.isFirst);
                await auth.signOut(eraseGuestData: choice == 'erase');
              }, color: t.coral),
            ]),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Container(
      decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Container(height: 1, color: t.track)),
          children[i],
        ],
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.title, this.value, this.onTap, {this.color});
  final String title;
  final String? value;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(children: [
            Expanded(child: Text(title, style: MtText.label(color ?? t.ink))),
            if (value != null) Text(value!, style: MtText.small(t.muted)),
            if (color == null) ...[
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 20, color: t.muted),
            ],
          ]),
        ),
      ),
    );
  }
}
