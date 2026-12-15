import 'package:flutter_test/flutter_test.dart';
import 'package:money_tracker/data/local_repository.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/secure/backup_crypto.dart';
import 'package:money_tracker/secure/snapshot.dart';
import 'package:money_tracker/state/finance_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<FinanceStore> _store(WidgetTester tester, SharedPreferences prefs, String ns) async {
  final store = FinanceStore(LocalRepository(prefs, namespace: ns));
  await tester.runAsync(() async {
    while (!store.ready) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  return store;
}

Future<void> _settle(WidgetTester tester) => tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));

void main() {
  testWidgets('backup → encrypt → decrypt → restore gives the same data on a new phone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final a = await _store(tester, prefs, 'u_old');
    final cat = a.categories.first;
    await tester.runAsync(() async {
      await a.repo.addExpenses([
        for (var i = 0; i < 25; i++)
          Expense(
            id: 'e$i',
            date: DateTime(2026, 11, 1 + i),
            description: 'Item $i',
            categoryId: cat.id,
            amount: 100.0 + i,
            paymentModeId: a.paymentModes.first.id,
            type: cat.type,
          ),
      ]);
      await a.saveSettings(a.settings.copyWith(weeklyLimit: 4321, onboarded: true));
    });
    await _settle(tester);
    expect(a.expenses.length, 25);

    final (bmk: bmk, recoveryCode: code, keys: keys) = BackupCrypto.setup('correct horse battery', memKiB: 8192, iterations: 1);
    final file = BackupCrypto.encryptSnapshot(bmk, {'account': BackupCrypto.accountHash('uid1'), 'seq': 1}, buildSnapshot(a));

    // New phone: open with the recovery code only.
    final b = await _store(tester, prefs, 'u_new');
    final key = BackupCrypto.unlockWithRecovery(keys, code);
    final opened = BackupCrypto.decryptSnapshot(key, file);
    expect(opened.header['account'], BackupCrypto.accountHash('uid1'));
    final snap = parseSnapshot(opened.plain);
    expect(snap.summary, startsWith('25 expenses'));
    await tester.runAsync(() => restoreSnapshot(b, snap));
    await _settle(tester);
    expect(b.expenses.length, 25);
    expect(b.expenses.fold<double>(0, (s, e) => s + e.amount), a.expenses.fold<double>(0, (s, e) => s + e.amount));
    expect(b.settings.weeklyLimit, 4321);
    expect(b.categories.length, a.categories.length);
    a.dispose();
    b.dispose();
  });

  test('a guest who signs in keeps their data; never overwrites an account', () async {
    SharedPreferences.setMockInitialValues({'mt.guest.expenses': 'x', 'mt.guest.categories': 'y', 'mt.u_1.categories': 'keep'});
    final prefs = await SharedPreferences.getInstance();
    expect(await LocalRepository.moveNamespace(prefs, 'guest', 'u_1'), isFalse); // u_1 already has data
    expect(prefs.getString('mt.u_1.categories'), 'keep');
    expect(await LocalRepository.moveNamespace(prefs, 'guest', 'u_2'), isTrue);
    expect(prefs.getString('mt.u_2.expenses'), 'x');
    expect(prefs.getKeys().where((k) => k.startsWith('mt.guest.')), isEmpty);
  });

  test('damaged or foreign snapshots are rejected', () {
    expect(() => parseSnapshot([1, 2, 3]), throwsA(anything));
    expect(() => parseSnapshot('{"v":9}'.codeUnits), throwsFormatException);
  });
}
