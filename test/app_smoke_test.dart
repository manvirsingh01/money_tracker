import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_tracker/app.dart';
import 'package:money_tracker/auth/auth_service.dart';
import 'package:money_tracker/state/finance_store.dart';
import 'package:money_tracker/ui/design/motion.dart';
import 'package:money_tracker/ui/format.dart';
import 'package:money_tracker/ui/screens/home_shell.dart';
import 'package:money_tracker/ui/screens/spend_calendar.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renders every tab of the Penny design in guest mode with the template's
/// sample data, on Android and iOS, and adds an expense with the keypad.
void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('all tabs render on ${platform.name}', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      tester.view.physicalSize = const Size(1179, 2556);
      tester.view.devicePixelRatio = 3;
      SharedPreferences.setMockInitialValues({'mt.guestMode': true});
      final prefs = await SharedPreferences.getInstance();
      final auth = AuthService(firebaseReady: false, prefs: prefs);
      await auth.init();
      expect(auth.user, isA<GuestUser>());

      await tester.pumpWidget(MoneyTrackerApp(auth: auth, prefs: prefs));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(HomeShell), findsOneWidget);

      final store = Provider.of<FinanceStore>(tester.element(find.byType(HomeShell)), listen: false);
      expect(store.categories.length, 5);
      await tester.runAsync(() => store.importSample());
      await tester.pump(const Duration(seconds: 2));
      expect(store.expenses.length, 289);

      expect(find.text('Left to spend'), findsOneWidget);

      Finder nav(String label) => find.byWidgetPredicate((w) => w is MtPress && w.semanticLabel == label);

      Future<void> settle() async {
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(seconds: 2));
      }

      // Floating nav: Insights, Plan, back Home.
      await tester.tap(nav('Insights'));
      await settle();
      expect(find.text('Week'), findsOneWidget);
      for (final r in ['Month', 'Year', 'Week']) {
        await tester.tap(find.text(r));
        await settle();
      }
      // Calendar under the chart: tap this month to open its page.
      expect(find.text('Calendar'), findsOneWidget);
      final now = DateTime.now();
      final monthTile = find.byWidgetPredicate((w) =>
          w is MtPress && (w.semanticLabel ?? '').startsWith('This month, ${Fmt.monthShort.format(now)} ${now.year},'));
      await tester.scrollUntilVisible(monthTile, 300, scrollable: find.byType(Scrollable).first);
      // Centre it so the floating nav bar doesn't cover the tap.
      await tester.runAsync(() => Scrollable.ensureVisible(tester.element(monthTile), alignment: .5));
      await settle();
      await tester.tap(monthTile);
      await settle();
      expect(find.byType(MonthDetailScreen), findsOneWidget);
      expect(find.text(Fmt.month.format(DateTime(now.year, now.month))), findsWidgets);
      expect(find.text('All expenses'), findsOneWidget);
      // Tap the 1st of the month to filter to that day.
      await tester.tap(find.byWidgetPredicate((w) =>
          w is MtPress && (w.semanticLabel ?? '').startsWith(Fmt.dayFull.format(DateTime(now.year, now.month, 1)))));
      await settle();
      expect(find.text('Show all'), findsOneWidget);
      await tester.pageBack();
      await settle();
      await tester.tap(nav('Plan'));
      await settle();
      expect(find.text('Your plan'), findsOneWidget);
      await tester.tap(nav('Home'));
      await settle();

      // Profile from the avatar in the top corner.
      await tester.tap(nav('Profile and settings'));
      await settle();
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Import a statement'), findsOneWidget);
      await tester.pageBack();
      await settle();

      // Add an expense with the keypad.
      final before = store.expenses.length;
      await tester.tap(nav('Add expense'));
      await settle();
      expect(find.text('New expense'), findsOneWidget);
      for (final k in ['4', '5', '0']) {
        await tester.tap(find.text(k).last);
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.textContaining('Save to '));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(store.expenses.length, before + 1);
      expect(store.expenses.any((e) => e.amount == 450), isTrue);
      expect(find.text('Saved! Penny updated your plan.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await settle();

      // Today header opens every expense; the old tabs still render as pages.
      await tester.tap(nav('See all expenses'));
      await settle();
      await tester.pageBack();
      await settle();

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      debugDefaultTargetPlatformOverride = null;
      tester.view.reset();
    });
  }
}
