import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'repository.dart';

/// Stores everything on the device as JSON in SharedPreferences.
/// Used for "Continue without account" and whenever Firebase isn't configured.
class LocalRepository implements FinanceRepository {
  LocalRepository(this._prefs, {String namespace = 'guest'}) : _ns = 'mt.$namespace.';

  final SharedPreferences _prefs;
  final String _ns;

  final _expenses = StreamController<List<Expense>>.broadcast();
  final _categories = StreamController<List<SpendCategory>>.broadcast();
  final _modes = StreamController<List<PaymentMode>>.broadcast();
  final _plans = StreamController<List<YearPlan>>.broadcast();
  final _settings = StreamController<AppSettings>.broadcast();

  List<Map<String, dynamic>> _readList(String key) {
    final raw = _prefs.getString('$_ns$key');
    if (raw == null) return [];
    return (jsonDecode(raw) as List).cast<Map>().map((m) => m.cast<String, dynamic>()).toList();
  }

  Future<void> _writeList(String key, List<Map<String, dynamic>> list) =>
      _prefs.setString('$_ns$key', jsonEncode(list));

  List<Expense> get _allExpenses => _readList('expenses').map(Expense.fromJson).toList();
  List<SpendCategory> get _allCategories => _readList('categories').map(SpendCategory.fromJson).toList();
  List<PaymentMode> get _allModes => _readList('paymentModes').map(PaymentMode.fromJson).toList();
  List<YearPlan> get _allPlans => _readList('yearPlans').map(YearPlan.fromJson).toList();
  AppSettings get _currentSettings {
    final raw = _prefs.getString('${_ns}settings');
    return AppSettings.fromJson(raw == null ? null : (jsonDecode(raw) as Map).cast<String, dynamic>());
  }

  Stream<T> _withInitial<T>(StreamController<T> c, T Function() initial) async* {
    yield initial();
    yield* c.stream;
  }

  @override
  Stream<List<Expense>> watchExpenses() => _withInitial(_expenses, () => _allExpenses);
  @override
  Stream<List<SpendCategory>> watchCategories() => _withInitial(_categories, () => _allCategories);
  @override
  Stream<List<PaymentMode>> watchPaymentModes() => _withInitial(_modes, () => _allModes);
  @override
  Stream<List<YearPlan>> watchYearPlans() => _withInitial(_plans, () => _allPlans);
  @override
  Stream<AppSettings> watchSettings() => _withInitial(_settings, () => _currentSettings);

  Future<void> _saveExpenses(List<Expense> list) async {
    await _writeList('expenses', list.map((e) => e.toJson()).toList());
    _expenses.add(list);
  }

  @override
  Future<void> upsertExpense(Expense e) async {
    final list = _allExpenses..removeWhere((x) => x.id == e.id);
    await _saveExpenses(list..add(e));
  }

  @override
  Future<void> deleteExpense(String id) async => _saveExpenses(_allExpenses..removeWhere((x) => x.id == id));

  @override
  Future<void> addExpenses(List<Expense> items) async => _saveExpenses(_allExpenses..addAll(items));

  @override
  Future<void> deleteAllExpenses() => _saveExpenses([]);

  @override
  Future<void> upsertCategory(SpendCategory c) async {
    final list = _allCategories..removeWhere((x) => x.id == c.id);
    list.add(c);
    await _writeList('categories', list.map((e) => e.toJson()).toList());
    _categories.add(list);
  }

  @override
  Future<void> deleteCategory(String id) async {
    final list = _allCategories..removeWhere((x) => x.id == id);
    await _writeList('categories', list.map((e) => e.toJson()).toList());
    _categories.add(list);
  }

  @override
  Future<void> upsertPaymentMode(PaymentMode m) async {
    final list = _allModes..removeWhere((x) => x.id == m.id);
    list.add(m);
    await _writeList('paymentModes', list.map((e) => e.toJson()).toList());
    _modes.add(list);
  }

  @override
  Future<void> deletePaymentMode(String id) async {
    final list = _allModes..removeWhere((x) => x.id == id);
    await _writeList('paymentModes', list.map((e) => e.toJson()).toList());
    _modes.add(list);
  }

  @override
  Future<void> upsertYearPlan(YearPlan p) async {
    final list = _allPlans..removeWhere((x) => x.year == p.year);
    list.add(p);
    await _writeList('yearPlans', list.map((e) => e.toJson()).toList());
    _plans.add(list);
  }

  @override
  Future<void> deleteYearPlan(int year) async {
    final list = _allPlans..removeWhere((x) => x.year == year);
    await _writeList('yearPlans', list.map((e) => e.toJson()).toList());
    _plans.add(list);
  }

  @override
  Future<void> saveSettings(AppSettings s) async {
    await _prefs.setString('${_ns}settings', jsonEncode(s.toJson()));
    _settings.add(s);
  }

  @override
  Future<bool> isFresh() async => _prefs.getString('${_ns}categories') == null;

  @override
  void dispose() {
    _expenses.close();
    _categories.close();
    _modes.close();
    _plans.close();
    _settings.close();
  }
}
