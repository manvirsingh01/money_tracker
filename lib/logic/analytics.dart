import 'dart:math' as math;

import '../models/models.dart';

/// Pure functions that reproduce the formulas of the Excel template.
/// Kept free of Flutter imports so they're easy to unit-test.

// ---------------------------------------------------------------- Setup tab

/// Resolves salary rows the way Setup!B3:B6 do (=previous * 1.1), so any year
/// without an explicit salary is projected from the nearest earlier one.
List<YearBudget> resolveYearBudgets(List<YearPlan> plans, AppSettings s, {int extraYears = 4}) {
  final explicit = {for (final p in plans) if (p.salary != null) p.year: p.salary!};
  final allYears = plans.map((p) => p.year).toList();
  if (allYears.isEmpty) allYears.add(DateTime.now().year);
  final first = allYears.reduce(math.min);
  final last = math.max(allYears.reduce(math.max), first + extraYears);
  final out = <YearBudget>[];
  double? prev;
  for (var y = first; y <= last; y++) {
    final has = explicit.containsKey(y);
    final salary = has ? explicit[y]! : (prev == null ? 0.0 : prev * (1 + s.growthRate / 100));
    out.add(YearBudget(year: y, salary: salary, projected: !has, split: s.split));
    prev = salary;
  }
  return out;
}

YearBudget budgetForYear(List<YearPlan> plans, AppSettings s, int year) {
  final all = resolveYearBudgets(plans, s, extraYears: 0);
  final hit = all.where((b) => b.year == year);
  if (hit.isNotEmpty) return hit.first;
  if (all.isEmpty || year < all.first.year) {
    return YearBudget(year: year, salary: 0, projected: true, split: s.split);
  }
  // Beyond the last known year: keep projecting.
  final last = all.last;
  final salary = last.salary * math.pow(1 + s.growthRate / 100, year - last.year);
  return YearBudget(year: year, salary: salary.toDouble(), projected: true, split: s.split);
}

// ----------------------------------------------------------------- Calc tab

class TypeLine {
  const TypeLine(this.type, this.budget, this.actual);
  final SpendType type;
  final double budget;
  final double actual;
  double get difference => budget - actual; // Calc!J2 = H2 - I2
  double get progress => budget <= 0 ? (actual > 0 ? 1 : 0) : actual / budget;
}

class MonthSummary {
  const MonthSummary({
    required this.month,
    required this.budget,
    required this.byCategory,
    required this.byType,
    required this.total,
    required this.score,
  });

  final DateTime month; // first day of month
  final YearBudget budget;
  final Map<String, double> byCategory; // Calc!A6:B10
  final List<TypeLine> byType; // Calc!G2:J4
  final double total; // Calc!E5
  final double score; // Monthly Analysis!J2

  double get amountLeft => budget.salary - total; // Calc!E6
  double? get percentLeft => budget.salary == 0 ? null : amountLeft / budget.salary; // Calc!E7
}

MonthSummary summarizeMonth({
  required DateTime month,
  required List<Expense> expenses,
  required List<SpendCategory> categories,
  required List<YearPlan> plans,
  required AppSettings settings,
}) {
  final start = DateTime(month.year, month.month);
  final end = DateTime(month.year, month.month + 1); // =EDATE(A2,1)
  final inMonth = expenses.where((e) => !e.date.isBefore(start) && e.date.isBefore(end));
  final byCat = <String, double>{for (final c in categories) c.id: 0};
  final byTypeActual = {for (final t in SpendType.values) t: 0.0};
  final catType = {for (final c in categories) c.id: c.type};
  var total = 0.0;
  for (final e in inMonth) {
    byCat[e.categoryId] = (byCat[e.categoryId] ?? 0) + e.amount;
    // Calc!C6 looks the type up from the category (XLOOKUP into Setup).
    final t = catType[e.categoryId] ?? e.type;
    byTypeActual[t] = byTypeActual[t]! + e.amount;
    total += e.amount;
  }
  final budget = budgetForYear(plans, settings, month.year);
  final lines = [for (final t in SpendType.values) TypeLine(t, budget.budgetFor(t), byTypeActual[t]!)];
  return MonthSummary(
    month: start,
    budget: budget,
    byCategory: byCat,
    byType: lines,
    total: total,
    score: monthScore(lines),
  );
}

/// Monthly score out of 10 (the template shows it in Monthly Analysis!J2 and
/// colours it green >= 8, amber 7..7.99, red < 7).
///
/// Needs and wants each earn 4 points while they stay within budget and lose
/// them in proportion to any overspend; savings earn 2 points in proportion to
/// how much of the savings target was put away.
double monthScore(List<TypeLine> lines) {
  double within(TypeLine l) {
    if (l.actual <= l.budget) return 1;
    if (l.budget <= 0) return 0;
    return (l.budget / l.actual).clamp(0, 1).toDouble();
  }

  final need = lines.firstWhere((l) => l.type == SpendType.need);
  final want = lines.firstWhere((l) => l.type == SpendType.want);
  final save = lines.firstWhere((l) => l.type == SpendType.saving);
  final saveRatio = save.budget <= 0 ? 1.0 : (save.actual / save.budget).clamp(0, 1).toDouble();
  final score = 4 * within(need) + 4 * within(want) + 2 * saveRatio;
  return (score * 10).roundToDouble() / 10;
}

enum ScoreBand { great, ok, poor }

ScoreBand scoreBand(double s) => s >= 8 ? ScoreBand.great : (s >= 7 ? ScoreBand.ok : ScoreBand.poor);

// ------------------------------------------------------- Monthly Analysis tab

/// Daily spend for every day of the month, counting Need + Want only
/// (the MAP/FILTER formula in Monthly Analysis!B5).
List<MapEntry<DateTime, double>> dailySpend(DateTime month, List<Expense> expenses) {
  final days = DateTime(month.year, month.month + 1, 0).day;
  final totals = List<double>.filled(days, 0);
  for (final e in expenses) {
    if (e.date.year == month.year && e.date.month == month.month && e.type != SpendType.saving) {
      totals[e.date.day - 1] += e.amount;
    }
  }
  return [for (var i = 0; i < days; i++) MapEntry(DateTime(month.year, month.month, i + 1), totals[i])];
}

// -------------------------------------------------------- Weekly Analysis tab

class WeekRow {
  const WeekRow(this.start, this.end, this.spend, this.limit);
  final DateTime start; // Monday
  final DateTime end; // Sunday
  final double spend;
  final double limit;
  double get ratio => limit <= 0 ? 0 : spend / limit * 100; // Weekly Analysis!H
}

DateTime mondayOf(DateTime d) => dateOnly(d).subtract(Duration(days: d.weekday - DateTime.monday));

/// Weeks (Mon-Sun) that overlap the months [fromMonth]..[toMonth] inclusive.
/// All spend types count, filtered by category / payment mode ("All" = null).
List<WeekRow> weeklyRows({
  required List<Expense> expenses,
  required DateTime fromMonth,
  required DateTime toMonth,
  required double limit,
  String? categoryId,
  String? paymentModeId,
}) {
  final rangeStart = DateTime(fromMonth.year, fromMonth.month);
  final rangeEnd = DateTime(toMonth.year, toMonth.month + 1, 0);
  final filtered = expenses.where((e) =>
      (categoryId == null || e.categoryId == categoryId) && (paymentModeId == null || e.paymentModeId == paymentModeId));
  final rows = <WeekRow>[];
  for (var w = mondayOf(rangeStart); !w.isAfter(rangeEnd); w = DateTime(w.year, w.month, w.day + 7)) {
    final end = DateTime(w.year, w.month, w.day + 6);
    var sum = 0.0;
    for (final e in filtered) {
      if (!e.date.isBefore(w) && !e.date.isAfter(end)) sum += e.amount;
    }
    rows.add(WeekRow(w, end, sum, limit));
  }
  return rows;
}

/// Quarter helper for the "Quarter" mode (Q1 = Jan..Mar).
(DateTime, DateTime) quarterRange(int year, int quarter) =>
    (DateTime(year, (quarter - 1) * 3 + 1), DateTime(year, (quarter - 1) * 3 + 3));

// ------------------------------------------------------- Yearly Calendar tab

/// Total spend per day of a year (Need + Want, like the monthly view).
Map<DateTime, double> yearHeat(int year, List<Expense> expenses) {
  final out = <DateTime, double>{};
  for (final e in expenses) {
    if (e.date.year == year && e.type != SpendType.saving) {
      final d = dateOnly(e.date);
      out[d] = (out[d] ?? 0) + e.amount;
    }
  }
  return out;
}
