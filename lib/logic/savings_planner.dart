import 'dart:math' as math;

import '../models/models.dart';
import 'analytics.dart';

/// Builds a savings plan with plain arithmetic (no AI). Rules:
///  1. Fixed bills (same payee and amount in 2+ of the last 3 months) are
///     never cut.
///  2. The money comes from wants first, in proportion to how much each
///     can flex, at most 40% of a category.
///  3. Then up to 10% of variable needs.
///  4. If that still isn't enough, [SavingsPlan.achievable] says so.
SavingsPlan buildSavingsPlan({
  required List<Expense> expenses,
  required List<SpendCategory> categories,
  required List<YearPlan> plans,
  required AppSettings settings,
  required DateTime today,
  required String Function(num) money,
  required String id,
  double? targetAmount,
  double? targetPercent,
  bool nextMonth = false,
}) {
  final t = DateTime(today.year, today.month, today.day);
  final start = nextMonth ? DateTime(t.year, t.month + 1) : DateTime(t.year, t.month);
  final end = DateTime(start.year, start.month + 1);
  final from = nextMonth ? start : t; // first day still to come
  final remainingDays = end.difference(from).inDays; // today included
  final catById = {for (final c in categories) c.id: c};
  SpendType typeOf(Expense e) => catById[e.categoryId]?.type ?? e.type;

  final budget = budgetForYear(plans, settings, start.year);
  final salary = budget.salary;

  // Spent so far in the period, per category.
  final spent = <String, double>{};
  var savedSoFar = 0.0;
  for (final e in expenses) {
    if (!e.date.isBefore(start) && e.date.isBefore(end) && !e.date.isAfter(t)) {
      spent[e.categoryId] = (spent[e.categoryId] ?? 0) + e.amount;
      if (typeOf(e) == SpendType.saving) savedSoFar += e.amount;
    }
  }

  // Usual daily pace over the last 90 days, per category.
  final since = t.subtract(const Duration(days: 90));
  final pace = <String, double>{};
  final firstDay = expenses.isEmpty ? t : expenses.map((e) => e.date).reduce((a, b) => a.isBefore(b) ? a : b);
  final window = math.max(14, math.min(90, t.difference(firstDay).inDays + 1));
  for (final e in expenses) {
    if (e.date.isAfter(since) && !e.date.isAfter(t)) pace[e.categoryId] = (pace[e.categoryId] ?? 0) + e.amount / window;
  }

  // Fixed bills still to come this period.
  final fixedLeft = <String, double>{};
  final history = [for (var i = 1; i <= 3; i++) DateTime(start.year, start.month - i)];
  final seen = <String, Set<int>>{};
  final bill = <String, Expense>{};
  for (final e in expenses) {
    if (typeOf(e) != SpendType.need) continue;
    final hi = history.indexWhere((m) => e.date.year == m.year && e.date.month == m.month);
    if (hi < 0) continue;
    final k = '${e.categoryId}|${e.description.trim().toLowerCase()}|${e.amount.round()}';
    (seen[k] ??= {}).add(hi);
    bill[k] = e;
  }
  for (final k in seen.keys.where((k) => seen[k]!.length >= 2)) {
    final e = bill[k]!;
    final paid = expenses.any((x) =>
        !x.date.isBefore(start) &&
        x.date.isBefore(end) &&
        x.categoryId == e.categoryId &&
        x.description.trim().toLowerCase() == e.description.trim().toLowerCase());
    if (!paid) fixedLeft[e.categoryId] = (fixedLeft[e.categoryId] ?? 0) + e.amount;
  }

  // Forecast and the part that can flex, for needs and wants.
  final spendCats = categories.where((c) => c.type != SpendType.saving).toList();
  final forecast = <String, double>{};
  final floor = <String, double>{};
  for (final c in spendCats) {
    final s = spent[c.id] ?? 0;
    final f = math.max(s + (pace[c.id] ?? 0) * remainingDays, s + (fixedLeft[c.id] ?? 0));
    forecast[c.id] = f;
    floor[c.id] = s + (fixedLeft[c.id] ?? 0);
  }
  final forecastSpend = forecast.values.fold(0.0, (a, b) => a + b);

  // Target: the user's figure, a % of salary, or a "stretch" default.
  double target;
  if (targetAmount != null && targetAmount > 0) {
    target = targetAmount;
  } else if (targetPercent != null && targetPercent > 0) {
    target = salary * targetPercent / 100;
  } else {
    final moneyLeft = salary - forecastSpend - savedSoFar;
    final shortfall = budget.savings - savedSoFar;
    target = math.max(moneyLeft * .10, shortfall);
    target = math.max(500, (target / 500).ceil() * 500.0);
  }
  if (!target.isFinite || target < 0) target = 0;

  // What's free without cutting anything, and what must be cut.
  final headroom = math.max(0.0, salary - forecastSpend - savedSoFar);
  var needCut = math.max(0.0, target - headroom);

  final cut = <String, double>{for (final c in spendCats) c.id: 0.0};
  void allocate(SpendType type, double maxShare) {
    if (needCut <= 0.5) return;
    final room = <String, double>{};
    for (final c in spendCats.where((c) => c.type == type)) {
      final flex = math.max(0.0, forecast[c.id]! - floor[c.id]!);
      final r = math.min(flex, forecast[c.id]! * maxShare) - cut[c.id]!;
      if (r > 0.5) room[c.id] = r;
    }
    // Water-fill in proportion to room until the need is met or room runs out.
    for (var pass = 0; pass < 6 && needCut > 0.5 && room.isNotEmpty; pass++) {
      final total = room.values.fold(0.0, (a, b) => a + b);
      final take = math.min(needCut, total);
      for (final id in room.keys.toList()) {
        final share = take * room[id]! / total;
        final got = math.min(share, room[id]!);
        cut[id] = cut[id]! + got;
        needCut -= got;
        room[id] = room[id]! - got;
        if (room[id]! <= 0.5) room.remove(id);
      }
    }
  }

  allocate(SpendType.want, .40);
  allocate(SpendType.need, .10);
  final totalCut = cut.values.fold(0.0, (a, b) => a + b);
  final achievable = math.min(target, headroom + totalCut).toDouble();

  // Round caps to ₹10 so they read well.
  final caps = [
    for (final c in spendCats)
      if (forecast[c.id]! >= 1)
        CategoryCap(
          categoryId: c.id,
          forecast: (forecast[c.id]!).roundToDouble(),
          cap: (math.max(floor[c.id]!, forecast[c.id]! - cut[c.id]!) / 10).floor() * 10.0,
        ),
  ]..sort((a, b) => b.cut.compareTo(a.cut));

  final spentNW = spendCats.fold(0.0, (s, c) => s + (spent[c.id] ?? 0));
  final fixedTotal = fixedLeft.values.fold(0.0, (a, b) => a + b);
  final daily = math.max(0.0, (salary - savedSoFar - achievable - spentNW - fixedTotal) / math.max(1, remainingDays));
  final dailyRounded = (daily / 10).floor() * 10.0;
  final weekly = math.max(0.0, (dailyRounded * 7 / 10).floor() * 10.0);

  final saving = categories.where((c) => c.type == SpendType.saving).firstOrNull;
  final topCut = caps.where((c) => c.cut >= 10).take(2).toList();
  final monthName = _monthNames[start.month - 1];
  final actions = <String>[
    if (achievable > 0) 'Move ${money(achievable)} to ${saving?.name ?? 'savings'} ${nextMonth ? 'on payday' : 'today'}',
    for (final c in topCut) 'Keep ${catById[c.categoryId]?.name ?? 'this category'} under ${money(c.cap)} for $monthName',
    if (dailyRounded > 0) 'Aim for ${money(dailyRounded)} a day on needs and wants',
  ];

  return SavingsPlan(
    id: id,
    start: start,
    end: end,
    target: target.roundToDouble(),
    achievable: achievable.roundToDouble(),
    caps: caps,
    dailyAllowance: dailyRounded,
    newWeeklyLimit: weekly,
    previousWeeklyLimit: settings.plan?.previousWeeklyLimit ?? settings.weeklyLimit,
    actions: actions,
    reserveNow: achievable.roundToDouble(),
  );
}

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Spend so far against each cap of an applied plan.
Map<String, double> planProgress(SavingsPlan p, List<Expense> expenses) {
  final out = {for (final c in p.caps) c.categoryId: 0.0};
  for (final e in expenses) {
    if (p.activeOn(e.date) && out.containsKey(e.categoryId)) out[e.categoryId] = out[e.categoryId]! + e.amount;
  }
  return out;
}
