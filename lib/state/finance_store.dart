import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/repository.dart';
import '../data/seed.dart';
import '../logic/analytics.dart';
import '../logic/validation.dart';
import '../models/models.dart';

/// App-wide state for the signed-in user. Listens to the repository streams
/// and exposes sorted lists plus helpers for every CRUD operation.
class FinanceStore extends ChangeNotifier {
  FinanceStore(this.repo) {
    _start();
  }

  final FinanceRepository repo;
  final _subs = <StreamSubscription<dynamic>>[];

  List<Expense> expenses = [];
  List<SpendCategory> categories = [];
  List<PaymentMode> paymentModes = [];
  List<YearPlan> yearPlans = [];
  AppSettings settings = const AppSettings();

  final _loaded = <String>{};
  bool get ready => _loaded.length >= 5;
  Object? error;

  /// Records that couldn't be read and were skipped while loading.
  int get skippedRecords => repo is BadRecordCounter ? (repo as BadRecordCounter).badRecords : 0;

  /// True if loading hasn't finished after [loadTimeout] (security audit #4):
  /// the UI then offers Retry instead of an endless spinner.
  bool timedOut = false;
  static const loadTimeout = Duration(seconds: 20);
  Timer? _watchdog;
  bool _disposed = false;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _mark(String k) {
    _loaded.add(k);
    if (ready) _watchdog?.cancel();
    _notify();
  }

  /// Drops the current listeners and loads everything again.
  void retry() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _loaded.clear();
    error = null;
    timedOut = false;
    _notify();
    _start();
  }

  Future<void> _start() async {
    _watchdog?.cancel();
    _watchdog = Timer(loadTimeout, () {
      if (!ready) {
        timedOut = true;
        _notify();
      }
    });
    try {
      if (await repo.isFresh()) await seedDefaults(repo);
    } catch (e) {
      error = e;
    }
    if (_disposed) return;
    void mark(String k) => _mark(k);

    _subs.add(repo.watchExpenses().listen((v) {
      expenses = [...v]..sort((a, b) {
          final c = b.date.compareTo(a.date);
          return c != 0 ? c : (b.createdAt ?? b.date).compareTo(a.createdAt ?? a.date);
        });
      mark('e');
    }, onError: _onErrorFor('e')));
    _subs.add(repo.watchCategories().listen((v) {
      categories = [...v]..sort((a, b) => a.order.compareTo(b.order));
      mark('c');
    }, onError: _onErrorFor('c')));
    _subs.add(repo.watchPaymentModes().listen((v) {
      paymentModes = [...v]..sort((a, b) => a.order.compareTo(b.order));
      mark('p');
    }, onError: _onErrorFor('p')));
    _subs.add(repo.watchYearPlans().listen((v) {
      yearPlans = [...v]..sort((a, b) => a.year.compareTo(b.year));
      mark('y');
    }, onError: _onErrorFor('y')));
    _subs.add(repo.watchSettings().listen((v) {
      settings = v;
      mark('s');
    }, onError: _onErrorFor('s')));
  }

  /// A stream failed: remember the error and count that stream as loaded
  /// (with whatever data it had), so the app opens instead of spinning
  /// forever (security audit #3, #4).
  void Function(Object) _onErrorFor(String k) => (Object e) {
        error = e;
        _mark(k);
      };

  // -------------------------------------------------------------- lookups
  SpendCategory? category(String id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  PaymentMode? paymentMode(String id) {
    for (final m in paymentModes) {
      if (m.id == id) return m;
    }
    return null;
  }

  List<YearBudget> get yearBudgets => resolveYearBudgets(yearPlans, settings);

  MonthSummary summary(DateTime month) => summarizeMonth(
        month: month,
        expenses: expenses,
        categories: categories,
        plans: yearPlans,
        settings: settings,
      );

  /// Distinct descriptions, most-used first, for autocomplete.
  List<String> get descriptionSuggestions {
    final counts = <String, int>{};
    for (final e in expenses) {
      counts[e.description] = (counts[e.description] ?? 0) + 1;
    }
    return counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  }

  /// Most recent expense with this description (to pre-fill the form).
  Expense? lastWithDescription(String d) {
    for (final e in expenses) {
      if (e.description.toLowerCase() == d.toLowerCase()) return e;
    }
    return null;
  }

  // ---------------------------------------------------------------- CRUD
  Future<void> saveExpense(Expense e) {
    if (!e.amount.isFinite || e.amount < 0 || e.amount > kMaxAmount) throw ArgumentError('Invalid amount');
    return repo.upsertExpense(e);
  }
  Future<void> deleteExpense(Expense e) => repo.deleteExpense(e.id);
  Future<void> restoreExpense(Expense e) => repo.upsertExpense(e);
  Future<void> deleteAllExpenses() => repo.deleteAllExpenses();
  Future<void> addExpenses(List<Expense> items) =>
      repo.addExpenses([for (final e in items) if (e.amount.isFinite && e.amount >= 0 && e.amount <= kMaxAmount) e]);
  Future<int> importSample() => importTemplateSample(repo, categories, paymentModes);

  Future<void> saveCategory(SpendCategory c) => repo.upsertCategory(c);
  int usageOfCategory(String id) => expenses.where((e) => e.categoryId == id).length;
  Future<void> deleteCategory(SpendCategory c) => repo.deleteCategory(c.id);

  Future<void> savePaymentMode(PaymentMode m) => repo.upsertPaymentMode(m);
  int usageOfPaymentMode(String id) => expenses.where((e) => e.paymentModeId == id).length;
  Future<void> deletePaymentMode(PaymentMode m) => repo.deletePaymentMode(m.id);

  Future<void> saveYearPlan(YearPlan p) {
    final sal = p.salary;
    if (sal != null && (!sal.isFinite || sal < 0 || sal > kMaxAmount)) {
      throw ArgumentError('Invalid salary');
    }
    return repo.upsertYearPlan(p);
  }
  Future<void> deleteYearPlan(int year) => repo.deleteYearPlan(year);

  /// Validates, saves to storage, and only then updates the screen, so the
  /// UI never shows a value that wasn't stored (security audit #2). Throws
  /// [ArgumentError] for invalid settings; storage errors are rethrown.
  Future<void> saveSettings(AppSettings s) async {
    if (!s.isValid) throw ArgumentError('Invalid settings');
    await repo.saveSettings(s);
    settings = s;
    _notify();
  }

  /// Moves every expense of [from] to [to] (used before deleting a category).
  Future<void> reassignCategory(String from, SpendCategory to) async {
    for (final e in expenses.where((e) => e.categoryId == from).toList()) {
      await repo.upsertExpense(e.copyWith(categoryId: to.id, type: to.type));
    }
  }

  Future<void> reassignPaymentMode(String from, String to) async {
    for (final e in expenses.where((e) => e.paymentModeId == from).toList()) {
      await repo.upsertExpense(e.copyWith(paymentModeId: to));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _watchdog?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    repo.dispose();
    super.dispose();
  }
}
