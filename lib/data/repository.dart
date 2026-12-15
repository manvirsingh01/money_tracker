import 'dart:async';

import '../models/models.dart';

/// Storage abstraction. Two implementations:
///  * [LocalRepository]    - on-device storage (guest mode / no Firebase yet)
///  * [FirestoreRepository] - per-user cloud storage, synced across devices
abstract class FinanceRepository {
  Stream<List<Expense>> watchExpenses();
  Stream<List<SpendCategory>> watchCategories();
  Stream<List<PaymentMode>> watchPaymentModes();
  Stream<List<YearPlan>> watchYearPlans();
  Stream<AppSettings> watchSettings();

  Future<void> upsertExpense(Expense e);
  Future<void> deleteExpense(String id);
  Future<void> addExpenses(List<Expense> items);
  Future<void> deleteAllExpenses();

  Future<void> upsertCategory(SpendCategory c);
  Future<void> deleteCategory(String id);

  Future<void> upsertPaymentMode(PaymentMode m);
  Future<void> deletePaymentMode(String id);

  Future<void> upsertYearPlan(YearPlan p);
  Future<void> deleteYearPlan(int year);

  Future<void> saveSettings(AppSettings s);

  /// True when nothing was ever stored for this user (first launch).
  Future<bool> isFresh();

  void dispose() {}
}

/// Turns stored maps into models, skipping any record that can't be read
/// (wrong types, no id, bad date) instead of failing the whole list, so one
/// damaged record never stops the app from loading (security audit #3).
/// [onBad] is called once per skipped record.
List<T> parseAll<T>(Iterable<Object?> raw, T Function(Map<String, dynamic>) fromJson, {void Function()? onBad}) {
  final out = <T>[];
  for (final r in raw) {
    try {
      if (r is! Map) throw const BadRecord('not an object');
      out.add(fromJson(r.cast<String, dynamic>()));
    } catch (_) {
      onBad?.call();
    }
  }
  return out;
}

/// Counts records skipped while loading, so the app can tell the user.
mixin BadRecordCounter {
  int badRecords = 0;
  void countBad() => badRecords++;
}
