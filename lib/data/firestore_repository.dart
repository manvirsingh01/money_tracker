import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/models.dart';
import 'repository.dart';

/// Cloud storage, one tree per signed-in Google account:
///
///   users/{uid}                      { settings: {...} }
///   users/{uid}/expenses/{id}
///   users/{uid}/categories/{id}
///   users/{uid}/paymentModes/{id}
///   users/{uid}/yearPlans/{year}
///
/// Firestore keeps an offline cache, so the app keeps working without network
/// and syncs when the connection returns.
class FirestoreRepository with BadRecordCounter implements FinanceRepository {
  FirestoreRepository(this.uid, {FirebaseFirestore? db}) : _db = db ?? FirebaseFirestore.instance;

  final String uid;
  final FirebaseFirestore _db;

  DocumentReference<Map<String, dynamic>> get _user => _db.collection('users').doc(uid);
  CollectionReference<Map<String, dynamic>> _col(String name) => _user.collection(name);

  Stream<List<T>> _watch<T>(String name, T Function(Map<String, dynamic>) f) =>
      _col(name).snapshots().map((s) => parseAll(s.docs.map((d) => d.data()), f, onBad: countBad));

  @override
  Stream<List<Expense>> watchExpenses() => _watch('expenses', Expense.fromJson);
  @override
  Stream<List<SpendCategory>> watchCategories() => _watch('categories', SpendCategory.fromJson);
  @override
  Stream<List<PaymentMode>> watchPaymentModes() => _watch('paymentModes', PaymentMode.fromJson);
  @override
  Stream<List<YearPlan>> watchYearPlans() => _watch('yearPlans', YearPlan.fromJson);
  @override
  Stream<AppSettings> watchSettings() => _user
      .snapshots()
      .map((d) {
        final raw = d.data()?['settings'];
        try {
          return AppSettings.fromJson(raw is Map ? raw.cast<String, dynamic>() : null);
        } catch (_) {
          countBad();
          return const AppSettings();
        }
      });

  @override
  Future<void> upsertExpense(Expense e) => _col('expenses').doc(_safeId(e.id)).set(e.toJson());
  @override
  Future<void> deleteExpense(String id) => _col('expenses').doc(_safeId(id)).delete();

  @override
  Future<void> addExpenses(List<Expense> items) async {
    // Firestore batches are limited to 500 writes.
    for (var i = 0; i < items.length; i += 400) {
      final batch = _db.batch();
      for (final e in items.skip(i).take(400)) {
        batch.set(_col('expenses').doc(_safeId(e.id)), e.toJson());
      }
      await batch.commit();
    }
  }

  @override
  Future<void> deleteAllExpenses() async {
    final snap = await _col('expenses').get();
    for (var i = 0; i < snap.docs.length; i += 400) {
      final batch = _db.batch();
      for (final d in snap.docs.skip(i).take(400)) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }
  }

  @override
  Future<void> upsertCategory(SpendCategory c) => _col('categories').doc(_safeId(c.id)).set(c.toJson());
  @override
  Future<void> deleteCategory(String id) => _col('categories').doc(_safeId(id)).delete();

  @override
  Future<void> upsertPaymentMode(PaymentMode m) => _col('paymentModes').doc(_safeId(m.id)).set(m.toJson());
  @override
  Future<void> deletePaymentMode(String id) => _col('paymentModes').doc(_safeId(id)).delete();

  @override
  Future<void> upsertYearPlan(YearPlan p) => _col('yearPlans').doc('${p.year}').set(p.toJson());
  @override
  Future<void> deleteYearPlan(int year) => _col('yearPlans').doc('$year').delete();

  @override
  Future<void> saveSettings(AppSettings s) => _user.set({'settings': s.toJson()}, SetOptions(merge: true));

  /// Document ids come from the app (`newId`), but never let one contain a
  /// path separator and escape the user's own tree.
  static String _safeId(String id) {
    if (id.isEmpty || id.contains('/') || id == '.' || id == '..' || id.length > 128) {
      throw ArgumentError.value(id, 'id', 'not a valid document id');
    }
    return id;
  }

  @override
  Future<bool> isFresh() async {
    final snap = await _col('categories').limit(1).get();
    return snap.docs.isEmpty;
  }

  @override
  void dispose() {}
}
