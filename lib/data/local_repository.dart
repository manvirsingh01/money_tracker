import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'local_cipher.dart';
import 'repository.dart';

/// Stores everything on the device as JSON in SharedPreferences.
/// Used for "Continue without account" and whenever Firebase isn't configured.
///
/// With a [LocalCipher] every value is AES-GCM encrypted (security audit #6);
/// data written by older, unencrypted builds is read and re-encrypted.
/// Damaged records are skipped instead of crashing the app (audit #3).
class LocalRepository with BadRecordCounter implements FinanceRepository {
  LocalRepository(this._prefs, {String namespace = 'guest', LocalCipher? cipher})
      : _ns = 'mt.$namespace.',
        // ignore: prefer_initializing_formals
        _cipher = cipher;

  final SharedPreferences _prefs;
  final String _ns;
  final LocalCipher? _cipher;

  /// Every key this repository writes, for wiping guest data on sign-out.
  static const keys = ['expenses', 'categories', 'paymentModes', 'yearPlans', 'settings'];

  /// True if anything is stored under [namespace].
  static bool hasData(SharedPreferences prefs, String namespace) =>
      prefs.getKeys().any((k) => k.startsWith('mt.$namespace.'));

  /// Moves every value from one namespace to another (used when a guest
  /// signs in with Google: their data comes along). Values stay encrypted
  /// with the same device key. Does nothing if [to] already has data.
  static Future<bool> moveNamespace(SharedPreferences prefs, String from, String to) async {
    if (from == to || hasData(prefs, to)) return false;
    final keys = prefs.getKeys().where((k) => k.startsWith('mt.$from.')).toList();
    if (keys.isEmpty) return false;
    for (final k in keys) {
      final v = prefs.getString(k);
      if (v != null) await prefs.setString('mt.$to.${k.substring('mt.$from.'.length)}', v);
    }
    for (final k in keys) {
      await prefs.remove(k);
    }
    return true;
  }

  /// Removes all guest data from the device (security audit #9).
  static Future<void> wipe(SharedPreferences prefs, {String namespace = 'guest'}) async {
    for (final k in prefs.getKeys().where((k) => k.startsWith('mt.$namespace.')).toList()) {
      await prefs.remove(k);
    }
  }

  /// Reads and, if needed, decrypts one value. Returns null when missing or
  /// unreadable (tampered, or encrypted with a key this device doesn't have).
  String? _readRaw(String key) {
    final raw = _prefs.getString('$_ns$key');
    if (raw == null) return null;
    if (!LocalCipher.isEncrypted(raw)) {
      // Plain JSON from an older build: encrypt it in place.
      if (_cipher != null) _prefs.setString('$_ns$key', _cipher.encrypt(raw));
      return raw;
    }
    if (_cipher == null) {
      countBad();
      return null;
    }
    try {
      return _cipher.decrypt(raw);
    } catch (_) {
      countBad();
      return null;
    }
  }

  Future<void> _writeRaw(String key, String json) =>
      _prefs.setString('$_ns$key', _cipher == null ? json : _cipher.encrypt(json));

  final _expenses = StreamController<List<Expense>>.broadcast();
  final _categories = StreamController<List<SpendCategory>>.broadcast();
  final _modes = StreamController<List<PaymentMode>>.broadcast();
  final _plans = StreamController<List<YearPlan>>.broadcast();
  final _settings = StreamController<AppSettings>.broadcast();

  List<Object?> _readList(String key) {
    final raw = _readRaw(key);
    if (raw == null) return const [];
    try {
      final v = jsonDecode(raw);
      if (v is List) return v;
    } catch (_) {}
    countBad();
    return const [];
  }

  Future<void> _writeList(String key, List<Map<String, dynamic>> list) => _writeRaw(key, jsonEncode(list));

  List<Expense> get _allExpenses => parseAll(_readList('expenses'), Expense.fromJson, onBad: countBad);
  List<SpendCategory> get _allCategories => parseAll(_readList('categories'), SpendCategory.fromJson, onBad: countBad);
  List<PaymentMode> get _allModes => parseAll(_readList('paymentModes'), PaymentMode.fromJson, onBad: countBad);
  List<YearPlan> get _allPlans => parseAll(_readList('yearPlans'), YearPlan.fromJson, onBad: countBad);
  AppSettings get _currentSettings {
    final raw = _readRaw('settings');
    if (raw == null) return const AppSettings();
    try {
      final v = jsonDecode(raw);
      return AppSettings.fromJson(v is Map ? v.cast<String, dynamic>() : null);
    } catch (_) {
      countBad();
      return const AppSettings();
    }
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
    await _writeRaw('settings', jsonEncode(s.toJson()));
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
