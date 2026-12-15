import 'split_math.dart';
import 'split_models.dart';

/// Net position of each person: positive = should get money back,
/// negative = should pay. Always sums to zero.
Map<String, int> nets(Iterable<Bill> bills, Iterable<Settlement> settlements) {
  final n = <String, int>{};
  void add(String id, int v) => n[id] = (n[id] ?? 0) + v;
  for (final b in bills) {
    if (b.deleted) continue;
    b.payers.forEach(add);
    b.owed.forEach((id, v) => add(id, -v));
  }
  for (final s in settlements) {
    add(s.from, s.paise);
    add(s.to, -s.paise);
  }
  n.removeWhere((_, v) => v == 0);
  return n;
}

/// Who owes whom without simplifying: each bill's debtors owe its payers
/// (in proportion to what each payer covered beyond their own share),
/// netted per pair, minus settlements between the two.
List<Transfer> pairwise(Iterable<Bill> bills, Iterable<Settlement> settlements) {
  final debt = <(String, String), int>{}; // (from, to) → paise
  void owe(String from, String to, int p) {
    if (from == to || p == 0) return;
    debt[(from, to)] = (debt[(from, to)] ?? 0) + p;
  }

  for (final b in bills) {
    if (b.deleted) continue;
    final net = nets([b], const []);
    final creditors = {for (final e in net.entries) if (e.value > 0) e.key: e.value};
    if (creditors.isEmpty) continue;
    for (final e in net.entries) {
      if (e.value >= 0) continue;
      distribute(-e.value, creditors).forEach((to, p) => owe(e.key, to, p));
    }
  }
  for (final s in settlements) {
    owe(s.to, s.from, s.paise); // paying reduces the debt
  }
  final out = <Transfer>[];
  final seen = <(String, String)>{};
  for (final k in debt.keys) {
    final (a, b) = k;
    if (seen.contains((b, a)) || seen.contains(k)) continue;
    seen.add(k);
    final d = (debt[(a, b)] ?? 0) - (debt[(b, a)] ?? 0);
    if (d > 0) out.add(Transfer(a, b, d));
    if (d < 0) out.add(Transfer(b, a, -d));
  }
  return out;
}

/// Minimum transfers: match the largest debtor with the largest creditor
/// until everyone is even. At most n−1 payments; nobody both pays and
/// receives.
List<Transfer> simplifyDebts(Map<String, int> nets) {
  final cred = [for (final e in nets.entries) if (e.value > 0) [e.key, e.value]];
  final debt = [for (final e in nets.entries) if (e.value < 0) [e.key, -e.value]];
  int cmp(List a, List b) {
    final c = (b[1] as int).compareTo(a[1] as int);
    return c != 0 ? c : (a[0] as String).compareTo(b[0] as String);
  }

  final out = <Transfer>[];
  while (cred.isNotEmpty && debt.isNotEmpty) {
    cred.sort(cmp);
    debt.sort(cmp);
    final c = cred.first, d = debt.first;
    final x = (c[1] as int) < (d[1] as int) ? c[1] as int : d[1] as int;
    out.add(Transfer(d[0] as String, c[0] as String, x));
    c[1] = (c[1] as int) - x;
    d[1] = (d[1] as int) - x;
    if (c[1] == 0) cred.removeAt(0);
    if (d[1] == 0) debt.removeAt(0);
  }
  return out;
}

/// Outstanding payments for one bucket (a group, or bills without one).
List<Transfer> transfersFor(Iterable<Bill> bills, Iterable<Settlement> settlements, {required bool simplify}) =>
    simplify ? simplifyDebts(nets(bills, settlements)) : pairwise(bills, settlements);

/// What each friend owes me (positive) or I owe them (negative), across
/// every group and loose bill, from the outstanding transfers.
Map<String, int> myBalances(Iterable<List<Transfer>> buckets) {
  final out = <String, int>{};
  for (final ts in buckets) {
    for (final t in ts) {
      if (t.to == kMe) out[t.from] = (out[t.from] ?? 0) + t.paise;
      if (t.from == kMe) out[t.to] = (out[t.to] ?? 0) - t.paise;
    }
  }
  out.removeWhere((_, v) => v == 0);
  return out;
}

/// Bill roulette: picks who pays this round, leaning towards people who
/// have paid less so far (fair over time). [rand] is 0 ≤ x < 1.
String roulette(List<String> members, Map<String, int> paidSoFar, double rand) {
  if (members.isEmpty) throw const SplitError('No one to pick.');
  final most = members.map((m) => paidSoFar[m] ?? 0).fold<int>(0, (a, b) => a > b ? a : b);
  final w = [for (final m in members) 1 + (most - (paidSoFar[m] ?? 0)) / (most == 0 ? 1 : most)];
  final sum = w.fold<double>(0, (a, b) => a + b);
  var x = rand * sum;
  for (var i = 0; i < members.length; i++) {
    x -= w[i];
    if (x < 0) return members[i];
  }
  return members.last;
}
