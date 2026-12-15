import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_tracker/app.dart';
import 'package:money_tracker/auth/auth_service.dart';
import 'package:money_tracker/state/finance_store.dart';
import 'package:money_tracker/ui/screens/home_shell.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renders every tab in guest mode with the template's sample data, on both
/// the Material Expressive (Android) and Cupertino (iOS) designs.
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

      for (final label in ['Expenses', 'Insights', 'Setup', 'Home']) {
        await tester.tap(find.text(label).last);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(seconds: 2));
      }
      // Monthly + calendar views of insights
      await tester.tap(find.text('Insights').last);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Monthly').first);
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('Calendar').first);
      await tester.pump(const Duration(seconds: 2));

      // Open the add-expense sheet
      await tester.tap(find.text('Home').last);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('New expense'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      debugDefaultTargetPlatformOverride = null;
      tester.view.reset();
    });
  }
}
