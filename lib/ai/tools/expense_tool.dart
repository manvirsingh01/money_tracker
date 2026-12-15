import '../../import/categorizer.dart';
import '../../import/parsing.dart' show ImportedTxn;
import '../../models/models.dart';
import '../intent.dart';
import '../rule_engine.dart';

/// An expense Ask Penny understood, waiting for the user's Save tap.
class ExpenseDraft {
  ExpenseDraft({
    required this.amount,
    required this.description,
    required this.category,
    required this.mode,
    required this.date,
    this.categoryUnsure = false,
    this.modeUnsure = false,
    this.existing,
  });

  double amount;
  String description;
  SpendCategory category;
  PaymentMode mode;
  DateTime date;

  /// Guessed with little to go on: the card outlines these for a check.
  bool categoryUnsure;
  bool modeUnsure;

  /// Set when this draft edits an expense that was already saved.
  final Expense? existing;

  Expense toExpense(String newId) => Expense(
        id: existing?.id ?? newId,
        date: dateOnly(date),
        description: description.trim().isEmpty ? 'Expense' : description.trim(),
        categoryId: category.id,
        amount: amount,
        paymentModeId: mode.id,
        type: category.type,
        notes: existing?.notes ?? '',
        createdAt: existing?.createdAt ?? DateTime.now(),
        sourceRef: existing?.sourceRef,
      );
}

class ExpenseTool {
  ExpenseTool({required this.expenses, required this.categories, required this.modes, required this.today});

  final List<Expense> expenses;
  final List<SpendCategory> categories;
  final List<PaymentMode> modes;
  final DateTime today;

  /// Null only if the user has no categories or payment modes at all.
  ExpenseDraft? draft(AddExpenseIntent i, {String userText = ''}) {
    if (categories.isEmpty || modes.isEmpty) return null;
    final desc = _cap(i.description.trim().isEmpty ? RuleEngine.describe(userText) : i.description.trim());
    final cat = resolveCategory(desc, userText, i.category);
    final mode = resolveMode(desc, userText, i.paymentMode);
    return ExpenseDraft(
      amount: i.amount,
      description: desc.isEmpty ? 'Expense' : desc,
      category: cat.category,
      mode: mode.mode,
      date: RuleEngine.resolveDate(i.date ?? RuleEngine.dateWord(userText), today),
      categoryUnsure: !cat.sure,
      modeUnsure: !mode.sure,
    );
  }

  ({SpendCategory category, bool sure}) resolveCategory(String desc, String text, String? suggested) {
    // 1. The model's pick, if it names one of the user's categories.
    if (suggested != null) {
      final hit = categories.where((c) => c.name.toLowerCase() == suggested.toLowerCase()).firstOrNull;
      if (hit != null) return (category: hit, sure: true);
    }
    // 2. What this payee was filed under before, then known payees.
    final cz = Categorizer(categories: categories, paymentModes: modes, history: expenses);
    final guess = cz.categorize(ImportedTxn(date: today, amount: 1, merchant: desc, isDebit: true, raw: desc));
    if (guess.confident) return (category: guess.category, sure: true);
    // 3. Everyday words ("chai", "petrol", "gym").
    final name = RuleEngine.categoryIn('$desc $text', [for (final c in categories) c.name]);
    final byWord = name == null ? null : categories.where((c) => c.name == name).firstOrNull;
    if (byWord != null) return (category: byWord, sure: true);
    // 4. The user's most used category, flagged for a check.
    return (category: guess.category, sure: false);
  }

  ({PaymentMode mode, bool sure}) resolveMode(String desc, String text, String? suggested) {
    PaymentMode? byName(String? n) {
      if (n == null) return null;
      final l = n.toLowerCase();
      return modes.where((m) => m.name.toLowerCase() == l).firstOrNull ??
          modes.where((m) => m.name.toLowerCase().contains(l) || l.contains(m.name.toLowerCase())).firstOrNull;
    }

    final said = byName(suggested) ?? byName(RuleEngine.paymentModeWord(text));
    if (said != null) return (mode: said, sure: true);
    final last = expenses.where((e) => e.description.toLowerCase() == desc.toLowerCase()).firstOrNull;
    final lastMode = last == null ? null : modes.where((m) => m.id == last.paymentModeId).firstOrNull;
    if (lastMode != null) return (mode: lastMode, sure: true);
    final counts = <String, int>{};
    for (final e in expenses.take(200)) {
      counts[e.paymentModeId] = (counts[e.paymentModeId] ?? 0) + 1;
    }
    final top = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
        .map((e) => modes.where((m) => m.id == e.key).firstOrNull)
        .whereType<PaymentMode>()
        .firstOrNull;
    return (mode: top ?? modes.first, sure: false);
  }

  /// The expense the user most recently added (by when it was entered).
  Expense? lastAdded() {
    Expense? best;
    for (final e in expenses) {
      final at = e.createdAt ?? e.date;
      if (best == null || at.isAfter(best.createdAt ?? best.date)) best = e;
    }
    return best;
  }

  /// A draft that changes one field of [e].
  ExpenseDraft? editDraft(Expense e, EditLastIntent i) {
    final cat = categories.where((c) => c.id == e.categoryId).firstOrNull ?? categories.firstOrNull;
    final mode = modes.where((m) => m.id == e.paymentModeId).firstOrNull ?? modes.firstOrNull;
    if (cat == null || mode == null) return null;
    final d = ExpenseDraft(
      amount: e.amount,
      description: e.description,
      category: cat,
      mode: mode,
      date: e.date,
      existing: e,
    );
    switch (i.field) {
      case 'amount':
        final v = RuleEngine.amountIn(i.value);
        if (v != null) d.amount = v;
      case 'payment_mode':
        d.mode = resolveMode(e.description, i.value, i.value).mode;
      case 'category':
        final c = categories.where((c) => c.name.toLowerCase() == i.value.toLowerCase()).firstOrNull;
        if (c != null) d.category = c;
      case 'description':
        d.description = _cap(i.value);
      case 'date':
        d.date = RuleEngine.resolveDate(i.value, today);
    }
    return d;
  }

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
