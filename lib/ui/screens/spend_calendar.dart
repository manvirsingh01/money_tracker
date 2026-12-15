import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../logic/analytics.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../../state/ui_state.dart';
import '../design/motion.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../format.dart';
import 'home_screen.dart' show ExpenseRow;

/// Daily Needs + Wants spend for one month (savings aren't "spending").
Map<int, double> monthHeat(DateTime month, List<Expense> expenses) {
  final out = <int, double>{};
  for (final e in expenses) {
    if (e.date.year == month.year && e.date.month == month.month && e.type != SpendType.saving) {
      out[e.date.day] = (out[e.date.day] ?? 0) + e.amount;
    }
  }
  return out;
}

/// Heat colour: track grey for no spend, then soft → full accent. Uses the
/// 90th percentile as "full" so one rent day doesn't wash out the rest.
Color Function(double) heatScale(MtColors t, Iterable<double> values) {
  final v = values.where((x) => x > 0).toList()..sort();
  final hi = v.isEmpty ? 1.0 : v[(v.length * .9).floor().clamp(0, v.length - 1)];
  return (double x) {
    if (x <= 0) return t.track;
    final k = (x / hi).clamp(0.0, 1.0);
    return Color.lerp(t.accent.withValues(alpha: .22), t.accent, k)!;
  };
}

/// The Insights calendar: a year of months as small heatmaps, under the
/// chart. Tap a month to open its own page with that month's numbers,
/// a full calendar and every expense.
class SpendCalendar extends StatefulWidget {
  const SpendCalendar({super.key});

  @override
  State<SpendCalendar> createState() => _SpendCalendarState();
}

class _SpendCalendarState extends State<SpendCalendar> {
  int _year = DateTime.now().year;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final sym = store.settings.currencySymbol;
    final now = DateTime.now();
    final firstYear = store.expenses.isEmpty ? now.year : math.min(now.year, store.expenses.last.date.year);

    final heat = yearHeat(_year, store.expenses);
    final color = heatScale(t, heat.values);
    final totals = List<double>.filled(13, 0);
    for (final e in store.expenses) {
      if (e.date.year == _year) totals[e.date.month] += e.amount;
    }

    Widget arrow(IconData icon, String label, bool enabled, int delta) => MtPress(
          semanticLabel: label,
          onTap: enabled ? () => setState(() => _year += delta) : null,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, size: 22, color: enabled ? t.ink : t.disabled),
          ),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Semantics(header: true, child: Text('Calendar', style: MtText.section(t.ink)))),
        arrow(Icons.chevron_left_rounded, 'Previous year', _year > firstYear, -1),
        Text('$_year', style: MtText.bodyBold(t.ink)),
        arrow(Icons.chevron_right_rounded, 'Next year', _year < now.year, 1),
      ]),
      const SizedBox(height: 4),
      Text('Tap a month to see its spending', style: MtText.subtitle(t.muted)),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, c) {
        const gap = 10.0;
        // Newest first: the running month leads (shown large), then earlier
        // months behind it. Months that haven't started yet aren't shown.
        final last = _year == now.year ? now.month : 12;
        final months = [for (var m = last; m >= 1; m--) m];
        final cols = c.maxWidth > 900 ? 5 : (c.maxWidth > 560 ? 4 : 3);
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        Widget tile(int m, {bool big = false}) => _MonthTile(
              month: DateTime(_year, m),
              total: totals[m],
              symbol: sym,
              heat: heat,
              color: color,
              isCurrent: _year == now.year && m == now.month,
              big: big,
            );
        final leadBig = _year == now.year;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (leadBig) ...[
            Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: tile(months.first, big: true))),
            const SizedBox(height: gap),
          ],
          Wrap(spacing: gap, runSpacing: gap, children: [
            for (final m in leadBig ? months.skip(1) : months) SizedBox(width: w, child: tile(m)),
          ]),
        ]);
      }),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('Less', style: MtText.subtitle(t.muted)),
        const SizedBox(width: 6),
        for (final f in [0.0, .3, .55, .8, 1.0])
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: f == 0 ? t.track : Color.lerp(t.accent.withValues(alpha: .22), t.accent, f),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        const SizedBox(width: 6),
        Text('More', style: MtText.subtitle(t.muted)),
      ]),
    ]);
  }
}

class _MonthTile extends StatelessWidget {
  const _MonthTile({
    required this.month,
    required this.total,
    required this.symbol,
    required this.heat,
    required this.color,
    required this.isCurrent,
    this.big = false,
  });
  final DateTime month;
  final double total;
  final String symbol;
  final Map<DateTime, double> heat;
  final Color Function(double) color;
  final bool isCurrent;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final name = Fmt.monthShort.format(month);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = month.weekday - 1; // Monday first
    return MtPress(
      semanticLabel: '${isCurrent ? 'This month, ' : ''}$name ${month.year}, ${shortMoney(symbol, total)} spent. Open month',
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MonthDetailScreen(month: month)));
      },
      child: Opacity(
        opacity: 1,
        child: Container(
          padding: EdgeInsets.all(big ? 16 : 10),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: isCurrent ? t.accent : Colors.transparent, width: 2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(big ? '${Fmt.month.format(month)} · now' : name,
                    style: big ? MtText.section(t.accent) : MtText.bodyBold(isCurrent ? t.accent : t.ink)),
              ),
              if (total > 0)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(shortMoney(symbol, total), style: big ? MtText.tileAmount(t.ink) : MtText.barValue(t.muted)),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 7 / 6,
              child: LayoutBuilder(builder: (context, c) {
                final cell = c.maxWidth / 7;
                return Stack(children: [
                  for (var d = 1; d <= days; d++)
                    Positioned(
                      left: ((lead + d - 1) % 7) * cell,
                      top: ((lead + d - 1) ~/ 7) * cell,
                      width: cell,
                      height: cell,
                      child: Padding(
                        padding: EdgeInsets.all(cell * .12),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: color(heat[DateTime(month.year, month.month, d)] ?? 0),
                            borderRadius: BorderRadius.circular(cell * .25),
                          ),
                        ),
                      ),
                    ),
                ]);
              }),
            ),
          ]),
        ),
      ),
    );
  }
}

// ============================================================ MONTH PAGE

/// One month: total, Needs / Wants / Savings against budget, a full
/// calendar (tap a day to filter) and the month's expenses.
class MonthDetailScreen extends StatefulWidget {
  const MonthDetailScreen({super.key, required this.month});
  final DateTime month;

  @override
  State<MonthDetailScreen> createState() => _MonthDetailScreenState();
}

class _MonthDetailScreenState extends State<MonthDetailScreen> {
  late DateTime _month = DateTime(widget.month.year, widget.month.month);
  int? _day;

  void _shift(int delta) => setState(() {
        _month = DateTime(_month.year, _month.month + delta);
        _day = null;
      });

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final sym = store.settings.currencySymbol;
    final fmt = Fmt(sym);
    final s = store.summary(_month);
    final now = DateTime.now();
    final canNext = DateTime(_month.year, _month.month + 1).isBefore(DateTime(now.year, now.month + 1));
    final inMonth = store.expenses.where((e) => e.date.year == _month.year && e.date.month == _month.month).toList();
    final shown = _day == null ? inMonth : inMonth.where((e) => e.date.day == _day).toList();
    final heat = monthHeat(_month, store.expenses);
    final color = heatScale(t, heat.values);
    final title = Fmt.month.format(_month);
    final peak = heat.entries.fold<MapEntry<int, double>?>(null, (a, e) => a == null || e.value > a.value ? e : a);

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left_rounded), onPressed: () => _shift(-1)),
          IconButton(
            tooltip: 'Next month',
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: canNext ? () => _shift(1) : null,
          ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(24, 4, 24, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          Rise(
            key: ValueKey('head-$_month'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(inMonth.isEmpty ? 'Nothing logged' : '${inMonth.length} expenses', style: MtText.label(t.muted)),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('${fmt.money(s.total)} spent', style: MtText.headline(t.ink)),
              ),
              if (peak != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Biggest day: ${Fmt.monthShort.format(_month)} ${peak.key} · ${fmt.money(peak.value)}',
                  style: MtText.small(t.muted),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 18),
          Rise(
            key: ValueKey('buckets-$_month'),
            delay: const Duration(milliseconds: 60),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(22)),
              child: Column(children: [
                for (final l in s.byType) _BucketLine(line: l, symbol: sym),
              ]),
            ),
          ),
          const SizedBox(height: 18),
          Rise(
            key: ValueKey('cal-$_month'),
            delay: const Duration(milliseconds: 120),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(22)),
              child: _MonthGrid(
                month: _month,
                heat: heat,
                color: color,
                selected: _day,
                onTap: (d) {
                  HapticFeedback.selectionClick();
                  setState(() => _day = _day == d ? null : d);
                },
              ),
            ),
          ),
          const SizedBox(height: 22),
          Row(children: [
            Expanded(
              child: Text(
                _day == null ? 'All expenses' : Fmt.dayFull.format(DateTime(_month.year, _month.month, _day!)),
                style: MtText.section(t.ink),
              ),
            ),
            if (_day != null)
              TextButton(onPressed: () => setState(() => _day = null), child: const Text('Show all')),
          ]),
          const SizedBox(height: 4),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(children: [
                Penny(mood: PennyMood.sleepy, size: 72),
                const SizedBox(height: 8),
                Text(_day == null ? 'No expenses this month' : 'No spend this day', style: MtText.body(t.muted)),
              ]),
            )
          else
            for (final e in shown) ExpenseRow(key: ValueKey(e.id), expense: e),
          const SizedBox(height: 16),
          Center(
            child: TextButton.icon(
              onPressed: () {
                context.read<UiState>()
                  ..setMonth(_month)
                  ..goTo(0);
                Navigator.of(context).popUntil((r) => r.isFirst);
              },
              icon: const Icon(Icons.home_rounded),
              label: Text('Open $title on Home'),
            ),
          ),
        ],
      ),
    );
  }
}

class _BucketLine extends StatelessWidget {
  const _BucketLine({required this.line, required this.symbol});
  final TypeLine line;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final c = t.bucket(line.type);
    final over = line.budget > 0 && line.actual > line.budget;
    final p = line.progress.isFinite ? line.progress.clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(switch (line.type) { SpendType.need => 'Needs', SpendType.want => 'Wants', SpendType.saving => 'Savings' }, style: MtText.rowTitle(t.ink))),
          Text(
            '${shortMoney(symbol, line.actual)} of ${shortMoney(symbol, line.budget)}',
            style: MtText.small(over ? t.coral : t.muted),
          ),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(children: [
            Container(height: 10, color: t.track),
            FractionallySizedBox(widthFactor: p, child: Container(height: 10, color: over ? t.coral : c)),
          ]),
        ),
      ]),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.heat, required this.color, required this.selected, required this.onTap});
  final DateTime month;
  final Map<int, double> heat;
  final Color Function(double) color;
  final int? selected;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final lead = month.weekday - 1;
    final today = DateTime.now();
    final rows = ((lead + days) / 7).ceil();
    final sym = context.read<FinanceStore>().settings.currencySymbol;
    return Column(children: [
      Row(children: [
        for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
          Expanded(child: Center(child: Text(d, style: MtText.subtitle(t.muted)))),
      ]),
      const SizedBox(height: 6),
      for (var r = 0; r < rows; r++)
        Row(children: [
          for (var c = 0; c < 7; c++)
            Expanded(
              child: Builder(builder: (context) {
                final d = r * 7 + c - lead + 1;
                if (d < 1 || d > days) return const AspectRatio(aspectRatio: 1, child: SizedBox());
                final v = heat[d] ?? 0;
                final date = DateTime(month.year, month.month, d);
                final future = date.isAfter(today);
                final isToday = date.year == today.year && date.month == today.month && date.day == today.day;
                final sel = selected == d;
                final bg = color(v);
                final strong = v > 0 && bg.computeLuminance() < .18;
                return AspectRatio(
                  aspectRatio: 1,
                  child: Padding(
                    padding: const EdgeInsets.all(2.5),
                    child: MtPress(
                      semanticLabel: '${Fmt.dayFull.format(date)}, ${v > 0 ? shortMoney(sym, v) : 'no spend'}',
                      onTap: future ? null : () => onTap(d),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        decoration: BoxDecoration(
                          color: future ? Colors.transparent : bg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: sel ? t.ink : (isToday ? t.accent : Colors.transparent),
                            width: sel ? 2.5 : 2,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$d',
                          style: MtText.bodyBold(future ? t.disabled : (strong ? Colors.white : t.ink)),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
        ]),
    ]);
  }
}
