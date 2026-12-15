import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/data/local_cipher.dart';
import 'package:money_tracker/data/local_repository.dart';
import 'package:money_tracker/secure/snapshot.dart';
import 'package:money_tracker/split/split_intents.dart';
import 'package:money_tracker/split/split_models.dart';
import 'package:money_tracker/split/split_store.dart';
import 'package:money_tracker/state/finance_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _wait(WidgetTester t, [int ms = 60]) => t.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

Future<(FinanceStore, SplitStore, SharedPreferences)> _stores(WidgetTester tester, {LocalCipher? cipher, String ns = 'u_t'}) async {
  final prefs = await SharedPreferences.getInstance();
  final fin = FinanceStore(LocalRepository(prefs, namespace: ns, cipher: cipher));
  await tester.runAsync(() async {
    while (!fin.ready) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  return (fin, SplitStore(prefs, namespace: ns, cipher: cipher, finance: fin), prefs);
}

void main() {
  bool known(String n) => const {'rahul', 'priya'}.contains(n.toLowerCase());

  test('Penny understands split requests', () {
    final s = parseSplit('I paid 1,500 for cab, split with Rahul and Priya', isFriend: known) as SplitBillIntent;
    expect(s.paise, 150000);
    expect(s.title, 'Cab');
    expect(s.people, ['Rahul', 'Priya']);
    expect(s.payer, isNull);

    final s2 = parseSplit('split 900 for pizza between me, aman & neha. aman paid', isFriend: known) as SplitBillIntent;
    expect(s2.people, ['aman', 'neha']);
    expect(s2.payer, 'aman');

    final g = parseSplit('split 2400 for dinner with flat 302', isFriend: known, groupNames: ['Flat 302']) as SplitBillIntent;
    expect(g.group, 'Flat 302');

    expect(parseSplit('make a group Goa Trip with Rahul, Priya and Aman', isFriend: known), isA<CreateGroupIntent>());
    final settle = parseSplit('I paid Priya 400 by UPI', isFriend: known) as SettleIntent;
    expect((settle.fromMe, settle.paise, settle.method), (true, 40000, SettleMethod.upi));
    final back = parseSplit('Rahul paid me back 300 cash', isFriend: known) as SettleIntent;
    expect((back.fromMe, back.paise, back.person), (false, 30000, 'Rahul'));
    expect((parseSplit('how much does Rahul owe me?', isFriend: known) as SplitQueryIntent).person, 'Rahul');
    expect(parseSplit('who owes me', isFriend: known), isA<SplitQueryIntent>());
    expect(parseSplit('who pays today?', isFriend: known), isA<RouletteIntent>());
    expect((parseSplit('ask Rahul for his share', isFriend: known) as RequestIntent).person, 'Rahul');
    // Ordinary expenses are not split requests.
    expect(parseSplit('I paid 500 for lunch', isFriend: known), isNull);
    expect(parseSplit('spent 120 on chai', isFriend: known), isNull);
  });

  testWidgets('my share becomes a budget expense; delete and undo keep it in step', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final (fin, sp, _) = await _stores(tester);
    final r = await tester.runAsync(() => sp.addFriend('Rahul'));
    final b = Bill(
      id: 'b1',
      title: 'Cab',
      date: DateTime(2026, 12, 14),
      totalPaise: 150000,
      categoryId: fin.categories.first.id,
      payers: {kMe: 150000},
      participants: [kMe, r!.id],
    );
    await tester.runAsync(() => sp.saveBill(b));
    await _wait(tester);
    final e = fin.expenses.singleWhere((x) => x.id == 'split_b1');
    expect(e.amount, 750); // my share, not what I paid
    expect(sp.balances[r.id], 75000);
    expect(sp.toGet, 75000);

    await tester.runAsync(() => sp.deleteBill('b1'));
    await _wait(tester);
    expect(fin.expenses.where((x) => x.id == 'split_b1'), isEmpty);
    expect(sp.balances, isEmpty);
    await tester.runAsync(() => sp.restoreBill('b1'));
    await _wait(tester);
    expect(fin.expenses.where((x) => x.id == 'split_b1').length, 1);

    // Getting paid back is not income and doesn't touch the budget.
    final before = fin.expenses.length;
    await tester.runAsync(() => sp.settle(from: r.id, to: kMe, paise: 75000, method: SettleMethod.upi));
    await _wait(tester);
    expect(sp.balances, isEmpty);
    expect(fin.expenses.length, before);
    expect(sp.events.map((e) => e.type), containsAll(['bill_added', 'bill_deleted', 'bill_restored', 'settled']));
    fin.dispose();
    sp.dispose();
  });

  testWidgets('split data is encrypted at rest and travels in the backup', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cipher = LocalCipher(Uint8List.fromList(List.generate(32, (i) => i)));
    final (fin, sp, prefs) = await _stores(tester, cipher: cipher);
    await tester.runAsync(() async {
      final f = await sp.addFriend('Priya', upi: 'priya@okaxis');
      await sp.addGroup('Goa Trip', '🏖️', [f.id]);
    });
    final raw = prefs.getString('mt.u_t.split')!;
    expect(raw.startsWith('enc1:'), isTrue);
    expect(raw.contains('Priya'), isFalse);

    final snap = parseSnapshot(buildSnapshot(fin, split: sp));
    final (fin2, sp2, _) = await _stores(tester, cipher: cipher, ns: 'u_new');
    await tester.runAsync(() => restoreSnapshot(fin2, snap, split: sp2));
    await _wait(tester);
    expect(sp2.friends.single.upi, 'priya@okaxis');
    expect(sp2.groups.single.name, 'Goa Trip');
    expect(jsonEncode(sp2.toJson()), contains('Goa Trip'));
    for (final s in [fin, fin2]) {
      s.dispose();
    }
  });
}
