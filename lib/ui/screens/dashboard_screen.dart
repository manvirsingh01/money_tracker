import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_service.dart';
import '../../logic/analytics.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../../state/ui_state.dart';
import '../icons.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/expense_tile.dart';

/// "Calc" tab of the template: the month's budget vs actual, amount left,
/// category breakdown and score.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final ui = context.watch<UiState>();
    final user = context.watch<AuthService>().user;
    final summary = store.summary(ui.month);
    final recent = store.expenses.take(5).toList();
    final firstName = (user?.displayName ?? '').split(' ').first;

    return AdaptivePage(
      title: firstName.isEmpty || firstName == 'Guest' ? 'Overview' : 'Hi, $firstName',
      actions: [
        if (user?.photoUrl != null)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: CircleAvatar(radius: 16, backgroundImage: NetworkImage(user!.photoUrl!)),
          ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Center(child: MonthSwitcher(month: ui.month, onChanged: ui.setMonth)),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.list(children: [
            Appear(index: 0, child: _HeroCard(summary: summary)),
            const SizedBox(height: 12),
            Appear(index: 1, child: _BudgetCard(summary: summary)),
            const SizedBox(height: 12),
            Appear(index: 2, child: _CategoryCard(summary: summary)),
            const SizedBox(height: 12),
            Appear(
              index: 3,
              child: SectionCard(
                title: 'Recent',
                padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
                trailing: TextButton(onPressed: () => ui.goTo(1), child: const Text('See all')),
                child: recent.isEmpty
                    ? EmptyState(
                        icon: Icons.receipt_long_rounded,
                        title: 'No expenses yet',
                        message: 'Tap "Add expense" or import the sample data from Setup.',
                        action: FilledButton.tonal(
                          onPressed: () async {
                            final n = await store.importSample();
                            if (context.mounted) toast(context, 'Imported $n sample expenses');
                          },
                          child: const Text('Import template sample'),
                        ),
                      )
                    : Column(children: [for (final e in recent) ExpenseTile(expense: e, showDate: true)]),
              ),
            ),
          ]),
        ),
      ],
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.summary});
  final MonthSummary summary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final fmt = context.fmt;
    final pct = summary.percentLeft;
    final left = summary.amountLeft;
    final ios = isCupertino(context);
    final spentRatio = summary.budget.salary <= 0 ? 0.0 : (summary.total / summary.budget.salary);
    return Card(
      color: cs.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Amount left', style: t.labelLarge?.copyWith(color: cs.onPrimaryContainer)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: AnimatedAmount(
                  left,
                  style: (ios ? t.displaySmall : t.displayMedium)?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.5,
                    color: left < 0 ? cs.error : cs.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                _Stat(label: 'Salary', value: fmt.compact(summary.budget.salary), projected: summary.budget.projected),
                _Stat(label: 'Spent', value: fmt.compact(summary.total)),
                _Stat(label: 'Left', value: pct == null ? 'NA' : '${(pct * 100).toStringAsFixed(0)}%'),
              ]),
            ]),
          ),
          const SizedBox(width: 12),
          _ScoreRing(score: summary.score, spent: spentRatio),
        ]),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.projected = false});
  final String label;
  final String value;
  final bool projected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: cs.surface.withValues(alpha: .55), borderRadius: BorderRadius.circular(14)),
      child: Text.rich(TextSpan(children: [
        TextSpan(text: '$label ', style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
        TextSpan(text: value, style: TextStyle(fontWeight: FontWeight.w800, color: cs.onSurface, fontSize: 13)),
        if (projected) TextSpan(text: ' *', style: TextStyle(color: cs.tertiary)),
      ])),
    );
  }
}

/// Score out of 10 inside a ring showing how much of the salary is spent.
class _ScoreRing extends StatelessWidget {
  const _ScoreRing({required this.score, required this.spent});
  final double score;
  final double spent;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = scoreColor(score);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: spent.clamp(0, 1).toDouble()),
      duration: const Duration(milliseconds: 1200),
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => SizedBox(
        width: 104,
        height: 104,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: v,
              strokeWidth: 10,
              strokeCap: StrokeCap.round,
              backgroundColor: cs.surface.withValues(alpha: .6),
              color: spent > 1 ? cs.error : cs.primary,
            ),
          ),
          Column(mainAxisSize: MainAxisSize.min, children: [
            Text(score.toStringAsFixed(1),
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: c, height: 1)),
            Text('score', style: TextStyle(fontSize: 11, color: cs.onPrimaryContainer)),
          ]),
        ]),
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({required this.summary});
  final MonthSummary summary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final fmt = context.fmt;
    final split = summary.budget.split;
    return SectionCard(
      title: 'Budget vs actual',
      trailing: Text('${split.needs.toInt()} · ${split.wants.toInt()} · ${split.savings.toInt()}',
          style: t.labelLarge?.copyWith(color: cs.primary, fontWeight: FontWeight.w800)),
      child: Column(children: [
        for (final l in summary.byType) ...[
          Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: typeColor(l.type, cs), shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(l.type.label, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const Spacer(),
            Text('${fmt.money(l.actual)} / ${fmt.money(l.budget)}', style: t.bodyMedium),
          ]),
          const SizedBox(height: 8),
          BudgetBar(progress: l.progress, color: typeColor(l.type, cs)),
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              l.type == SpendType.saving
                  ? (l.difference <= 0 ? 'Target reached 🎉' : '${fmt.money(l.difference)} to go')
                  : (l.difference >= 0 ? '${fmt.money(l.difference)} left' : '${fmt.money(-l.difference)} over'),
              style: t.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: l.type != SpendType.saving && l.difference < 0 ? cs.error : const Color(0xFF1B9C6B),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ]),
    );
  }
}

class _CategoryCard extends StatefulWidget {
  const _CategoryCard({required this.summary});
  final MonthSummary summary;

  @override
  State<_CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<_CategoryCard> {
  int _touched = -1;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final fmt = context.fmt;
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final entries = store.categories
        .map((c) => (c, widget.summary.byCategory[c.id] ?? 0.0))
        .where((e) => e.$2 > 0)
        .toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    final total = widget.summary.total;

    return SectionCard(
      title: 'Where it went',
      child: total <= 0
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text('Nothing spent this month yet.', textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            )
          : Column(children: [
              SizedBox(
                height: 200,
                child: Stack(alignment: Alignment.center, children: [
                  PieChart(
                    PieChartData(
                      sectionsSpace: 3,
                      centerSpaceRadius: 58,
                      pieTouchData: PieTouchData(touchCallback: (event, resp) {
                        setState(() {
                          if (!event.isInterestedForInteractions || resp?.touchedSection == null) {
                            _touched = -1;
                          } else {
                            _touched = resp!.touchedSection!.touchedSectionIndex;
                          }
                        });
                      }),
                      sections: [
                        for (var i = 0; i < entries.length; i++)
                          PieChartSectionData(
                            value: entries[i].$2,
                            color: Color(entries[i].$1.color),
                            radius: _touched == i ? 40 : 30,
                            showTitle: false,
                          ),
                      ],
                    ),
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOutBack,
                  ),
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_touched >= 0 && _touched < entries.length ? entries[_touched].$1.name : 'Total',
                        style: t.labelMedium, textAlign: TextAlign.center),
                    Text(
                      fmt.compact(_touched >= 0 && _touched < entries.length ? entries[_touched].$2 : total),
                      style: t.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                    ),
                  ]),
                ]),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < entries.length; i++)
                Pressable(
                  onTap: () => setState(() => _touched = _touched == i ? -1 : i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
                    decoration: BoxDecoration(
                      color: _touched == i ? Color(entries[i].$1.color).withValues(alpha: .12) : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(children: [
                      IconBadge(icon: AppIcons.of(entries[i].$1.icon), color: Color(entries[i].$1.color), size: 36),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(entries[i].$1.name, style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                          Text(entries[i].$1.type.label, style: t.bodySmall?.copyWith(color: typeColor(entries[i].$1.type, cs))),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(fmt.money(entries[i].$2), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
                        Text('${(entries[i].$2 / total * 100).toStringAsFixed(0)}%', style: t.bodySmall),
                      ]),
                    ]),
                  ),
                ),
            ]),
    );
  }
}
