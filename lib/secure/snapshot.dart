import 'dart:convert';

import '../data/repository.dart';
import '../models/models.dart';
import '../split/split_store.dart';
import '../state/finance_store.dart';

/// Everything that goes into a backup, as JSON bytes (expenses, plans,
/// settings and split bills). Ask Penny's chat is not included (it is never
/// stored).
List<int> buildSnapshot(FinanceStore s, {SplitStore? split}) => utf8.encode(jsonEncode({
      'v': 1,
      'expenses': [for (final e in s.expenses) e.toJson()],
      'categories': [for (final c in s.categories) c.toJson()],
      'paymentModes': [for (final m in s.paymentModes) m.toJson()],
      'yearPlans': [for (final p in s.yearPlans) p.toJson()],
      'settings': s.settings.toJson(),
      'split': ?split?.toJson(),
    }));

class SnapshotData {
  const SnapshotData(this.expenses, this.categories, this.modes, this.plans, this.settings, [this.split]);
  final List<Expense> expenses;
  final List<SpendCategory> categories;
  final List<PaymentMode> modes;
  final List<YearPlan> plans;
  final AppSettings settings;
  final Map<String, dynamic>? split;

  String get summary {
    if (expenses.isEmpty) return 'No expenses';
    final dates = expenses.map((e) => e.date).toList()..sort();
    String m(DateTime d) => '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}';
    return '${expenses.length} ${expenses.length == 1 ? 'expense' : 'expenses'} · ${m(dates.first)} – ${m(dates.last)}';
  }
}

/// Parses a decrypted snapshot. Damaged records are skipped.
SnapshotData parseSnapshot(List<int> bytes) {
  final j = jsonDecode(utf8.decode(bytes));
  if (j is! Map || j['v'] != 1) throw const FormatException('Unknown backup contents.');
  List<T> list<T>(String k, T Function(Map<String, dynamic>) f) =>
      j[k] is List ? parseAll((j[k] as List).whereType<Map>().map((m) => m.cast<String, dynamic>()), f) : <T>[];
  return SnapshotData(
    list('expenses', Expense.fromJson),
    list('categories', SpendCategory.fromJson),
    list('paymentModes', PaymentMode.fromJson),
    list('yearPlans', YearPlan.fromJson),
    AppSettings.fromJson(j['settings'] is Map ? (j['settings'] as Map).cast<String, dynamic>() : null),
    j['split'] is Map ? (j['split'] as Map).cast<String, dynamic>() : null,
  );
}

/// Replaces everything in [store] with the snapshot.
Future<void> restoreSnapshot(FinanceStore store, SnapshotData d, {SplitStore? split}) async {
  if (split != null) await split.restore(d.split);
  final repo = store.repo;
  for (final c in [...store.categories]) {
    if (!d.categories.any((x) => x.id == c.id)) await repo.deleteCategory(c.id);
  }
  for (final c in d.categories) {
    await repo.upsertCategory(c);
  }
  for (final m in [...store.paymentModes]) {
    if (!d.modes.any((x) => x.id == m.id)) await repo.deletePaymentMode(m.id);
  }
  for (final m in d.modes) {
    await repo.upsertPaymentMode(m);
  }
  for (final p in [...store.yearPlans]) {
    if (!d.plans.any((x) => x.year == p.year)) await repo.deleteYearPlan(p.year);
  }
  for (final p in d.plans) {
    await repo.upsertYearPlan(p);
  }
  await repo.deleteAllExpenses();
  await repo.addExpenses(d.expenses);
  await store.saveSettings(d.settings.isValid ? d.settings.copyWith(onboarded: true) : const AppSettings(onboarded: true));
}
