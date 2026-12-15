import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/ai/intent.dart';
import 'package:money_tracker/ai/prompts.dart';
import 'package:money_tracker/ai/tools/query_tool.dart';
import 'package:money_tracker/data/seed.dart';
import 'package:money_tracker/logic/insights_engine.dart';
import 'package:money_tracker/logic/savings_planner.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/ui/format.dart';

final today = DateTime(2026, 12, 15);
final fmt = Fmt('₹');
String money(num v) => fmt.money(v.roundToDouble());

final cats = defaultCategories;
final modes = defaultPaymentModes;
const plans = [YearPlan(year: 2026, salary: 50000)];
const settings = AppSettings(weeklyLimit: 10000);

int _n = 0;
Expense ex(DateTime d, String desc, String cat, double amt, {String mode = 'pm-upi'}) => Expense(
      id: 'e${_n++}',
      date: d,
      description: desc,
      categoryId: cat,
      amount: amt,
      paymentModeId: mode,
      type: cats.firstWhere((c) => c.id == cat).type,
    );

List<Expense> sample() {
  final out = <Expense>[];
  for (var m = 9; m <= 12; m++) {
    out.add(ex(DateTime(2026, m, 1), 'Rent', 'cat-life', 15000, mode: 'pm-bank'));
    final lastDay = m == 12 ? 15 : 28;
    for (var d = 2; d <= lastDay; d += 2) {
      out.add(ex(DateTime(2026, m, d), 'Chai', 'cat-life-enjoy', 30));
      out.add(ex(DateTime(2026, m, d), 'Swiggy', 'cat-life-enjoy', m == 12 ? 600 : 250));
    }
  }
  return out;
}

QueryTool tool(List<Expense> e) =>
    QueryTool(expenses: e, categories: cats, plans: plans, settings: settings, today: today, money: money);

void main() {
  group('query tool', () {
    test('month total matches the app summary', () {
      final e = sample();
      final r = tool(e).run(const QueryIntent(metric: QueryMetric.totalSpent));
      final expected = e.where((x) => x.date.month == 12).fold(0.0, (a, x) => a + x.amount);
      expect(r.facts['spent'], money(expected));
      expect(r.facts['budget'], '₹50,000');
      expect(r.facts['days_left'], '17');
      expect(r.text, contains(money(expected)));
    });
    test('category total, biggest and count', () {
      final t = tool(sample());
      final cat = t.run(const QueryIntent(metric: QueryMetric.categoryTotal, category: 'Lifestyle Enjoyment'));
      expect(cat.facts['spent'], money(7 * 630));
      expect(t.run(const QueryIntent(metric: QueryMetric.biggestExpense)).facts['amount'], '₹15,000');
      expect(t.run(const QueryIntent(metric: QueryMetric.count, period: 'this_week')).facts['expenses'], '2');
    });
    test('compare uses the same number of days', () {
      final r = tool(sample()).run(const QueryIntent(metric: QueryMetric.comparePrevious));
      expect(r.facts['previous_period'], contains('same number of days'));
    });
    test('empty periods are handled', () {
      final r = tool(const []).run(const QueryIntent(metric: QueryMetric.biggestExpense, period: 'last_week'));
      expect(r.text, contains('No expenses'));
    });
  });

  group('advice engine', () {
    test('spots growth and small repeats', () {
      final f = spendingFindings(
        expenses: sample(),
        categories: cats,
        paymentModes: modes,
        plans: plans,
        settings: settings,
        today: today,
        money: money,
      );
      expect(f, isNotEmpty);
      expect(f.length, lessThanOrEqualTo(5));
      expect(f.map((x) => x.kind), contains('growth'));
      expect(f.map((x) => x.kind), contains('small_repeats'));
      // Ranked by money saved.
      for (var i = 1; i < f.length; i++) {
        final a = f[i - 1].saving, b = f[i].saving;
        if (b > 0) expect(a, greaterThanOrEqualTo(b));
      }
    });
  });

  group('savings planner', () {
    SavingsPlan plan({double? target}) => buildSavingsPlan(
          expenses: sample(),
          categories: cats,
          plans: plans,
          settings: settings,
          today: today,
          money: money,
          id: 'p',
          targetAmount: target,
        );

    test('never cuts below fixed bills or what is already spent', () {
      final p = plan(target: 30000);
      for (final c in p.caps) {
        expect(c.cap, lessThanOrEqualTo(c.forecast + 1));
        expect(c.cap, greaterThanOrEqualTo(0));
      }
      final rent = p.caps.firstWhere((c) => c.categoryId == 'cat-life');
      expect(rent.cap, greaterThanOrEqualTo(15000));
    });
    test('reports an honest achievable amount', () {
      final huge = plan(target: 45000);
      expect(huge.shortOfTarget, isTrue);
      expect(huge.achievable, lessThan(45000));
      final small = plan(target: 2000);
      expect(small.achievable, 2000);
      expect(small.shortOfTarget, isFalse);
    });
    test('daily allowance and weekly limit are never negative', () {
      for (final t in <double>[500, 5000, 20000, 60000]) {
        final p = plan(target: t);
        expect(p.dailyAllowance, greaterThanOrEqualTo(0));
        expect(p.newWeeklyLimit, greaterThanOrEqualTo(0));
      }
    });
    test('survives a round trip through settings JSON', () {
      final p = plan(target: 5000);
      final s = AppSettings.fromJson(settings.copyWith(plan: p).toJson());
      expect(s.plan!.achievable, p.achievable);
      expect(s.plan!.caps.length, p.caps.length);
      expect(AppSettings.fromJson(s.copyWith(clearPlan: true).toJson()).plan, isNull);
      expect(SavingsPlan.fromJson({'id': 'x', 'start': 'bad'}), isNull);
    });
  });

  group('number guard', () {
    test('accepts copied figures, rejects invented ones', () {
      final facts = {'spent': '₹38,306', 'budget': '₹50,000', 'percent_used': '77'};
      expect(numbersAreGrounded("You've spent ₹38,306, 77% of ₹50,000.", facts.values), isTrue);
      expect(numbersAreGrounded("You've spent ₹38,000.", facts.values), isFalse);
      expect(numbersAreGrounded('About ₹306 left.', facts.values), isFalse, reason: 'substring of 38306 is not a fact');
      expect(numbersAreGrounded('1. Cut back.', facts.values), isTrue);
    });
  });

  test('period ranges', () {
    expect(PeriodRange.resolve('this_week', today).start, DateTime(2026, 12, 14));
    expect(PeriodRange.resolve('last_month', today).label, 'November 2026');
    expect(PeriodRange.resolve('month:2026-2', today).end, DateTime(2026, 3));
    expect(PeriodRange.resolve('custom:2026-12-01..2026-12-10', today).days, 10);
    expect(PeriodRange.resolve('garbage', today).key, 'this_month');
  });

  test('Ask Penny code makes no network calls', () {
    final files = Directory('lib/ai').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final src = f.readAsStringSync();
      for (final banned in ['package:http', 'dart:io', 'firebase', 'cloud_firestore', 'HttpClient', 'url_launcher']) {
        expect(src.contains(banned), isFalse, reason: '${f.path} must not use $banned');
      }
    }
  });
}
