import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../logic/analytics.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../design/motion.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../format.dart';
import 'home_screen.dart' show DateFormatCache;
import 'insights_screen.dart';
import 'spend_calendar.dart';

enum InsightRange { week, month, year }

class Bar {
  const Bar(this.label, this.value);
  final String label;
  final double value;
}

/// Everything the Insights screen shows for one range.
class InsightData {
  const InsightData({required this.caption, required this.headline, required this.bars, required this.limit, required this.mood, required this.text});
  final String caption;
  final String headline;
  final List<Bar> bars;
  final double limit; // 0 = no limit line
  final PennyMood mood;
  final String text;
}

double _sum(Iterable<Expense> es) => es.fold(0.0, (a, e) => a + e.amount);

/// Builds the Week / Month / Year view from real data.
/// Week: the last 6 Monday–Sunday weeks of Needs + Wants spend against the weekly limit.
/// Month: up to the last 6 months of total spend. Year: this year's quarters.
InsightData buildInsight(InsightRange r, FinanceStore store, {DateTime? now}) {
  now ??= DateTime.now();
  final sym = store.settings.currencySymbol;
  final fmt = Fmt(sym);
  String short(num v) => shortMoney(sym, v);

  switch (r) {
    case InsightRange.week:
      final limit = store.settings.weeklyLimit;
      final thisMonday = mondayOf(now);
      final bars = <Bar>[];
      final starts = <DateTime>[];
      for (var i = 5; i >= 0; i--) {
        final start = DateTime(thisMonday.year, thisMonday.month, thisMonday.day - 7 * i);
        final end = DateTime(start.year, start.month, start.day + 6);
        final v = _sum(store.expenses.where((e) => e.type != SpendType.saving && !e.date.isBefore(start) && !e.date.isAfter(end)));
        bars.add(Bar(_md(start), v));
        starts.add(start);
      }
      final over = bars.where((b) => b.value > limit).length;
      final cur = bars.last.value;
      final endThis = DateTime(thisMonday.year, thisMonday.month, thisMonday.day + 6);
      final caption = 'This week · ${_md(thisMonday)} to ${endThis.month == thisMonday.month ? endThis.day : _md(endThis)}';
      final (PennyMood mood, String text) = switch (over) {
        0 when bars.every((b) => b.value == 0) => (PennyMood.sleepy, 'No spending logged in the last 6 weeks. Add expenses with + to see your weeks.'),
        0 => (PennyMood.happy, 'All of the last 6 weeks stayed under your ${short(limit)} limit. Nice and steady.'),
        _ when over >= 3 => (
            PennyMood.worried,
            '$over of the last 6 weeks went over your ${short(limit)} limit. '
                'The biggest was the week of ${bars.reduce((a, b) => a.value >= b.value ? a : b).label} at ${short(bars.map((b) => b.value).reduce(math.max))}, so try spreading big bills.'
          ),
        _ => (
            PennyMood.happy,
            '$over of the last 6 weeks went over your ${short(limit)} limit. This week you are at ${limit > 0 ? (cur / limit * 100).round() : 0}% of it.'
          ),
      };
      return InsightData(caption: caption, headline: '${fmt.money(cur)} spent', bars: bars, limit: limit, mood: mood, text: text);

    case InsightRange.month:
      final months = [for (var i = 5; i >= 0; i--) DateTime(now.year, now.month - i)];
      final bars = [
        for (final m in months) Bar(Fmt.monthShort.format(m), store.summary(m).total),
      ];
      // Drop empty months at the start so new users don't see a row of zeros.
      while (bars.length > 1 && bars.first.value == 0) {
        bars.removeAt(0);
        months.removeAt(0);
      }
      final s = store.summary(DateTime(now.year, now.month));
      final want = s.byType.firstWhere((l) => l.type == SpendType.want);
      final wantPct = want.budget > 0 ? (want.actual / want.budget * 100).round() : 0;
      final name = DateFormatCache.month(now);
      final earlier = bars.take(bars.length - 1).where((b) => b.value > 0).map((b) => b.value);
      final (PennyMood mood, String text) = s.total == 0
          ? (PennyMood.sleepy, 'Nothing logged in $name yet.')
          : want.actual > want.budget && want.budget > 0
              ? (PennyMood.worried, 'Wants are at $wantPct% of budget in $name. A few no-spend days would help.')
              : earlier.isNotEmpty && s.total < earlier.reduce(math.min)
                  ? (PennyMood.happy, '$name is your calmest month yet. Wants are at $wantPct% of budget.')
                  : (PennyMood.happy, 'Wants are at $wantPct% of budget so far in $name.');
      return InsightData(caption: '$name so far', headline: '${fmt.money(s.total)} spent', bars: bars, limit: 0, mood: mood, text: text);

    case InsightRange.year:
      final q = (now.month - 1) ~/ 3 + 1;
      final bars = [
        for (var i = 1; i <= q; i++)
          Bar('Q$i', _sum(store.expenses.where((e) => e.date.year == now!.year && (e.date.month - 1) ~/ 3 + 1 == i))),
      ];
      final total = bars.fold(0.0, (a, b) => a + b.value);
      var hit = 0, counted = 0;
      for (var m = 1; m <= now.month; m++) {
        final s = store.summary(DateTime(now.year, m));
        if (s.total == 0) continue;
        counted++;
        final save = s.byType.firstWhere((l) => l.type == SpendType.saving);
        if (save.budget <= 0 || save.actual >= save.budget) hit++;
      }
      final (PennyMood mood, String text) = counted == 0
          ? (PennyMood.sleepy, 'Nothing logged in ${now.year} yet.')
          : hit == counted
              ? (PennyMood.cheer, 'Savings hit 100% of target every month this year. Future you says thanks.')
              : hit * 2 >= counted
                  ? (PennyMood.happy, 'Savings hit the target in $hit of $counted months this year. Keep it going.')
                  : (PennyMood.worried, 'Savings hit the target in only $hit of $counted months this year. Try saving first, on payday.');
      return InsightData(caption: '${now.year} so far', headline: '${short(total)} spent', bars: bars, limit: 0, mood: mood, text: text);
  }
}

String _md(DateTime d) => '${Fmt.monthShort.format(d)} ${d.day}';

class InsightsOverview extends StatefulWidget {
  const InsightsOverview({super.key});

  @override
  State<InsightsOverview> createState() => _InsightsOverviewState();
}

class _InsightsOverviewState extends State<InsightsOverview> {
  InsightRange _range = InsightRange.week;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final d = buildInsight(_range, store);
    final sym = store.settings.currencySymbol;

    return ListView(
      padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 14, 24, 120 + MediaQuery.paddingOf(context).bottom),
      children: [
        Rise(child: Semantics(header: true, child: Text('Insights', style: MtText.title(t.ink)))),
        const SizedBox(height: 18),
        Rise(
          delay: const Duration(milliseconds: 50),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(22)),
            child: Row(children: [
              for (final r in InsightRange.values)
                Expanded(
                  child: MtPress(
                    semanticLabel: r.name,
                    onTap: () => setState(() => _range = r),
                    child: Semantics(
                      selected: r == _range,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: r == _range ? t.ink : Colors.transparent, borderRadius: BorderRadius.circular(18)),
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 300),
                          style: MtText.chip(r == _range ? t.bg : t.muted),
                          child: Text(switch (r) {
                            InsightRange.week => 'Week',
                            InsightRange.month => 'Month',
                            InsightRange.year => 'Year',
                          }),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 26),
        Rise(
          key: ValueKey('cap-$_range'),
          delay: const Duration(milliseconds: 100),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.caption, style: MtText.label(t.muted)),
            const SizedBox(height: 2),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(d.headline, style: MtText.headline(t.ink))),
          ]),
        ),
        const SizedBox(height: 18),
        BarChart(key: ValueKey('chart-$_range'), data: d, symbol: sym),
        const SizedBox(height: 26),
        // Calendar right under the chart; tap a month to open that month.
        const Rise(delay: Duration(milliseconds: 250), child: SpendCalendar()),
        const SizedBox(height: 26),
        Rise(
          key: ValueKey('penny-$_range'),
          delay: const Duration(milliseconds: 400),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(22)),
            child: Row(children: [
              Penny(mood: d.mood, size: 64),
              const SizedBox(width: 14),
              Expanded(child: Semantics(liveRegion: true, child: Text(d.text, style: MtText.body(t.ink)))),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        Rise(
          delay: const Duration(milliseconds: 450),
          child: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const Scaffold(body: InsightsScreen())),
              ),
              child: const Text('Weekly table & daily spend'),
            ),
          ),
        ),
      ],
    );
  }
}

/// 210 px bar chart (§5.4): value above, label below, staggered **growY**,
/// coral when over the limit, accent for the current bar, idle grey otherwise.
class BarChart extends StatelessWidget {
  const BarChart({super.key, required this.data, required this.symbol});
  final InsightData data;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final maxV = math.max(data.bars.fold(0.0, (a, b) => math.max(a, b.value)), data.limit) * 1.08;
    final scale = maxV <= 0 ? 0.0 : 160 / maxV;
    return SizedBox(
      height: 210,
      child: Stack(clipBehavior: Clip.none, children: [
        if (data.limit > 0 && maxV > 0) ...[
          Positioned(
            left: 0,
            right: 0,
            bottom: data.limit * scale + 22,
            child: Opacity(opacity: .8, child: CustomPaint(size: const Size.fromHeight(2), painter: _Dash(t.coral))),
          ),
          Positioned(
            right: 0,
            bottom: data.limit * scale + 26,
            child: Text('limit ${shortMoney(symbol, data.limit)}', style: MtText.barValue(t.coral).copyWith(fontSize: 12)),
          ),
        ],
        Positioned.fill(
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < data.bars.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  label: '${data.bars[i].label}: ${shortMoney(symbol, data.bars[i].value)}',
                  child: ExcludeSemantics(
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(shortMoney(symbol, data.bars[i].value), style: MtText.barValue(t.muted)),
                      ),
                      const SizedBox(height: 8),
                      Grow.y(
                        delay: Duration(milliseconds: 150 + i * 80),
                        child: Container(
                          height: math.max(data.bars[i].value * scale, data.bars[i].value > 0 ? 6 : 2),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: data.limit > 0 && data.bars[i].value > data.limit
                                ? t.coral
                                : i == data.bars.length - 1
                                    ? t.accent
                                    : t.idleBar,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FittedBox(fit: BoxFit.scaleDown, child: Text(data.bars[i].label, style: MtText.axis(t.muted))),
                    ]),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _Dash extends CustomPainter {
  _Dash(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (double x = 0; x < size.width; x += 10) {
      canvas.drawLine(Offset(x, 0), Offset(math.min(x + 6, size.width), 0), p);
    }
  }

  @override
  bool shouldRepaint(_Dash o) => o.color != color;
}
