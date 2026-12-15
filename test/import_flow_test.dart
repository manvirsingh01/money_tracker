import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_tracker/data/repository.dart';
import 'package:money_tracker/data/local_repository.dart';
import 'package:money_tracker/import/importer.dart';
import 'package:money_tracker/import/parsing.dart';
import 'package:money_tracker/models/models.dart';
import 'package:money_tracker/state/finance_store.dart';
import 'package:money_tracker/ui/screens/import_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

ImportedTxn sms(String body) => parseBankSms(body, DateTime(2026, 12, 15), sender: 'AD-HDFCBK')!;

Future<FinanceStore> _store(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final FinanceRepository repo = LocalRepository(await SharedPreferences.getInstance());
  final store = FinanceStore(repo);
  await tester.runAsync(() async {
    while (!store.ready) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  });
  return store;
}

void main() {
  testWidgets('import plan skips credits and duplicates across SMS and statements', (tester) async {
    final store = await _store(tester);
    final swiggy = sms('Sent Rs.250.00 From HDFC Bank A/C *1234 To SWIGGY On 15/12/26 Ref 434512345678');
    final rent = sms('Sent Rs.15000.00 From HDFC Bank A/C *1234 To LANDLORD RENT On 15/12/26 Ref 434512340000');
    final salary = sms('Rs.75000.00 credited to your A/c XX1234 on 15-12-26 by NEFT from ACME CORP');

    var plan = planImport([swiggy, rent, salary, swiggy], store);
    expect(plan.rows.length, 2);
    expect(plan.credits, 1);
    expect(plan.duplicates, 1); // the same SMS twice
    expect(plan.rows.firstWhere((r) => r.txn.merchant == 'Swiggy').category.type, SpendType.want);
    expect(plan.rows.firstWhere((r) => r.txn.merchant == 'Landlord Rent').category.type, SpendType.need);

    await tester.runAsync(() => store.addExpenses([for (final r in plan.rows) r.toExpense()]));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(store.expenses.length, 2);
    expect(store.expenses.first.sourceRef, startsWith('ref:'));

    // Later the bank statement has the same Swiggy payment (ref padded with zeros).
    final stmt = parseStatementRows(parseCsv('''
Date,Narration,Chq./Ref.No.,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance
15/12/26,UPI-SWIGGY-SWIGGY@YBL-YESB0YBLUPI-434512345678-PAYMENT,0000434512345678,15/12/26,250.00,,10000.00
16/12/26,UPI-BLINKIT-BLINKIT@YBL-YESB0YBLUPI-434512349999-PAYMENT,0000434512349999,16/12/26,640.00,,9360.00
'''));
    plan = planImport(stmt, store);
    expect(plan.duplicates, 1);
    expect(plan.rows.single.txn.merchant, 'Blinkit');
    store.dispose();
  });

  testWidgets('review screen: fix a category for every payment to that payee, then add', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    final store = await _store(tester);
    final plan = planImport([
      sms('Sent Rs.120.00 From HDFC Bank A/C *1234 To CHAI POINT On 15/12/26 Ref 434500000001'),
      sms('Sent Rs.90.00 From HDFC Bank A/C *1234 To CHAI POINT On 15/12/26 Ref 434500000002'),
      sms('Sent Rs.640.00 From HDFC Bank A/C *1234 To BLINKIT On 15/12/26 Ref 434500000003'),
    ], store);
    int? added;
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: store,
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => added = await Navigator.of(context).push<int>(
              MaterialPageRoute(builder: (_) => ReviewImportScreen(plan: plan, source: 'bank SMS')),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Review 3 payments'), findsOneWidget);
    expect(find.text('Add 3 expenses'), findsOneWidget);

    // "Chai Point" is unknown -> a guess. Move it to "Lifestyle Enjoyment" (a Want).
    await tester.tap(find.textContaining('(check)').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lifestyle Enjoyment'));
    await tester.pumpAndSettle();
    expect(plan.rows.where((r) => r.txn.merchant == 'Chai Point').every((r) => r.category.name == 'Lifestyle Enjoyment'), isTrue);

    // Untick Blinkit, add the other two.
    await tester.tap(find.byType(Checkbox).last);
    await tester.pump();
    expect(find.text('Add 2 expenses'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Add 2 expenses'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(added, 2);
    expect(store.expenses.length, 2);
    expect(store.expenses.every((e) => e.type == SpendType.want), isTrue);
    store.dispose();
    tester.view.reset();
  });
}
