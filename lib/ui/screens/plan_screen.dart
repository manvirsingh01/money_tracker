import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_service.dart';
import '../../logic/analytics.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../../update/update_service.dart';
import '../design/motion.dart';
import '../design/tokens.dart';
import '../format.dart';
import '../widgets/common.dart';
import 'import_screen.dart';
import 'lists_screens.dart';
import 'onboarding_screen.dart';
import 'setup_screen.dart';
import 'shell_scope.dart';

/// "Your plan" (§5.5): salary, the Needs / Wants / Savings split, and settings.
class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final auth = context.watch<AuthService>();
    final s = store.settings;
    final fmt = Fmt(s.currencySymbol);
    final year = DateTime.now().year;
    final b = budgetForYear(store.yearPlans, s, year);
    final next = budgetForYear(store.yearPlans, s, year + 1);
    final growth = s.growthRate % 1 == 0 ? s.growthRate.toInt().toString() : s.growthRate.toStringAsFixed(1);
    final split = [
      (SpendType.need, 'Needs', s.split.needs, b.needs),
      (SpendType.want, 'Wants', s.split.wants, b.wants),
      (SpendType.saving, 'Savings', s.split.savings, b.savings),
    ];
    String pct(double v) => v % 1 == 0 ? '${v.toInt()}%' : '${v.toStringAsFixed(1)}%';
    void push(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

    return ListView(
      padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 14, 24, 120 + MediaQuery.paddingOf(context).bottom),
      children: [
        Rise(child: Semantics(header: true, child: Text('Your plan', style: MtText.title(t.ink)))),
        const SizedBox(height: 22),
        Rise(
          delay: const Duration(milliseconds: 50),
          child: MtPress(
            semanticLabel: 'Monthly salary for $year: ${fmt.money(b.salary)}. Tap to change',
            onTap: () => SetupScreen.editYear(context, b),
            child: ExcludeSemantics(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Monthly salary · $year', style: MtText.label(t.muted)),
                const SizedBox(height: 2),
                Row(children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(fmt.money(b.salary), style: MtText.planSalary(t.ink)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.edit_rounded, size: 18, color: t.muted),
                ]),
                const SizedBox(height: 4),
                Text('Grows $growth% a year · ${year + 1} is ${fmt.money(next.salary.roundToDouble())}', style: MtText.small(t.muted)),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 22),

        // Split bar.
        Rise(
          delay: const Duration(milliseconds: 100),
          child: MtPress(
            semanticLabel: 'Split: ${split.map((x) => '${x.$2} ${pct(x.$3)}').join(', ')}. Tap to change',
            onTap: () => push(const SetupScreen()),
            child: SizedBox(
              height: 16,
              child: Row(children: [
                for (var i = 0; i < split.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  if (split[i].$3 > 0)
                    Expanded(
                      flex: (split[i].$3 * 10).round(),
                      child: Grow.x(
                        delay: Duration(milliseconds: 200 + i * 100),
                        child: Container(
                          decoration: BoxDecoration(color: t.bucket(split[i].$1), borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                ],
              ]),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Bucket tiles.
        Row(children: [
          for (var i = 0; i < split.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: Rise(
                delay: Duration(milliseconds: 250 + i * 60),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                  decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(20)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Container(width: 8, height: 8, decoration: BoxDecoration(color: t.bucket(split[i].$1), shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(split[i].$2,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: MtText.subtitle(t.muted).copyWith(fontWeight: FontWeight.w600)),
                      ),
                    ]),
                    const SizedBox(height: 2),
                    Text(pct(split[i].$3), style: MtText.subtitle(t.muted)),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(shortMoney(s.currencySymbol, split[i].$4), style: MtText.tileAmount(t.ink)),
                    ),
                  ]),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 22),

        // Settings group.
        Rise(
          delay: const Duration(milliseconds: 400),
          child: _Group(children: [
            _Row(
              title: 'Weekly limit',
              value: fmt.money(s.weeklyLimit),
              onTap: () async {
                final v = await SetupScreen.askNumber(context, 'Weekly limit', s.weeklyLimit);
                if (v != null) await store.saveSettings(s.copyWith(weeklyLimit: v));
              },
            ),
            _Row(title: 'Categories', value: '${store.categories.length}', onTap: () => push(const CategoriesScreen())),
            _Row(
              title: 'Dark mode',
              trailing: _Toggle(value: t.dark, onChanged: (_) => ShellScope.of(context).toggleTheme()),
              onTap: ShellScope.of(context).toggleTheme,
              semanticsToggled: t.dark,
            ),
          ]),
        ),
        const SizedBox(height: 14),
        Rise(
          delay: const Duration(milliseconds: 450),
          child: _Group(children: [
            _Row(title: 'Import transactions', value: 'Bank SMS, statements', onTap: () => push(const ImportScreen())),
            _Row(title: 'Payment modes', value: '${store.paymentModes.length}', onTap: () => push(const PaymentModesScreen())),
            _Row(title: 'Split, salary years & more', onTap: () => push(const SetupScreen())),
            _Row(
              title: 'Run setup & tour again',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (ctx) => OnboardingScreen(onDone: () => Navigator.of(ctx).pop()),
              )),
            ),
            if (UpdateService.enabled)
              _Row(
                title: 'Check for updates',
                onTap: () async {
                  toast(context, 'Checking for updates…');
                  final u = await UpdateService.check(ignoreSkipped: true);
                  if (!context.mounted) return;
                  if (u == null) {
                    toast(context, 'You have the latest version.');
                  } else {
                    await showUpdateDialog(context, u);
                  }
                },
              ),
          ]),
        ),
        const SizedBox(height: 14),
        Rise(
          delay: const Duration(milliseconds: 500),
          child: _Group(children: [
            _Row(
              title: auth.user?.displayName ?? 'Guest',
              value: auth.user is GoogleUser ? 'Synced with Google' : 'On this device only',
              onTap: null,
            ),
            _Row(
              title: auth.user is GoogleUser ? 'Sign out' : 'Leave guest mode',
              titleColor: t.coral,
              onTap: () async {
                final ok = await confirm(
                  context,
                  title: auth.user is GoogleUser ? 'Sign out?' : 'Leave guest mode?',
                  message: auth.user is GoogleUser
                      ? 'Your data stays in your Google account.'
                      : 'Your guest data stays on this device and comes back if you continue as guest again.',
                  action: auth.user is GoogleUser ? 'Sign out' : 'Leave',
                );
                if (ok) await auth.signOut();
              },
            ),
          ]),
        ),
      ],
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
  const _Row({required this.title, this.value, this.trailing, this.onTap, this.titleColor, this.semanticsToggled});
  final String title;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? titleColor;
  final bool? semanticsToggled;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(children: [
          Expanded(child: Text(title, style: MtText.label(titleColor ?? t.ink))),
          if (value != null)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .42),
              child: Text(value!, textAlign: TextAlign.end, maxLines: 1, overflow: TextOverflow.ellipsis, style: MtText.small(t.muted)),
            ),
          ?trailing,
          if (trailing == null && onTap != null) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 20, color: t.muted),
          ],
        ]),
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: semanticsToggled == null,
      toggled: semanticsToggled,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// The 56 × 34 switch with a 26 px knob and an overshoot slide (§5.5).
class _Toggle extends StatelessWidget {
  const _Toggle({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final slow = reducedMotion(context) ? Duration.zero : const Duration(milliseconds: 450);
    return ExcludeSemantics(
      child: GestureDetector(
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: slow,
          width: 56,
          height: 34,
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: value ? t.accent : t.track, borderRadius: BorderRadius.circular(17)),
          child: AnimatedAlign(
            duration: slow,
            curve: MtMotion.pop,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(width: 26, height: 26, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
          ),
        ),
      ),
    );
  }
}
