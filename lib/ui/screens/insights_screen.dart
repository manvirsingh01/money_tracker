import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSlidingSegmentedControl;
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../logic/analytics.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/expense_tile.dart';
import 'transaction_editor.dart';

enum InsightView { weekly, monthly, calendar }

/// Weekly Analysis, Monthly Analysis and Yearly Calendar tabs of the template.
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  InsightView _view = InsightView.weekly;

  @override
  Widget build(BuildContext context) {
    final ios = isCupertino(context);
    const labels = {InsightView.weekly: 'Weekly', InsightView.monthly: 'Monthly', InsightView.calendar: 'Calendar'};
    final selector = ios
        ? CupertinoSlidingSegmentedControl<InsightView>(
            groupValue: _view,
            children: {for (final e in labels.entries) e.key: Padding(padding: const EdgeInsets.all(6), child: Text(e.value))},
            onValueChanged: (v) => setState(() => _view = v ?? _view),
          )
        : SegmentedButton<InsightView>(
            segments: const [
              ButtonSegment(value: InsightView.weekly, label: Text('Weekly'), icon: Icon(Icons.view_week_rounded)),
              ButtonSegment(value: InsightView.monthly, label: Text('Monthly'), icon: Icon(Icons.bar_chart_rounded)),
              ButtonSegment(value: InsightView.calendar, label: Text('Calendar'), icon: Icon(Icons.grid_view_rounded)),
            ],
            selected: {_view},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _view = s.first),
          );

    return AdaptivePage(
      title: 'Insights',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SizedBox(width: double.infinity, child: selector),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(a), child: c),
              ),
              child: switch (_view) {
                InsightView.weekly => const WeeklyView(key: ValueKey('w')),
                InsightView.monthly => const MonthlyView(key: ValueKey('m')),
                InsightView.calendar => const CalendarView(key: ValueKey('c')),
              },
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================== WEEKLY

class WeeklyView extends StatefulWidget {
  const WeeklyView({super.key});

  @override
  State<WeeklyView> createState() => _WeeklyViewState();
}

class _WeeklyViewState extends State<WeeklyView> {
  bool _quarterMode = true;
  int _year = DateTime.now().year;
  int _quarter = ((DateTime.now().month - 1) ~/ 3) + 1;
  DateTime _from = DateTime(DateTime.now().year, 1);
  DateTime _to = DateTime(DateTime.now().year, DateTime.now().month);
  String? _cat;
  String? _mode;
  int _touched = -1;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final fmt = context.fmt;
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final (from, to) = _quarterMode ? quarterRange(_year, _quarter) : (_from, _to);
    final limit = store.settings.weeklyLimit;
    final rows = weeklyRows(
      expenses: store.expenses,
      fromMonth: from,
      toMonth: to,
      limit: limit,
      categoryId: _cat,
      paymentModeId: _mode,
    );
    final maxY = math.max(limit, rows.fold<double>(0, (a, r) => math.max(a, r.spend))) * 1.15;
    final overWeeks = rows.where((r) => r.spend > limit).length;
    final avg = rows.isEmpty ? 0.0 : rows.fold<double>(0, (a, r) => a + r.spend) / rows.length;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionCard(
        title: 'Filters',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Quarter')),
              ButtonSegment(value: false, label: Text('Custom months')),
            ],
            selected: {_quarterMode},
            onSelectionChanged: (s) => setState(() => _quarterMode = s.first),
          ),
          const SizedBox(height: 12),
          if (_quarterMode)
            Row(children: [
              MonthSwitcher(month: DateTime(_year), yearOnly: true, onChanged: (d) => setState(() => _year = d.year)),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(spacing: 6, children: [
                  for (var q = 1; q <= 4; q++)
                    ChoiceChip(label: Text('Q$q'), selected: _quarter == q, onSelected: (_) => setState(() => _quarter = q)),
                ]),
              ),
            ])
          else
            Row(children: [
              Expanded(
                child: _MonthField(
                  label: 'Start month',
                  value: _from,
                  onTap: () async {
                    final m = await pickMonth(context, _from);
                    if (m != null) setState(() => _from = m);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MonthField(
                  label: 'End month',
                  value: _to,
                  onTap: () async {
                    final m = await pickMonth(context, _to);
                    if (m != null) setState(() => _to = m);
                  },
                ),
              ),
            ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: DropdownButtonFormField<String?>(
                initialValue: _cat,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All')),
                  for (final c in store.categories) DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _cat = v),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String?>(
                initialValue: _mode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Payment mode'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All')),
                  for (final m in store.paymentModes) DropdownMenuItem(value: m.id, child: Text(m.name)),
                ],
                onChanged: (v) => setState(() => _mode = v),
              ),
            ),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _Kpi(label: 'Weekly limit', value: fmt.compact(limit), icon: Icons.flag_rounded)),
        const SizedBox(width: 8),
        Expanded(child: _Kpi(label: 'Avg / week', value: fmt.compact(avg), icon: Icons.functions_rounded)),
        const SizedBox(width: 8),
        Expanded(
          child: _Kpi(
            label: 'Over limit',
            value: '$overWeeks / ${rows.length}',
            icon: Icons.warning_amber_rounded,
            color: overWeeks > 0 ? cs.error : null,
          ),
        ),
      ]),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Spend vs limit',
        child: SizedBox(
          height: 240,
          child: BarChart(
            BarChartData(
              maxY: maxY <= 0 ? 1 : maxY,
              alignment: BarChartAlignment.spaceAround,
              gridData: FlGridData(
                drawVerticalLine: false,
                getDrawingHorizontalLine: (_) => FlLine(color: cs.outlineVariant.withValues(alpha: .4), strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              extraLinesData: ExtraLinesData(horizontalLines: [
                HorizontalLine(
                  y: limit,
                  color: cs.error,
                  strokeWidth: 2,
                  dashArray: [6, 4],
                  label: HorizontalLineLabel(
                    show: true,
                    alignment: Alignment.topRight,
                    style: TextStyle(color: cs.error, fontSize: 11, fontWeight: FontWeight.w700),
                    labelResolver: (_) => 'Limit',
                  ),
                ),
              ]),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    getTitlesWidget: (v, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(fmt.compact(v), style: t.labelSmall),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    getTitlesWidget: (v, meta) {
                      final i = v.toInt();
                      if (i < 0 || i >= rows.length || (rows.length > 10 && i % 2 == 1)) return const SizedBox.shrink();
                      return SideTitleWidget(meta: meta, child: Text(Fmt.dayShort.format(rows[i].start), style: t.labelSmall));
                    },
                  ),
                ),
              ),
              barTouchData: BarTouchData(
                touchCallback: (e, r) => setState(() => _touched = (e.isInterestedForInteractions ? r?.spot?.touchedBarGroupIndex : null) ?? -1),
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => cs.inverseSurface,
                  getTooltipItem: (g, _, rod, _) => BarTooltipItem(
                    '${Fmt.dayShort.format(rows[g.x].start)} - ${Fmt.dayShort.format(rows[g.x].end)}\n${fmt.money(rod.toY)}',
                    TextStyle(color: cs.onInverseSurface, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < rows.length; i++)
                  BarChartGroupData(x: i, barRods: [
                    BarChartRodData(
                      toY: rows[i].spend,
                      width: _touched == i ? 18 : 14,
                      borderRadius: BorderRadius.circular(8),
                      color: rows[i].spend > limit ? cs.error : cs.primary,
                    ),
                  ]),
              ],
            ),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
          ),
        ),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Weeks',
        padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
        child: Column(children: [
          for (final r in rows)
            ListTile(
              dense: true,
              title: Text('${Fmt.dayShort.format(r.start)} - ${Fmt.dayShort.format(r.end)}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: BudgetBar(progress: r.ratio / 100, color: cs.primary, height: 8),
              ),
              trailing: SizedBox(
                width: 120,
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text(fmt.compact(r.spend), style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(width: 8),
                  _RatioPill(ratio: r.ratio),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}

class _MonthField extends StatelessWidget {
  const _MonthField({required this.label, required this.value, required this.onTap});
  final String label;
  final DateTime value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.expand_more_rounded)),
          child: Text(Fmt.monthYearShort.format(value)),
        ),
      );
}

class _RatioPill extends StatelessWidget {
  const _RatioPill({required this.ratio});
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final over = ratio > 100;
    return Container(
      width: 52,
      padding: const EdgeInsets.symmetric(vertical: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: over ? cs.errorContainer : const Color(0xFF1B9C6B).withValues(alpha: .15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text('${ratio.round()}%',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: over ? cs.onErrorContainer : const Color(0xFF1B9C6B))),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.label, required this.value, required this.icon, this.color});
  final String label;
  final String value;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Card(
      color: cs.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: color ?? cs.onSecondaryContainer),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w900, color: color ?? cs.onSecondaryContainer)),
          ),
          Text(label, style: t.labelSmall?.copyWith(color: cs.onSecondaryContainer)),
        ]),
      ),
    );
  }
}

// ============================================================== MONTHLY

class MonthlyView extends StatefulWidget {
  const MonthlyView({super.key});

  @override
  State<MonthlyView> createState() => _MonthlyViewState();
}

class _MonthlyViewState extends State<MonthlyView> {
  int _touched = -1;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final ui = context.watch<UiState>();
    final fmt = context.fmt;
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final days = dailySpend(ui.month, store.expenses);
    final summary = store.summary(ui.month);
    final total = days.fold<double>(0, (a, d) => a + d.value);
    final now = DateTime.now();
    final elapsed = (ui.month.year == now.year && ui.month.month == now.month) ? now.day : days.length;
    final pastDays = days.take(elapsed).toList();
    final zeroDays = pastDays.where((d) => d.value == 0).length;
    final peak = days.isEmpty ? null : days.reduce((a, b) => a.value >= b.value ? a : b);
    final maxY = math.max(1.0, peak?.value ?? 1) * 1.15;
    final band = scoreBand(summary.score);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: MonthSwitcher(month: ui.month, onChanged: ui.setMonth)),
      const SizedBox(height: 12),
      Card(
        color: scoreColor(summary.score).withValues(alpha: .15),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(children: [
            Container(
              width: 84,
              height: 84,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: scoreColor(summary.score),
                shape: const StarBorder(points: 9, innerRadiusRatio: .8, pointRounding: .6, valleyRounding: .4),
              ),
              child: Text(summary.score.toStringAsFixed(1),
                  style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Monthly score', style: t.labelLarge),
                Text(
                  switch (band) {
                    ScoreBand.great => 'Brilliant month! 🏆',
                    ScoreBand.ok => 'Pretty good, watch your wants',
                    ScoreBand.poor => 'Over budget, time to rein in',
                  },
                  style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text('Needs & wants within budget earn 4 pts each, savings target 2 pts.',
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _Kpi(label: 'Spent (need+want)', value: fmt.compact(total), icon: Icons.payments_rounded)),
        const SizedBox(width: 8),
        Expanded(
          child: _Kpi(
            label: 'Avg / day',
            value: fmt.compact(elapsed == 0 ? 0 : pastDays.fold<double>(0, (a, d) => a + d.value) / elapsed),
            icon: Icons.today_rounded,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: _Kpi(label: 'No-spend days', value: '$zeroDays', icon: Icons.eco_rounded, color: const Color(0xFF1B9C6B))),
      ]),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Daily spend',
        trailing: peak != null && peak.value > 0
            ? Text('Peak ${Fmt.dayShort.format(peak.key)}', style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant))
            : null,
        child: SizedBox(
          height: 220,
          child: BarChart(
            BarChartData(
              maxY: maxY,
              gridData: FlGridData(
                drawVerticalLine: false,
                getDrawingHorizontalLine: (_) => FlLine(color: cs.outlineVariant.withValues(alpha: .4), strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    getTitlesWidget: (v, meta) => SideTitleWidget(meta: meta, child: Text(fmt.compact(v), style: t.labelSmall)),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (v, meta) {
                      final d = v.toInt() + 1;
                      if (d != 1 && d % 5 != 0) return const SizedBox.shrink();
                      return SideTitleWidget(meta: meta, child: Text('$d', style: t.labelSmall));
                    },
                  ),
                ),
              ),
              barTouchData: BarTouchData(
                touchCallback: (e, r) => setState(() => _touched = (e.isInterestedForInteractions ? r?.spot?.touchedBarGroupIndex : null) ?? -1),
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => cs.inverseSurface,
                  getTooltipItem: (g, _, rod, _) => BarTooltipItem(
                    '${Fmt.day.format(days[g.x].key)}\n${fmt.money(rod.toY)}',
                    TextStyle(color: cs.onInverseSurface, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < days.length; i++)
                  BarChartGroupData(x: i, barRods: [
                    BarChartRodData(
                      toY: days[i].value,
                      width: _touched == i ? 9 : 6,
                      borderRadius: BorderRadius.circular(4),
                      color: _touched == i ? cs.tertiary : cs.primary,
                      backDrawRodData: BackgroundBarChartRodData(
                        show: days[i].value == 0 && i < elapsed,
                        toY: maxY * .04,
                        color: const Color(0xFF1B9C6B),
                      ),
                    ),
                  ]),
              ],
            ),
            duration: const Duration(milliseconds: 500),
          ),
        ),
      ),
      const SizedBox(height: 12),
      SectionCard(
        title: 'Day by day',
        padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
        child: Column(children: [
          for (final d in days.reversed)
            if (d.value > 0 || (d.key.isBefore(now) && !d.key.isAfter(now)))
              ListTile(
                dense: true,
                onTap: () => showDaySheet(context, d.key),
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: d.value == 0 ? const Color(0xFF1B9C6B).withValues(alpha: .18) : cs.surfaceContainerHighest,
                  child: Text('${d.key.day}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
                title: Text(Fmt.weekday1.format(d.key)),
                trailing: Text(
                  d.value == 0 ? 'No spend ✨' : fmt.money(d.value),
                  style: TextStyle(fontWeight: FontWeight.w700, color: d.value == 0 ? const Color(0xFF1B9C6B) : null),
                ),
              ),
        ]),
      ),
    ]);
  }
}

/// Bottom sheet listing one day's expenses, with an add button for that day.
Future<void> showDaySheet(BuildContext context, DateTime day) {
  final store = context.read<FinanceStore>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => ChangeNotifierProvider.value(
      value: store,
      child: Consumer<FinanceStore>(builder: (ctx, store, _) {
        final list = store.expenses.where((e) => dateOnly(e.date) == dateOnly(day)).toList();
        final fmt = Fmt(store.settings.currencySymbol);
        final total = list.fold<double>(0, (a, e) => a + e.amount);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * .7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(Fmt.dayFull.format(day), style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      Text('${list.length} expenses · ${fmt.money(total)}'),
                    ]),
                  ),
                  IconButton.filled(
                    onPressed: () => showExpenseEditor(ctx, date: day),
                    icon: const Icon(Icons.add_rounded),
                  ),
                ]),
              ),
              Flexible(
                child: list.isEmpty
                    ? const Padding(padding: EdgeInsets.all(32), child: Text('No expenses on this day ✨'))
                    : ListView(shrinkWrap: true, children: [for (final e in list) ExpenseTile(expense: e)]),
              ),
            ]),
          ),
        );
      }),
    ),
  );
}

// ============================================================== CALENDAR

/// GitHub-style heatmap of daily spend for the whole year
/// (the template's Yearly Calendar tab).
class CalendarView extends StatefulWidget {
  const CalendarView({super.key});

  @override
  State<CalendarView> createState() => _CalendarViewState();
}

class _CalendarViewState extends State<CalendarView> {
  int _year = DateTime.now().year;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final fmt = context.fmt;
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final heat = yearHeat(_year, store.expenses);
    final values = heat.values.toList()..sort();
    // Use the 90th percentile as "max" so one huge rent day doesn't wash out the rest.
    final hi = values.isEmpty ? 1.0 : values[(values.length * .9).floor().clamp(0, values.length - 1)];
    final total = values.fold<double>(0, (a, b) => a + b);

    Color colorFor(double v) {
      if (v <= 0) return cs.surfaceContainerHighest;
      final x = (v / hi).clamp(0.0, 1.0);
      return Color.lerp(cs.primary.withValues(alpha: .25), cs.primary, x)!;
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: MonthSwitcher(month: DateTime(_year), yearOnly: true, onChanged: (d) => setState(() => _year = d.year))),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _Kpi(label: 'Spent in $_year', value: fmt.compact(total), icon: Icons.calendar_today_rounded)),
        const SizedBox(width: 8),
        Expanded(child: _Kpi(label: 'Days with spend', value: '${heat.length}', icon: Icons.local_fire_department_rounded)),
      ]),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth > 700 ? 4 : (c.maxWidth > 460 ? 3 : 2);
        return GridView.count(
          crossAxisCount: cols,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: .95,
          children: [
            for (var m = 1; m <= 12; m++)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(Fmt.monthShort.format(DateTime(_year, m)), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Expanded(child: _MonthGrid(year: _year, month: m, heat: heat, colorFor: colorFor)),
                  ]),
                ),
              ),
          ],
        );
      }),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('Less', style: t.labelSmall),
        const SizedBox(width: 6),
        for (final f in [0.0, .25, .5, .75, 1.0])
          Container(
            width: 16,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(color: colorFor(f * hi), borderRadius: BorderRadius.circular(4)),
          ),
        const SizedBox(width: 6),
        Text('More', style: t.labelSmall),
      ]),
    ]);
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.year, required this.month, required this.heat, required this.colorFor});
  final int year;
  final int month;
  final Map<DateTime, double> heat;
  final Color Function(double) colorFor;

  @override
  Widget build(BuildContext context) {
    final first = DateTime(year, month);
    final days = DateTime(year, month + 1, 0).day;
    final lead = first.weekday - 1; // Monday first, like the template
    final cells = lead + days;
    final weeks = (cells / 7).ceil();
    final today = dateOnly(DateTime.now());
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, c) {
      final size = math.min(c.maxWidth / weeks, c.maxHeight / 7) - 2;
      return Row(children: [
        for (var w = 0; w < weeks; w++)
          Column(children: [
            for (var d = 0; d < 7; d++)
              Builder(builder: (context) {
                final idx = w * 7 + d - lead;
                if (idx < 0 || idx >= days) return SizedBox(width: size + 2, height: size + 2);
                final date = DateTime(year, month, idx + 1);
                final v = heat[date] ?? 0;
                return Tooltip(
                  message: '${Fmt.day.format(date)}: ${context.fmt.money(v)}',
                  child: GestureDetector(
                    onTap: () => showDaySheet(context, date),
                    child: Container(
                      width: size,
                      height: size,
                      margin: const EdgeInsets.all(1),
                      decoration: BoxDecoration(
                        color: colorFor(v),
                        borderRadius: BorderRadius.circular(size * .3),
                        border: date == today ? Border.all(color: cs.tertiary, width: 2) : null,
                      ),
                    ),
                  ),
                );
              }),
          ]),
      ]);
    });
  }
}
