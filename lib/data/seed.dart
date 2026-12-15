import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import 'repository.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

/// Defaults copied from the template's Setup tab.
final defaultCategories = <SpendCategory>[
  const SpendCategory(id: 'cat-life', name: 'Life Infrastructure', type: SpendType.need, color: 0xFF4F6BED, icon: 'home', order: 0),
  const SpendCategory(id: 'cat-future', name: 'Future Me', type: SpendType.saving, color: 0xFF1B9C6B, icon: 'savings', order: 1),
  const SpendCategory(id: 'cat-growth', name: 'Performance & Growth', type: SpendType.need, color: 0xFFE8862A, icon: 'fitness', order: 2),
  const SpendCategory(id: 'cat-rel', name: 'Relationships & Generosity', type: SpendType.want, color: 0xFFD6457A, icon: 'gift', order: 3),
  const SpendCategory(id: 'cat-life-enjoy', name: 'Lifestyle Enjoyment', type: SpendType.want, color: 0xFF8E4FD6, icon: 'celebration', order: 4),
];

final defaultPaymentModes = <PaymentMode>[
  const PaymentMode(id: 'pm-cc', name: 'Credit Card', color: 0xFFB3261E, icon: 'credit_card', order: 0),
  const PaymentMode(id: 'pm-dc', name: 'Debit Card', color: 0xFF0061A4, icon: 'card', order: 1),
  const PaymentMode(id: 'pm-upi', name: 'UPI', color: 0xFF5B3CC4, icon: 'qr', order: 2),
  const PaymentMode(id: 'pm-cash', name: 'Cash', color: 0xFF2E7D32, icon: 'cash', order: 3),
  const PaymentMode(id: 'pm-bank', name: 'Bank Transfer', color: 0xFF00696E, icon: 'bank', order: 4),
];

/// First launch: write the template's categories, payment modes and the
/// 2026 salary row (Setup!B2 = 50,000).
Future<void> seedDefaults(FinanceRepository repo) async {
  for (final c in defaultCategories) {
    await repo.upsertCategory(c);
  }
  for (final m in defaultPaymentModes) {
    await repo.upsertPaymentMode(m);
  }
  await repo.upsertYearPlan(YearPlan(year: DateTime.now().year, salary: 50000));
  await repo.saveSettings(const AppSettings());
}

/// Imports the 289 sample rows that ship in the template's Daily Expense
/// Tracker tab (bundled as assets/sample_transactions.json).
Future<int> importTemplateSample(
  FinanceRepository repo,
  List<SpendCategory> categories,
  List<PaymentMode> modes,
) async {
  final raw = jsonDecode(await rootBundle.loadString('assets/sample_transactions.json')) as List;
  String catId(String name) =>
      categories.firstWhere((c) => c.name == name, orElse: () => categories.first).id;
  String modeId(String name) => modes.firstWhere((m) => m.name == name, orElse: () => modes.first).id;
  final items = raw.cast<Map>().map((r) {
    return Expense(
      id: newId(),
      date: DateTime.parse(r['date'] as String),
      description: r['description'] as String? ?? '',
      categoryId: catId(r['category'] as String? ?? ''),
      amount: (r['amount'] as num).toDouble(),
      paymentModeId: modeId(r['paymentMode'] as String? ?? ''),
      type: SpendType.parse(r['type'] as String?),
      notes: r['notes'] as String? ?? '',
      createdAt: DateTime.now(),
    );
  }).toList();
  await repo.addExpenses(items);
  if (!(await _hasPlan(repo, 2026))) {
    await repo.upsertYearPlan(const YearPlan(year: 2026, salary: 50000));
  }
  return items.length;
}

Future<bool> _hasPlan(FinanceRepository repo, int year) async {
  final plans = await repo.watchYearPlans().first;
  return plans.any((p) => p.year == year && p.salary != null);
}
