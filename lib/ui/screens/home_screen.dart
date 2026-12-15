import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../logic/analytics.dart';
import '../../models/models.dart';
import '../../split/split_store.dart';
import '../../state/finance_store.dart';
import '../../state/ui_state.dart';
import '../design/motion.dart';
import '../design/mt_icons.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../format.dart';
import '../widgets/common.dart';
import '../widgets/plan_progress_card.dart';
import 'assistant_screen.dart';
import 'profile_screen.dart';
import 'shell_scope.dart';
import 'transaction_editor.dart';
import 'transactions_screen.dart';

/// Penny's mood and one-line message for a month (§5.2, §8.2 mood logic).
({PennyMood mood, String says}) pennyForMonth(MonthSummary s, List<Expense> all, {DateTime? now}) {
  now ??= DateTime.now();
  final line = {for (final l in s.byType) l.type: l};
  final over = s.byType.where((l) => l.type != SpendType.saving && l.actual > l.budget && l.budget > 0);
  final monthName = DateFormatCache.month(s.month);
  final isCurrent = s.month.year == now.year && s.month.month == now.month;

  if (s.amountLeft < 0) {
    return (mood: PennyMood.worried, says: 'Over budget this month. Let us pause the fun spends till the 1st.');
  }
  if (over.isNotEmpty) {
    return (mood: PennyMood.worried, says: 'Careful, one bucket is over budget. Tap Insights to see where.');
  }
  if (isCurrent && all.isNotEmpty) {
    final last = all.map((e) => e.date).reduce((a, b) => a.isAfter(b) ? a : b);
    final days = dateOnly(now).difference(dateOnly(last)).inDays;
    if (days >= 3) {
      return (mood: PennyMood.sleepy, says: 'Nothing logged for $days days. Tap + to add what you spent.');
    }
  }
  if (s.total == 0) {
    return (mood: PennyMood.happy, says: isCurrent ? 'A fresh month. Log your first spend with the + button.' : 'Nothing was logged in $monthName.');
  }
  final want = line[SpendType.want]!;
  final save = line[SpendType.saving]!;
  final wantPart = want.budget <= 0
      ? 'Wants are tracked'
      : want.actual <= want.budget * .5
          ? 'Wants are way under budget'
          : 'Wants are on track';
  if (save.budget > 0 && save.actual <= 0) {
    return (mood: PennyMood.happy, says: '$wantPart. No savings logged for $monthName yet. Put some aside when you can.');
  }
  final savePart = save.budget <= 0 || save.actual >= save.budget
      ? 'savings are done for $monthName'
      : '${(save.actual / save.budget * 100).round()}% of savings are in for $monthName';
  return (mood: PennyMood.happy, says: '$wantPart and $savePart. Lovely.');
}

/// Full month name ("April").
abstract final class DateFormatCache {
  static String month(DateTime d) => _full[d.month - 1];
  static const _full = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final ui = context.watch<UiState>();
    final scope = ShellScope.of(context);
    final symbol = store.settings.currencySymbol;
    final fmt = Fmt(symbol);
    final s = store.summary(ui.month);
    final now = DateTime.now();
    final isCurrent = ui.month.year == now.year && ui.month.month == now.month;
    final daysInMonth = DateTime(ui.month.year, ui.month.month + 1, 0).day;
    final daysLeft = daysInMonth - now.day;
    final when = isCurrent
        ? (daysLeft == 0 ? 'last day' : '$daysLeft ${daysLeft == 1 ? 'day' : 'days'} to go')
        : ui.month.isBefore(DateTime(now.year, now.month))
            ? 'month ended'
            : 'not started yet';
    final penny = scope.celebrating ? (mood: PennyMood.cheer, says: '') : pennyForMonth(s, store.expenses);
    final mood = penny.mood;
    final says = scope.celebrating ? pennyForMonth(s, store.expenses).says : penny.says;

    final today = dateOnly(now);
    final todayTotal = store.expenses.where((e) => e.date == today).fold(0.0, (a, e) => a + e.amount);
    final recent = store.expenses.take(3).toList();

    Widget bucket(SpendType type, String name, int i) {
      final l = s.byType.firstWhere((x) => x.type == type);
      final overBudget = l.actual > l.budget && l.budget > 0;
      final pct = l.budget <= 0 ? (l.actual > 0 ? 1.0 : 0.0) : (l.actual / l.budget).clamp(0, 1).toDouble();
      final delay = Duration(milliseconds: 350 + i * 100);
      return Rise(
        delay: delay,
        child: Semantics(
          label: '$name: ${fmt.money(l.actual)} of ${fmt.money(l.budget)}${overBudget ? ', over budget' : ''}',
          child: ExcludeSemantics(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(name, style: MtText.bodyBold(t.ink))),
                Text('${shortMoney(symbol, l.actual)} of ${shortMoney(symbol, l.budget)}', style: MtText.small(t.muted)),
              ]),
              const SizedBox(height: 7),
              Container(
                height: 10,
                decoration: BoxDecoration(color: t.track, borderRadius: BorderRadius.circular(5)),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: pct,
                  child: Grow.x(
                    delay: delay,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      decoration: BoxDecoration(
                        color: overBudget ? t.coral : t.bucket(type),
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 14, 24, 120 + MediaQuery.paddingOf(context).bottom),
      children: [
        // Top row: month + theme button.
        Rise(
          child: Row(children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: MtPress(
                  semanticLabel: 'Month: ${Fmt.month.format(ui.month)}. Tap to change',
                  onTap: () async {
                    final m = await pickMonth(context, ui.month);
                    if (m != null) ui.setMonth(m);
                  },
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(Fmt.month.format(ui.month), style: MtText.label(t.muted)),
                    const SizedBox(width: 2),
                    Icon(Icons.expand_more_rounded, size: 18, color: t.muted),
                  ]),
                ),
              ),
            ),
            _ThemeButton(dark: t.dark, onTap: scope.toggleTheme),
            const SizedBox(width: 10),
            MtPress(
              semanticLabel: 'Profile and settings',
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen())),
              child: const ProfileAvatar(size: 44),
            ),
          ]),
        ),
        const SizedBox(height: 26),

        // Hero: left to spend + Penny.
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Rise(
              delay: const Duration(milliseconds: 50),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Left to spend', style: MtText.label(t.muted)),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: s.amountLeft),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => Text(fmt.money(v.roundToDouble()),
                        style: MtText.hero(s.amountLeft < 0 ? t.coral : t.ink)),
                  ),
                ),
                const SizedBox(height: 6),
                Text('of ${fmt.money(s.budget.salary)} · $when', style: MtText.small(t.muted)),
              ]),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, 6),
            child: Pop(
              delay: const Duration(milliseconds: 200),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: Penny(key: ValueKey(mood), mood: mood, size: 104),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 18),

        // Penny says.
        Rise(
          delay: const Duration(milliseconds: 300),
          child: Semantics(
            liveRegion: true,
            child: AnimatedSize(
              duration: const Duration(milliseconds: 300),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(20)),
                child: Text(says, style: MtText.body(t.accentInk)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Ask Penny.
        Rise(
          delay: const Duration(milliseconds: 330),
          child: MtPress(
            semanticLabel: 'Ask Penny: log a spend or ask about your money',
            onTap: () => openAssistant(context),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: t.track),
              ),
              child: Row(children: [
                MtIcon(MtGlyph.ask, size: 22, color: t.accent),
                const SizedBox(width: 10),
                Expanded(child: Text('Ask Penny… "spent 120 on lunch"', style: MtText.body(t.muted), overflow: TextOverflow.ellipsis)),
                Icon(Icons.chevron_right_rounded, color: t.muted),
              ]),
            ),
          ),
        ),
        // Split: "₹2,340 to get · ₹410 to pay" (opens the Split tab).
        Builder(builder: (context) {
          final sp = context.watch<SplitStore>();
          if (sp.toGet == 0 && sp.toPay == 0) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: MtPress(
              semanticLabel: 'Split balances. Open Split',
              onTap: () => context.read<UiState>().goTo(3),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(20)),
                child: Row(children: [
                  MtIcon(MtGlyph.split, size: 22, color: t.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        if (sp.toGet > 0) TextSpan(text: '${rupees(sp.toGet, symbol: store.settings.currencySymbol)} to get', style: MtText.bodyBold(t.save)),
                        if (sp.toGet > 0 && sp.toPay > 0) TextSpan(text: '  ·  ', style: MtText.body(t.muted)),
                        if (sp.toPay > 0) TextSpan(text: '${rupees(sp.toPay, symbol: store.settings.currencySymbol)} to pay', style: MtText.bodyBold(t.coral)),
                      ]),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: t.muted),
                ]),
              ),
            ),
          );
        }),
        const SizedBox(height: 24),

        // Buckets.
        bucket(SpendType.need, 'Needs', 0),
        const SizedBox(height: 14),
        bucket(SpendType.want, 'Wants', 1),
        const SizedBox(height: 14),
        bucket(SpendType.saving, 'Savings', 2),
        const SizedBox(height: 28),

        // Applied savings plan.
        if (store.settings.plan case final plan? when plan.activeOn(isCurrent ? today : ui.month)) ...[
          Rise(delay: const Duration(milliseconds: 380), child: PlanProgressCard(plan: plan)),
          const SizedBox(height: 28),
        ],

        // Today.
        Rise(
          delay: const Duration(milliseconds: 400),
          child: MtPress(
            semanticLabel: 'See all expenses',
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AllExpensesPage())),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('Today', style: MtText.section(t.ink)),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, size: 20, color: t.muted),
              const Spacer(),
              Text('${fmt.money(todayTotal)} today', style: MtText.small(t.muted)),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        if (recent.isEmpty)
          Rise(
            delay: const Duration(milliseconds: 450),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('No expenses yet. Tap + to add one, or import them in Plan → Import transactions.',
                  style: MtText.small(t.muted)),
            ),
          ),
        for (var i = 0; i < recent.length; i++)
          (recent[i].id == scope.lastAddedId && i == 0)
              ? Pop(key: ValueKey('new-${recent[i].id}'), alignment: Alignment.centerLeft, child: ExpenseRow(expense: recent[i]))
              : Rise(key: ValueKey(recent[i].id), delay: Duration(milliseconds: 450 + i * 60), child: ExpenseRow(expense: recent[i])),
      ],
    );
  }
}

/// 44 px round theme button: moon in light mode, sun in dark mode, with **spin**.
class _ThemeButton extends StatelessWidget {
  const _ThemeButton({required this.dark, required this.onTap});
  final bool dark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return MtPress(
      semanticLabel: dark ? 'Switch to light mode' : 'Switch to dark mode',
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(color: t.surface, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: TweenAnimationBuilder<double>(
          key: ValueKey(dark),
          tween: Tween(begin: reducedMotion(context) ? 1 : 0, end: 1),
          duration: const Duration(milliseconds: 600),
          curve: MtMotion.pop,
          builder: (_, v, child) => Transform.rotate(
            angle: (-120 * (1 - v)) * 3.14159 / 180,
            child: Transform.scale(scale: .4 + .6 * v, child: child),
          ),
          child: MtIcon(dark ? MtGlyph.sun : MtGlyph.moon, size: 20, color: t.ink),
        ),
      ),
    );
  }
}

/// A transaction row (§5.2): tinted initials avatar, title, "Category · Mode", amount.
class ExpenseRow extends StatelessWidget {
  const ExpenseRow({super.key, required this.expense});
  final Expense expense;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final cat = store.category(expense.categoryId);
    final mode = store.paymentMode(expense.paymentModeId);
    final color = t.bucket(cat?.type ?? expense.type);
    final fmt = Fmt(store.settings.currencySymbol);
    return MtPress(
      semanticLabel: '${expense.description}, ${cat?.name ?? ''}, ${fmt.money(expense.amount)}. Tap to edit',
      onTap: () => showExpenseEditor(context, expense: expense),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: t.tint(color), borderRadius: BorderRadius.circular(15)),
              alignment: Alignment.center,
              child: Text(initialsOf(cat?.name ?? expense.description), style: MtText.initials(color)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(expense.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: MtText.rowTitle(t.ink)),
                Text(
                  [cat?.name ?? 'Uncategorised', ?mode?.name].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MtText.subtitle(t.muted),
                ),
              ]),
            ),
            const SizedBox(width: 10),
            Text(fmt.money(expense.amount), style: MtText.amount(t.ink)),
          ]),
        ),
      ),
    );
  }
}

/// "Today" header → every expense, with search and filters (the old Expenses tab).
class AllExpensesPage extends StatelessWidget {
  const AllExpensesPage({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(body: TransactionsScreen());
}
