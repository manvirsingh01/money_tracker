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
