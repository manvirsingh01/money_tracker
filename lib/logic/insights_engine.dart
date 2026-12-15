import 'dart:math' as math;

import '../models/models.dart';
import 'analytics.dart';

/// One thing worth changing, with the money it could save each month.
class Finding {
  const Finding({required this.kind, required this.fact, required this.action, required this.saving});

  /// growth | over_pace | weekly | small_repeats | concentration | savings_gap | credit
  final String kind;

  /// What the numbers show ("Lifestyle Enjoyment ₹9,800 vs usual ₹6,900").
  final String fact;

  /// What to do about it.
  final String action;

  /// Rough ₹ a month this could free up (0 when it's about habits, not money).
  final double saving;
}

/// Looks at the current month and the three before it and returns at most
/// [limit] findings, biggest saving first. Pure and deterministic.
List<Finding> spendingFindings({
  required List<Expense> expenses,
  required List<SpendCategory> categories,
  required List<PaymentMode> paymentModes,
  required List<YearPlan> plans,
  required AppSettings settings,
  required DateTime today,
  required String Function(num) money,
  String? focus,
  int limit = 5,
}) {
  final t = DateTime(today.year, today.month, today.day);
  final monthStart = DateTime(t.year, t.month);
  final daysInMonth = DateTime(t.year, t.month + 1, 0).day;
  final elapsed = t.day; // days of this month so far, today included
  final catById = {for (final c in categories) c.id: c};
  SpendType typeOf(Expense e) => catById[e.categoryId]?.type ?? e.type;
  final out = <Finding>[];

  // ---- this month vs the usual pace of the last three months
  final history = [for (var i = 1; i <= 3; i++) DateTime(t.year, t.month - i)];
  final monthsWithData = history.where((m) => expenses.any((e) => e.date.year == m.year && e.date.month == m.month)).toList();
  final thisMonth = <String, double>{};
  final usual = <String, double>{};
  for (final e in expenses) {
    if (!e.date.isBefore(monthStart) && !e.date.isAfter(t)) {
      thisMonth[e.categoryId] = (thisMonth[e.categoryId] ?? 0) + e.amount;
    }
    for (final m in monthsWithData) {
      if (e.date.year == m.year && e.date.month == m.month) usual[e.categoryId] = (usual[e.categoryId] ?? 0) + e.amount;
    }
  }
  if (monthsWithData.isNotEmpty && elapsed >= 5) {
    for (final c in categories.where((c) => c.type != SpendType.saving)) {
      final avg = (usual[c.id] ?? 0) / monthsWithData.length;
      if (avg < 500) continue;
      final soFar = thisMonth[c.id] ?? 0;
      final usualByNow = avg * elapsed / daysInMonth;
      if (soFar > usualByNow * 1.2 && soFar - usualByNow >= 300) {
        final pct = ((soFar / usualByNow - 1) * 100).round();
        final projected = soFar / elapsed * daysInMonth;
        out.add(Finding(
          kind: 'growth',
          fact: '${c.name}: ${money(soFar)} so far, usually ${money(usualByNow)} by this date (+$pct%)',
          action: 'Keep ${c.name} near ${money(avg)} this month',
          saving: math.max(0, projected - avg),
        ));
      }
    }
  }

  // ---- needs / wants on pace to go over budget
  final summary = summarizeMonth(month: monthStart, expenses: expenses, categories: categories, plans: plans, settings: settings);
  for (final line in summary.byType.where((l) => l.type != SpendType.saving && l.budget > 0)) {
    final projected = elapsed >= 5 ? line.actual / elapsed * daysInMonth : line.actual;
    if (projected > line.budget * 1.02) {
      final left = math.max(0, line.budget - line.actual);
      final perDay = left / math.max(1, daysInMonth - elapsed + 1);
      out.add(Finding(
        kind: 'over_pace',
        fact: '${line.type.label}s on pace for ${money(projected)} of ${money(line.budget)}',
        action: line.actual >= line.budget
            ? 'Pause ${line.type.label.toLowerCase()} spending where you can until next month'
            : 'Hold ${line.type.label.toLowerCase()}s to about ${money(perDay)} a day for the rest of the month',
        saving: projected - line.budget,
      ));
    }
  }

  // ---- weeks over the weekly limit (last six full weeks)
  if (settings.weeklyLimit > 0) {
    final thisMonday = mondayOf(t);
    var over = 0;
    var excess = 0.0;
    for (var i = 1; i <= 6; i++) {
      final a = thisMonday.subtract(Duration(days: 7 * i));
      final b = a.add(const Duration(days: 7));
      final spend = expenses
          .where((e) => !e.date.isBefore(a) && e.date.isBefore(b) && typeOf(e) != SpendType.saving)
          .fold(0.0, (s, e) => s + e.amount);
      if (spend > settings.weeklyLimit) {
        over++;
        excess += spend - settings.weeklyLimit;
      }
    }
    if (over >= 2) {
      out.add(Finding(
        kind: 'weekly',
        fact: '$over of the last 6 weeks went over your ${money(settings.weeklyLimit)} weekly limit',
        action: 'Plan big bills ahead and check the week total before extra spends',
        saving: excess / 6 * 4.3 * .3,
      ));
    }
  }

  // ---- small repeated spends in the last 30 days ("latte factor")
  final since = t.subtract(const Duration(days: 30));
  final recent = expenses.where((e) => e.date.isAfter(since) && !e.date.isAfter(t) && typeOf(e) != SpendType.saving).toList();
  final small = <String, List<Expense>>{};
  for (final e in recent) {
    if (e.amount < 300 && e.description.trim().isNotEmpty) {
      (small[e.description.trim().toLowerCase()] ??= []).add(e);
    }
  }
  for (final entry in small.entries.where((x) => x.value.length >= 6)) {
    final total = entry.value.fold(0.0, (s, e) => s + e.amount);
    final name = entry.value.first.description.trim();
    out.add(Finding(
      kind: 'small_repeats',
      fact: '$name ×${entry.value.length} in 30 days = ${money(total)}',
      action: 'Halve the $name runs',
      saving: total / 2,
    ));
  }

  // ---- a few payees take most of the wants
  final wants = recent.where((e) => typeOf(e) == SpendType.want).toList();
  final wantTotal = wants.fold(0.0, (s, e) => s + e.amount);
  if (wantTotal >= 2000) {
    final byPayee = <String, double>{};
    final names = <String, String>{};
    for (final e in wants) {
      final k = e.description.trim().toLowerCase();
      if (k.isEmpty) continue;
      byPayee[k] = (byPayee[k] ?? 0) + e.amount;
      names[k] = e.description.trim();
    }
    final top = (byPayee.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(3).toList();
    final topSum = top.fold(0.0, (s, e) => s + e.value);
    if (top.length >= 2 && topSum / wantTotal > .4) {
      out.add(Finding(
        kind: 'concentration',
        fact: '${top.map((e) => names[e.key]).join(' + ')} = ${money(topSum)}, ${(topSum / wantTotal * 100).round()}% of your wants in 30 days',
        action: 'Set a monthly cap for ${names[top.first.key]}',
        saving: topSum * .25,
      ));
    }
  }

  // ---- savings behind target
  final save = summary.byType.firstWhere((l) => l.type == SpendType.saving);
  if (save.budget > 0 && save.actual < save.budget) {
    final gap = save.budget - save.actual;
    final firstSaving = categories.where((c) => c.type == SpendType.saving).firstOrNull;
    out.add(Finding(
      kind: 'savings_gap',
      fact: 'Savings ${money(save.actual)} of the ${money(save.budget)} target this month',
      action: 'Move ${money(gap)} to ${firstSaving?.name ?? 'savings'} early in the month',
      saving: 0,
    ));
  }

  // ---- most fun spends on credit card
  final credit = paymentModes.where((m) => m.name.toLowerCase().contains('credit')).map((m) => m.id).toSet();
  if (credit.isNotEmpty && wantTotal >= 2000) {
    final onCredit = wants.where((e) => credit.contains(e.paymentModeId)).fold(0.0, (s, e) => s + e.amount);
    if (onCredit / wantTotal > .5) {
      out.add(Finding(
        kind: 'credit',
        fact: '${(onCredit / wantTotal * 100).round()}% of your wants in 30 days went on credit card',
        action: 'Use UPI or debit for small fun spends so they feel real',
        saving: onCredit * .1,
      ));
    }
  }

  // Focus on one bucket or category when asked.
  Iterable<Finding> picked = out;
  if (focus != null && focus != 'overall') {
    final f = focus.toLowerCase();
    final matching = out.where((x) => x.fact.toLowerCase().contains(f) || x.action.toLowerCase().contains(f));
    if (matching.isNotEmpty) picked = matching;
  }
  final ranked = picked.toList()
    ..sort((a, b) {
      final ka = a.saving > 0 ? a.saving : (a.kind == 'savings_gap' ? 1.0 : 0.0);
      final kb = b.saving > 0 ? b.saving : (b.kind == 'savings_gap' ? 1.0 : 0.0);
      return kb.compareTo(ka);
    });
  return ranked.take(limit).toList();
}
