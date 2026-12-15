import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/logic/analytics.dart';
import 'package:money_tracker/models/models.dart';

/// These tests pin the app's maths to the formulas in the Excel template.
void main() {
  const settings = AppSettings();
  final cats = [
    const SpendCategory(id: 'life', name: 'Life Infrastructure', type: SpendType.need, color: 0, icon: 'home'),
    const SpendCategory(id: 'fun', name: 'Lifestyle Enjoyment', type: SpendType.want, color: 0, icon: 'celebration'),
    const SpendCategory(id: 'future', name: 'Future Me', type: SpendType.saving, color: 0, icon: 'savings'),
  ];
  Expense e(String d, String cat, double amt, SpendType t, {String mode = 'upi'}) => Expense(
        id: '$d$cat$amt',
        date: DateTime.parse(d),
        description: 'x',
        categoryId: cat,
        amount: amt,
        paymentModeId: mode,
        type: t,
      );

  test('Setup tab: salary projection and 50/30/20 split (FLOOR/CEILING)', () {
    final b = resolveYearBudgets([const YearPlan(year: 2026, salary: 50000)], settings);
    expect(b.map((x) => x.year), [2026, 2027, 2028, 2029, 2030]);
    expect(b[0].needs, 25000);
    expect(b[0].wants, 15000);
    expect(b[0].savings, 10000);
    expect(b[1].salary, closeTo(55000, 0.001)); // =B2*1.1
    expect(b[2].salary, closeTo(60500, 0.001));
    expect(b[3].needs, (66550 * .5).floorToDouble());
    expect(b[1].projected, isTrue);
  });

  test('Calc tab: budget vs actual, amount left, percent left', () {
    final ex = [
      e('2026-04-02', 'life', 12000, SpendType.need),
      e('2026-04-03', 'fun', 3000, SpendType.want),
      e('2026-04-05', 'future', 5000, SpendType.saving),
      e('2026-05-01', 'fun', 999, SpendType.want), // next month, excluded
    ];
    final s = summarizeMonth(
      month: DateTime(2026, 4),
      expenses: ex,
      categories: cats,
      plans: [const YearPlan(year: 2026, salary: 50000)],
      settings: settings,
    );
    expect(s.total, 20000);
    expect(s.amountLeft, 30000);
    expect(s.percentLeft, closeTo(.6, 1e-9));
    expect(s.byType.firstWhere((l) => l.type == SpendType.need).difference, 13000);
    expect(s.byCategory['fun'], 3000);
  });

  test('Weekly Analysis: Monday-Sunday weeks, all types, filters', () {
    final ex = [
      e('2025-12-30', 'life', 100, SpendType.need),
      e('2026-01-04', 'future', 2000, SpendType.saving, mode: 'bank'),
      e('2026-01-05', 'fun', 50, SpendType.want),
    ];
    final rows = weeklyRows(expenses: ex, fromMonth: DateTime(2026, 1), toMonth: DateTime(2026, 1), limit: 1000);
    expect(rows.first.start, DateTime(2025, 12, 29)); // template's first row
    expect(rows.first.spend, 2100);
    expect(rows.first.ratio, 210);
    expect(rows[1].spend, 50);
    final upiOnly = weeklyRows(
        expenses: ex, fromMonth: DateTime(2026, 1), toMonth: DateTime(2026, 1), limit: 1000, paymentModeId: 'upi');
    expect(upiOnly.first.spend, 100);
  });

  test('Monthly Analysis: daily spend counts Need + Want only', () {
    final ex = [
      e('2026-04-01', 'life', 100, SpendType.need),
      e('2026-04-01', 'fun', 50, SpendType.want),
      e('2026-04-01', 'future', 1000, SpendType.saving),
    ];
    final d = dailySpend(DateTime(2026, 4), ex);
    expect(d.length, 30);
    expect(d.first.value, 150);
    expect(d[1].value, 0);
  });

  test('Score is 10 when within budget and savings hit', () {
    expect(
        monthScore(const [
          TypeLine(SpendType.need, 100, 90),
          TypeLine(SpendType.want, 100, 100),
          TypeLine(SpendType.saving, 50, 60),
        ]),
        10);
    expect(scoreBand(7.5), ScoreBand.ok);
  });
}
