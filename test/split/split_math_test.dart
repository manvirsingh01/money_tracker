import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/split/balances.dart';
import 'package:money_tracker/split/receipt_parser.dart';
import 'package:money_tracker/split/split_math.dart';
import 'package:money_tracker/split/split_models.dart';
import 'package:money_tracker/split/upi.dart';

Bill bill({
  int total = 0,
  Map<String, int> payers = const {kMe: 0},
  List<String> who = const [kMe, 'r', 'p'],
  SplitMethod method = SplitMethod.equal,
  Map<String, int> values = const {},
  List<BillItem> items = const [],
  int tax = 0,
  int service = 0,
  int tip = 0,
  int discount = 0,
  ExtrasMode mode = ExtrasMode.proportional,
}) =>
    Bill(
      id: 'b',
      title: 't',
      date: DateTime(2026, 12, 14),
      totalPaise: total,
      categoryId: 'c',
      payers: payers[kMe] == 0 && payers.length == 1 ? {kMe: total} : payers,
      participants: who,
      method: method,
      values: values,
      items: items,
      taxPaise: tax,
      servicePaise: service,
      tipPaise: tip,
      discountPaise: discount,
      extrasMode: mode,
    );

int sum(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

void main() {
  test('₹1,000 three ways is 33,334 + 33,333 + 33,333 paise', () {
    final r = computeSplit(bill(total: 100000));
    expect(r.owed, {kMe: 33334, 'r': 33333, 'p': 33333});
  });

  test('itemized bill with 5% GST and 10% service, pro-rated, sums exactly', () {
    final items = [
      const BillItem(id: '1', name: 'Pizza', linePaise: 45000, consumers: [kMe, 'r']),
      const BillItem(id: '2', name: 'Beer', linePaise: 36000, consumers: ['r', 'p'], weights: {'r': 2, 'p': 1}),
      const BillItem(id: '3', name: 'Starter', linePaise: 23900, consumers: [kMe, 'r', 'p']),
    ];
    final sub = 45000 + 36000 + 23900;
    final tax = (sub * 0.05).round(), service = (sub * 0.10).round();
    final b = bill(method: SplitMethod.items, items: items, tax: tax, service: service, payers: {kMe: sub + tax + service});
    final r = computeSplit(b);
    expect(r.total, sub + tax + service);
    expect(sum(r.owed), r.total);
    // p had a third of the beer and a third of the starter; extras follow.
    expect(r.parts['p']!.items, 12000 + 7966); // leftover paise go to me and r first
    expect(r.parts.values.fold<int>(0, (s, p) => s + p.extras), tax + service);
  });

  test('equal extras and discounts also stay exact', () {
    final items = [
      const BillItem(id: '1', name: 'A', linePaise: 1001, consumers: [kMe]),
      const BillItem(id: '2', name: 'B', linePaise: 2002, consumers: ['r', 'p']),
    ];
    final r = computeSplit(bill(method: SplitMethod.items, items: items, tip: 100, discount: 301, mode: ExtrasMode.equal, payers: {kMe: 2802}));
    expect(sum(r.owed), 2802);
  });

  test('multiple payers', () {
    final b = bill(total: 300000, payers: {kMe: 100000, 'r': 200000});
    final r = computeSplit(b);
    final n = nets([b.copyWith(owed: r.owed)], const []);
    expect(n, {'r': 100000, 'p': -100000});
    expect(sum(n), 0);
  });

  test('exact, percent, shares and adjust validate and sum', () {
    expect(() => computeSplit(bill(total: 1000, method: SplitMethod.exact, values: {kMe: 500, 'r': 400, 'p': 0})), throwsA(isA<SplitError>()));
    expect(computeSplit(bill(total: 1000, method: SplitMethod.exact, values: {kMe: 500, 'r': 400, 'p': 100})).owed['p'], 100);
    expect(() => computeSplit(bill(total: 1000, method: SplitMethod.percent, values: {kMe: 5000, 'r': 3000, 'p': 1000})), throwsA(isA<SplitError>()));
    expect(sum(computeSplit(bill(total: 99999, method: SplitMethod.percent, values: {kMe: 3333, 'r': 3333, 'p': 3334})).owed), 99999);
    expect(computeSplit(bill(total: 40000, method: SplitMethod.shares, values: {kMe: 2, 'r': 1, 'p': 1})).owed, {kMe: 20000, 'r': 10000, 'p': 10000});
    final adj = computeSplit(bill(total: 150000, method: SplitMethod.adjust, values: {'r': 20000})).owed;
    expect(adj, {kMe: 43334, 'r': 63333, 'p': 43333});
    expect(() => computeSplit(bill(total: 1000, payers: {kMe: 900})), throwsA(isA<SplitError>()));
  });

  test('random bills always split to the exact total', () {
    final rnd = Random(7);
    for (var k = 0; k < 500; k++) {
      final n = 1 + rnd.nextInt(8);
      final who = [for (var i = 0; i < n; i++) 'f$i'];
      final total = 1 + rnd.nextInt(10000000);
      final w = {for (final id in who) id: rnd.nextInt(5)};
      if (w.values.every((x) => x == 0)) w[who.first] = 1;
      final r = computeSplit(bill(total: total, who: who, method: SplitMethod.shares, values: w));
      expect(sum(r.owed), total);
    }
  });

  test('simplify debts: fewer transfers, same money, nobody pays and receives', () {
    final rnd = Random(3);
    for (var k = 0; k < 200; k++) {
      final people = [for (var i = 0; i < 6; i++) 'p$i'];
      final fixed = [
        for (var j = 0; j < 12; j++)
          (() {
            final total = 100 + rnd.nextInt(500000);
            final who = people.where((_) => rnd.nextBool()).toList();
            return settleShares(bill(total: total, who: who.isEmpty ? people : who, payers: {people[rnd.nextInt(6)]: total}));
          })(),
      ];
      final n = nets(fixed, const []);
      final t = simplifyDebts(n);
      expect(t.length, lessThanOrEqualTo(people.length - 1));
      final pos = n.values.where((v) => v > 0).fold<int>(0, (a, b) => a + b);
      expect(t.fold<int>(0, (s, x) => s + x.paise), pos);
      final payers = t.map((x) => x.from).toSet(), receivers = t.map((x) => x.to).toSet();
      expect(payers.intersection(receivers), isEmpty);
      // Paying the suggested transfers settles everyone.
      final after = nets(fixed, [for (final x in t) Settlement(id: '', from: x.from, to: x.to, paise: x.paise, method: SettleMethod.cash, at: DateTime(2026))]);
      expect(after, isEmpty);
      // Pairwise debts net to the same positions.
      final pw = pairwise(fixed, const []);
      final pn = <String, int>{};
      for (final x in pw) {
        pn[x.to] = (pn[x.to] ?? 0) + x.paise;
        pn[x.from] = (pn[x.from] ?? 0) - x.paise;
      }
      pn.removeWhere((_, v) => v == 0);
      expect(pn, n);
    }
  });

  test('my balances and settlements', () {
    final b = settleShares(bill(total: 150000, payers: {kMe: 150000}));
    expect(myBalances([pairwise([b], const [])]), {'r': 50000, 'p': 50000});
    final s = Settlement(id: 's', from: 'r', to: kMe, paise: 20000, method: SettleMethod.upi, at: DateTime(2026));
    expect(myBalances([pairwise([b], [s])]), {'r': 30000, 'p': 50000});
    expect(myBalances([transfersFor([b], [s], simplify: true)]), {'r': 30000, 'p': 50000});
  });

  test('roulette favours people who paid less', () {
    final picks = <String, int>{};
    final rnd = Random(1);
    for (var i = 0; i < 3000; i++) {
      final p = roulette(['a', 'b', 'c'], {'a': 900, 'b': 0, 'c': 0}, rnd.nextDouble());
      picks[p] = (picks[p] ?? 0) + 1;
    }
    expect(picks['a']!, lessThan(picks['b']!));
  });

  test('UPI pay link follows the NPCI format', () {
    final u = Upi.payLink(vpa: 'me@okhdfc', name: 'Ria S', paise: 61200, note: 'Dinner at Toit · Penny', ref: 'PN1');
    expect(u.toString(), 'upi://pay?pa=me%40okhdfc&pn=Ria%20S&am=612.00&cu=INR&tn=Dinner%20at%20Toit%20%C2%B7%20Penny&tr=PN1');
    expect(u.queryParameters['pa'], 'me@okhdfc');
    expect(() => Upi.payLink(vpa: 'not a vpa', name: 'x', paise: 1), throwsArgumentError);
    expect(isValidUpi('rahul.s-1@ybl'), isTrue);
    expect(isValidUpi('rahul@1'), isFalse);
    expect(waNumber('+91 98765 43210'), '919876543210');
    expect(waNumber('98765 43210'), '919876543210');
  });

  test('receipt parser reads an Indian restaurant bill', () {
    const ocr = '''
THE CURRY HOUSE
GSTIN: 29ABCDE1234F1Z5
Bill No: 1234 Table: 7
Date: 14/12/26 21:40
Paneer Tikka 2 180.00 360.00
Butter Naan 4 50.00 200.00
Dal Makhani 1 240.00 240.00
Fresh Lime Soda 3 90.00 270.00
Sub Total 1,070.00
CGST @2.5% 26.75
SGST @2.5% 26.75
Service Charge 10% 107.00
Round Off -0.50
Grand Total 1,430.00
Paid by UPI 1,430.00
Thank you, visit again!
''';
    final r = parseReceipt(ocr);
    expect(r.merchant, 'THE CURRY HOUSE');
    expect(r.items.map((i) => i.name), ['Paneer Tikka', 'Butter Naan', 'Dal Makhani', 'Fresh Lime Soda']);
    expect(r.items.first.qty, 2);
    expect(r.itemsPaise, 107000);
    expect(r.servicePaise, 10700);
    expect(r.totalPaise, 143000);
    // 1070 + 53.50 + 107 - 0.50 = 1230 ≠ 1430: the mismatch is reported.
    expect(r.matches, isFalse);
    expect(r.mismatchPaise, 20000);
    expect(receiptGrounded(r, ocr), isTrue);
  });

  test('receipt parser: simple delivery screenshot with discount', () {
    const ocr = 'Swiggy\nVeg Biryani 249\n2 x Gulab Jamun 120\nItem Total 369\nDelivery fee 35\nDiscount -50\nTaxes 18.45\nTo Pay 372.45';
    final r = parseReceipt(ocr);
    expect(r.items.length, 2);
    expect(r.items[1].qty, 2);
    expect(r.discountPaise, 5000);
    expect(r.matches, isTrue, reason: 'mismatch ${r.mismatchPaise}');
  });
}
