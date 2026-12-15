import 'split_models.dart';

/// Split maths: deterministic and paise-exact. Shares always add up to the
/// bill total. Leftover paise go to the largest fractional parts, ties to
/// the earlier person in the list (largest remainder method).

class SplitError implements Exception {
  const SplitError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Splits [amount] paise (may be negative) by [weights], exactly.
Map<String, int> distribute(int amount, Map<String, int> weights) {
  final ids = [for (final e in weights.entries) if (e.value > 0) e.key];
  if (ids.isEmpty) {
    if (amount == 0) return {};
    throw const SplitError('Pick at least one person.');
  }
  if (amount < 0) return distribute(-amount, weights).map((k, v) => MapEntry(k, -v));
  final total = ids.fold<int>(0, (s, id) => s + weights[id]!);
  final out = <String, int>{};
  final rema = <String, int>{};
  var given = 0;
  for (final id in ids) {
    final num = amount * weights[id]!;
    out[id] = num ~/ total;
    rema[id] = num % total;
    given += out[id]!;
  }
  var left = amount - given; // < ids.length
  final order = [...ids]..sort((a, b) {
      final c = rema[b]!.compareTo(rema[a]!);
      return c != 0 ? c : ids.indexOf(a).compareTo(ids.indexOf(b));
    });
  for (final id in order) {
    if (left == 0) break;
    out[id] = out[id]! + 1;
    left--;
  }
  return out;
}

Map<String, int> _equal(Iterable<String> ids) => {for (final id in ids) id: 1};

/// Breakdown of one person's share on an itemized bill.
class ShareParts {
  const ShareParts(this.items, this.extras);
  final int items, extras;
}

class SplitResult {
  const SplitResult(this.total, this.owed, this.parts);
  final int total;
  final Map<String, int> owed;
  final Map<String, ShareParts> parts; // only for itemized bills
}

/// Works out every person's share of [b]. Throws [SplitError] with a
/// friendly message when the inputs don't add up.
SplitResult computeSplit(Bill b) {
  final who = [...{...b.participants}];
  final v = b.values;
  if (b.method != SplitMethod.items && who.isEmpty) throw const SplitError('Pick who shares this bill.');
  final total = b.method == SplitMethod.items ? b.items.fold<int>(0, (s, i) => s + i.linePaise) + b.extrasPaise : b.totalPaise;
  if (total <= 0) throw const SplitError('Enter an amount.');
  if (total > kMaxBillPaise) throw const SplitError('That amount is too large.');

  Map<String, int> owed;
  var parts = <String, ShareParts>{};
  switch (b.method) {
    case SplitMethod.equal:
      owed = distribute(total, _equal(who));
    case SplitMethod.shares:
      final w = {for (final id in who) id: (v[id] ?? 1).clamp(0, 10000)};
      if (w.values.every((x) => x == 0)) throw const SplitError('Give at least one person a share.');
      owed = distribute(total, w);
    case SplitMethod.percent:
      final sum = who.fold<int>(0, (s, id) => s + (v[id] ?? 0));
      if (who.any((id) => (v[id] ?? 0) < 0)) throw const SplitError('Percentages can\'t be negative.');
      if (sum != 10000) throw SplitError('Percentages add up to ${_pct(sum)}%, not 100%.');
      owed = distribute(total, {for (final id in who) id: v[id] ?? 0});
    case SplitMethod.exact:
      final sum = who.fold<int>(0, (s, id) => s + (v[id] ?? 0));
      if (who.any((id) => (v[id] ?? 0) < 0)) throw const SplitError('Amounts can\'t be negative.');
      if (sum != total) throw SplitError(sum < total ? '${_rs(total - sum)} still to assign.' : '${_rs(sum - total)} more than the bill.');
      owed = {for (final id in who) id: v[id] ?? 0};
    case SplitMethod.adjust:
      final adj = {for (final id in who) id: v[id] ?? 0};
      final rest = total - adj.values.fold<int>(0, (s, x) => s + x);
      if (rest < 0) throw const SplitError('Adjustments are more than the bill.');
      final eq = distribute(rest, _equal(who));
      owed = {for (final id in who) id: eq[id]! + adj[id]!};
      if (owed.values.any((x) => x < 0)) throw const SplitError('Someone\'s share would be below zero.');
    case SplitMethod.items:
      if (b.items.isEmpty) throw const SplitError('Add at least one item.');
      final base = <String, int>{};
      for (final it in b.items) {
        if (it.linePaise < 0) throw SplitError('${it.name} has a negative price.');
        if (it.consumers.isEmpty) throw SplitError('Pick who had ${it.name}.');
        final w = {for (final id in it.consumers) id: (it.weights[id] ?? 1).clamp(0, 100)};
        distribute(it.linePaise, w).forEach((id, p) => base[id] = (base[id] ?? 0) + p);
      }
      final e = b.extrasPaise;
      final subtotal = base.values.fold<int>(0, (s, x) => s + x);
      final extra = e == 0
          ? <String, int>{}
          : b.extrasMode == ExtrasMode.equal || subtotal == 0
              ? distribute(e, _equal(base.keys))
              : distribute(e, base);
      owed = {for (final id in base.keys) id: base[id]! + (extra[id] ?? 0)};
      if (owed.values.any((x) => x < 0)) throw const SplitError('The discount is more than someone\'s items.');
      parts = {for (final id in base.keys) id: ShareParts(base[id]!, extra[id] ?? 0)};
  }

  // Payers must cover the whole bill.
  if (b.payers.values.any((x) => x < 0)) throw const SplitError('Paid amounts can\'t be negative.');
  final paid = b.payers.values.fold<int>(0, (s, x) => s + x);
  if (paid != total) {
    throw SplitError(paid < total ? 'Paid amounts are ${_rs(total - paid)} short of the bill.' : 'Paid amounts are ${_rs(paid - total)} more than the bill.');
  }
  owed.removeWhere((_, x) => x == 0);
  assert(owed.values.fold<int>(0, (s, x) => s + x) == total);
  return SplitResult(total, owed, parts);
}

/// The bill with its shares filled in (and total, for itemized bills).
Bill settleShares(Bill b) {
  final r = computeSplit(b);
  return b.copyWith(owed: r.owed, totalPaise: r.total);
}

String _rs(int paise) {
  final r = paise ~/ 100, p = paise % 100;
  return '₹$r${p == 0 ? '' : '.${p.toString().padLeft(2, '0')}'}';
}

String _pct(int bp) => (bp / 100).toStringAsFixed(bp % 100 == 0 ? 0 : 2);
