import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_service.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../format.dart';
import '../icons.dart';
import '../../update/update_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'import_screen.dart';
import 'lists_screens.dart';
import 'onboarding_screen.dart';

/// "Setup" tab of the template: salary per year with the 50/30/20 split,
/// categories, payment modes, weekly limit + app preferences.
class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final auth = context.watch<AuthService>();
    final s = store.settings;
    final fmt = Fmt(s.currencySymbol);
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final user = auth.user;

    return AdaptivePage(
      title: 'Setup',
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.list(children: [
            // ----------------------------------------------------- account
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                leading: CircleAvatar(
                  radius: 24,
                  backgroundImage: user?.photoUrl != null ? NetworkImage(user!.photoUrl!) : null,
                  child: user?.photoUrl == null ? const Icon(Icons.person_rounded) : null,
                ),
                title: Text(user?.displayName ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(user is GoogleUser ? '${user.email ?? ''}\nSynced with your Google account' : 'Guest · data only on this device'),
                isThreeLine: user is GoogleUser,
                trailing: FilledButton.tonal(
                  onPressed: () async {
                    if (user is GuestUser) {
                      await auth.signOut(); // back to the sign-in screen
                      return;
                    }
                    if (await confirm(context, title: 'Sign out?', message: 'Your data stays safe in the cloud.', action: 'Sign out', destructive: false)) {
                      await auth.signOut();
                    }
                  },
                  child: Text(user is GuestUser ? 'Sign in' : 'Sign out'),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // ------------------------------------------------- salary plan
            SectionCard(
              title: 'Salary & 50/30/20 plan',
              trailing: IconButton.filledTonal(
                tooltip: 'Add year',
                icon: const Icon(Icons.add_rounded),
                onPressed: () => _editYear(context, null),
              ),
              padding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(children: [
                    _h(context, 'Year', 1),
                    _h(context, 'Salary', 2),
                    _h(context, 'Needs', 2),
                    _h(context, 'Wants', 2),
                    _h(context, 'Savings', 2),
                  ]),
                ),
                const SizedBox(height: 6),
                for (final b in store.yearBudgets)
                  Pressable(
                    scale: .98,
                    onTap: () => _editYear(context, b),
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                      decoration: BoxDecoration(
                        color: b.year == DateTime.now().year ? cs.primaryContainer : cs.surfaceContainerHighest.withValues(alpha: .5),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(children: [
                        _c('${b.year}', 1, bold: true),
                        _c(fmt.compact(b.salary) + (b.projected ? '*' : ''), 2, italic: b.projected),
                        _c(fmt.compact(b.needs), 2, color: typeColor(SpendType.need, cs)),
                        _c(fmt.compact(b.wants), 2, color: typeColor(SpendType.want, cs)),
                        _c(fmt.compact(b.savings), 2, color: typeColor(SpendType.saving, cs)),
                      ]),
                    ),
                  ),
                const SizedBox(height: 6),
                Text('Monthly salary. * = projected at +${s.growthRate.toStringAsFixed(0)}% a year. Tap a year to set the actual salary.',
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
            const SizedBox(height: 12),

            // ------------------------------------------------- budget rule
            _SplitCard(settings: s),
            const SizedBox(height: 12),

            // ---------------------------------------------- lists + limits
            Card(
              child: Column(children: [
                ListTile(
                  leading: const IconBadge(icon: Icons.category_rounded, color: Color(0xFF8E4FD6), size: 40),
                  title: const Text('Categories'),
                  subtitle: Text('${store.categories.length} · each mapped to Need, Want or Saving'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ChangeNotifierProvider.value(value: store, child: const CategoriesScreen()),
                  )),
                ),
                ListTile(
                  leading: const IconBadge(icon: Icons.credit_card_rounded, color: Color(0xFF0061A4), size: 40),
                  title: const Text('Payment modes'),
                  subtitle: Text(store.paymentModes.map((m) => m.name).join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => ChangeNotifierProvider.value(value: store, child: const PaymentModesScreen()),
                  )),
                ),
                ListTile(
                  leading: const IconBadge(icon: Icons.flag_rounded, color: Color(0xFFB3261E), size: 40),
                  title: const Text('Weekly limit'),
                  subtitle: Text(fmt.money(s.weeklyLimit)),
                  trailing: const Icon(Icons.edit_rounded),
                  onTap: () async {
                    final v = await _askNumber(context, 'Weekly limit', s.weeklyLimit);
                    if (v != null) store.saveSettings(s.copyWith(weeklyLimit: v));
                  },
                ),
                ListTile(
                  leading: const IconBadge(icon: Icons.trending_up_rounded, color: Color(0xFF1B9C6B), size: 40),
                  title: const Text('Yearly salary growth'),
                  subtitle: Text('${s.growthRate.toStringAsFixed(1)}% (used to project future years)'),
                  trailing: const Icon(Icons.edit_rounded),
                  onTap: () async {
                    final v = await _askNumber(context, 'Growth % per year', s.growthRate);
                    if (v != null) store.saveSettings(s.copyWith(growthRate: v));
                  },
                ),
                ListTile(
                  leading: const IconBadge(icon: Icons.currency_exchange_rounded, color: Color(0xFF9A6700), size: 40),
                  title: const Text('Currency'),
                  trailing: Wrap(spacing: 4, children: [
                    for (final c in const ['₹', '\$', '€', '£', '¥'])
                      ChoiceChip(
                        label: Text(c),
                        selected: s.currencySymbol == c,
                        onSelected: (_) => store.saveSettings(s.copyWith(currencySymbol: c)),
                        visualDensity: VisualDensity.compact,
                      ),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 12),

            // -------------------------------------------------- appearance
            SectionCard(
              title: 'Appearance',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'system', label: Text('Auto'), icon: Icon(Icons.brightness_auto_rounded)),
                    ButtonSegment(value: 'light', label: Text('Light'), icon: Icon(Icons.light_mode_rounded)),
                    ButtonSegment(value: 'dark', label: Text('Dark'), icon: Icon(Icons.dark_mode_rounded)),
                  ],
                  selected: {s.themeMode},
                  onSelectionChanged: (v) => store.saveSettings(s.copyWith(themeMode: v.first)),
                ),
                const SizedBox(height: 14),
                Text('Design', style: t.labelLarge),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'auto', label: Text('Native')),
                    ButtonSegment(value: 'material', label: Text('Expressive')),
                    ButtonSegment(value: 'cupertino', label: Text('iOS')),
                  ],
                  selected: {s.designStyle},
                  onSelectionChanged: (v) => store.saveSettings(s.copyWith(designStyle: v.first)),
                ),
                const SizedBox(height: 14),
                Text('Accent colour', style: t.labelLarge),
                const SizedBox(height: 8),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final c in kSwatches)
                    Pressable(
                      onTap: () => store.saveSettings(s.copyWith(seedColor: c)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Color(c),
                          borderRadius: BorderRadius.circular(s.seedColor == c ? 12 : 20),
                          border: s.seedColor == c ? Border.all(color: cs.onSurface, width: 3) : null,
                        ),
                        child: s.seedColor == c ? const Icon(Icons.check_rounded, color: Colors.white) : null,
                      ),
                    ),
                ]),
              ]),
            ),
            const SizedBox(height: 12),

            // --------------------------------------------------------- data
            Card(
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.sync_alt_rounded),
                  title: const Text('Import transactions'),
                  subtitle: const Text('Bank SMS auto-sync, Paytm or bank statements'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ImportScreen())),
                ),
                ListTile(
                  leading: const Icon(Icons.download_rounded),
                  title: const Text('Import template sample data'),
                  subtitle: const Text('289 expenses from the Excel template (Jan-Apr 2026)'),
                  onTap: () async {
                    final n = await store.importSample();
                    if (context.mounted) toast(context, 'Imported $n expenses');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.table_view_rounded),
                  title: const Text('Copy all expenses as CSV'),
                  subtitle: const Text('Paste into Excel or Google Sheets'),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: _csv(store)));
                    if (context.mounted) toast(context, 'Copied ${store.expenses.length} rows');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.school_rounded),
                  title: const Text('Run setup & tour again'),
                  subtitle: const Text('Re-enter your salary and see how the app works'),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (ctx) => OnboardingScreen(onDone: () => Navigator.of(ctx).pop()),
                  )),
                ),
                if (UpdateService.enabled)
                  ListTile(
                    leading: const Icon(Icons.system_update_rounded),
                    title: const Text('Check for updates'),
                    subtitle: const Text('Download the newest version from GitHub'),
                    onTap: () async {
                      final u = await UpdateService.check(ignoreSkipped: true);
                      if (!context.mounted) return;
                      if (u == null) {
                        toast(context, "You're on the latest version");
                      } else {
                        await showUpdateDialog(context, u);
                      }
                    },
                  ),
                ListTile(
                  leading: Icon(Icons.delete_forever_rounded, color: cs.error),
                  title: Text('Delete all expenses', style: TextStyle(color: cs.error)),
                  onTap: () async {
                    if (await confirm(context,
                        title: 'Delete all expenses?',
                        message: 'This removes ${store.expenses.length} expenses and cannot be undone.')) {
                      await store.deleteAllExpenses();
                      if (context.mounted) toast(context, 'All expenses deleted');
                    }
                  },
                ),
              ]),
            ),
          ]),
        ),
      ],
    );
  }

  static Widget _h(BuildContext context, String s, int flex) => Expanded(
        flex: flex,
        child: Text(s, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );

  static Widget _c(String s, int flex, {bool bold = false, bool italic = false, Color? color}) => Expanded(
        flex: flex,
        child: Text(
          s,
          style: TextStyle(
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
            color: color,
            fontSize: 13,
          ),
        ),
      );

  static String _csv(FinanceStore store) {
    String q(String s) => '"${s.replaceAll('"', '""')}"';
    final b = StringBuffer('Date,Description,SpendCategory,Amount,Payment Mode,Type,Notes\n');
    for (final e in store.expenses.reversed) {
      b.writeln([
        dateKey(e.date),
        q(e.description),
        q(store.category(e.categoryId)?.name ?? ''),
        e.amount,
        q(store.paymentMode(e.paymentModeId)?.name ?? ''),
        e.type.label,
        q(e.notes),
      ].join(','));
    }
    return b.toString();
  }

  Future<void> _editYear(BuildContext context, YearBudget? b) async {
    final store = context.read<FinanceStore>();
    final yearCtl = TextEditingController(text: '${b?.year ?? (store.yearBudgets.isEmpty ? DateTime.now().year : store.yearBudgets.last.year + 1)}');
    final salCtl = TextEditingController(text: b == null || b.projected ? '' : b.salary.toStringAsFixed(0));
    final explicit = b != null && !b.projected;
    final result = await showAdaptiveDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: Text(b == null ? 'Add year' : 'Salary for ${b.year}'),
        content: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (b == null)
              TextField(controller: yearCtl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Year')),
            const SizedBox(height: 8),
            TextField(
              controller: salCtl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Monthly salary',
                hintText: b?.projected == true ? 'Projected ${b!.salary.toStringAsFixed(0)}' : null,
              ),
            ),
          ]),
        ),
        actions: [
          if (explicit) adaptiveAction(ctx, label: 'Use projection', destructive: true, onPressed: () => Navigator.pop(ctx, 'delete')),
          adaptiveAction(ctx, label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
          adaptiveAction(ctx, label: 'Save', onPressed: () => Navigator.pop(ctx, 'save')),
        ],
      ),
    );
    if (result == 'delete') {
      await store.deleteYearPlan(b!.year);
    } else if (result == 'save') {
      final y = int.tryParse(yearCtl.text.trim());
      final sal = double.tryParse(salCtl.text.trim());
      if (y != null) await store.saveYearPlan(YearPlan(year: y, salary: sal));
    }
  }

  static Future<double?> _askNumber(BuildContext context, String title, double initial) async {
    final ctl = TextEditingController(text: initial % 1 == 0 ? initial.toInt().toString() : '$initial');
    final r = await showAdaptiveDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: Text(title),
        content: Material(
          type: MaterialType.transparency,
          child: TextField(controller: ctl, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        ),
        actions: [
          adaptiveAction(ctx, label: 'Cancel', onPressed: () => Navigator.pop(ctx, false)),
          adaptiveAction(ctx, label: 'Save', onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    return r == true ? double.tryParse(ctl.text.trim()) : null;
  }
}

/// Sliders for the Needs / Wants / Savings percentages (must total 100).
class _SplitCard extends StatefulWidget {
  const _SplitCard({required this.settings});
  final AppSettings settings;

  @override
  State<_SplitCard> createState() => _SplitCardState();
}

class _SplitCardState extends State<_SplitCard> {
  late double _n = widget.settings.split.needs;
  late double _w = widget.settings.split.wants;

  @override
  void didUpdateWidget(covariant _SplitCard old) {
    super.didUpdateWidget(old);
    _n = widget.settings.split.needs;
    _w = widget.settings.split.wants;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = (100 - _n - _w).clamp(0, 100).toDouble();
    void commit() => context.read<FinanceStore>().saveSettings(
          widget.settings.copyWith(split: BudgetSplit(needs: _n, wants: _w, savings: 100 - _n - _w)),
        );
    Widget row(String label, double v, Color c, ValueChanged<double>? onChanged, double max) => Row(children: [
          SizedBox(width: 64, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(
            child: Slider.adaptive(
              value: v.clamp(0, max),
              max: max <= 0 ? 1 : max,
              divisions: max <= 0 ? 1 : max.toInt(),
              activeColor: c,
              onChanged: onChanged,
              onChangeEnd: (_) => commit(),
            ),
          ),
          SizedBox(width: 44, child: Text('${v.round()}%', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
        ]);
    return SectionCard(
      title: 'Budget rule',
      trailing: TextButton(
        onPressed: () {
          setState(() {
            _n = 50;
            _w = 30;
          });
          commit();
        },
        child: const Text('50/30/20'),
      ),
      child: Column(children: [
        // Stacked bar preview
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 18,
            child: Row(children: [
              Expanded(flex: _n.round().clamp(1, 100), child: Container(color: typeColor(SpendType.need, cs))),
              Expanded(flex: _w.round().clamp(1, 100), child: Container(color: typeColor(SpendType.want, cs))),
              Expanded(flex: s.round().clamp(1, 100), child: Container(color: typeColor(SpendType.saving, cs))),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        row('Needs', _n, typeColor(SpendType.need, cs), (v) => setState(() => _n = v.roundToDouble()), 100 - _w),
        row('Wants', _w, typeColor(SpendType.want, cs), (v) => setState(() => _w = v.roundToDouble()), 100 - _n),
        Row(children: [
          const SizedBox(width: 64, child: Text('Savings', style: TextStyle(fontWeight: FontWeight.w600))),
          const Expanded(child: Text('the rest', style: TextStyle(fontStyle: FontStyle.italic))),
          SizedBox(width: 44, child: Text('${s.round()}%', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w800))),
        ]),
      ]),
    );
  }
}
