import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_tracker/app.dart';
import 'package:money_tracker/auth/auth_service.dart';
import 'package:money_tracker/state/finance_store.dart';
import 'package:money_tracker/ui/screens/home_shell.dart';
import 'package:money_tracker/ui/screens/onboarding_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A brand-new user sees the setup, enters a salary, picks a split, accepts
/// the suggested weekly limit, walks the tour and lands on the Home tab.
void main() {
  testWidgets('first-run setup saves salary, split and limit, then shows the app', (tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3;
    SharedPreferences.setMockInitialValues({'mt.guestMode': true});
    final prefs = await SharedPreferences.getInstance();
    final auth = AuthService(firebaseReady: false, prefs: prefs);
    await auth.init();

    Future<void> settle() async {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));
    }

    await tester.pumpWidget(MoneyTrackerApp(auth: auth, prefs: prefs));
    await settle();
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text("Hi, I'm Penny!"), findsOneWidget);

    await tester.tap(find.text("Let's set up"));
    await settle();

    // Continue is disabled until a salary is entered.
    final cont = find.widgetWithText(FilledButton, 'Continue');
    expect(tester.widget<FilledButton>(cont).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '80000');
    await settle();
    await tester.tap(cont);
    await settle();

    // Split: choose 60/20/20 -> needs 48,000.
    await tester.tap(find.text('60 / 20 / 20'));
    await settle();
    expect(find.text('₹48,000 / month'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await settle();

    // Weekly limit prefilled with the suggestion: (48k + 16k) * 12 / 52 ≈ 14,769 -> 15,000.
    expect(find.widgetWithText(TextField, '15000'), findsOneWidget);
    await tester.tap(find.text('Save & take the tour'));
    await settle();

    // Tour: Home tab first, then skip to the end.
    expect(find.text('Your month at a glance, with Penny.'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await settle();
    // Skipping still shows how data is kept safe.
    expect(find.text('Your data stays yours'), findsOneWidget);
    expect(find.text('End-to-end encrypted backup'), findsOneWidget);
    await tester.tap(find.text('Got it'));
    await settle();
    expect(find.text("You're all set!"), findsOneWidget);
    await tester.tap(find.text('Start tracking'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle();

    expect(find.byType(OnboardingScreen), findsNothing);
    expect(find.byType(HomeShell), findsOneWidget);
    final store = Provider.of<FinanceStore>(tester.element(find.byType(HomeShell)), listen: false);
    expect(store.settings.onboarded, isTrue);
    expect(store.settings.split.needs, 60);
    expect(store.settings.weeklyLimit, 15000);
    expect(store.yearPlans.firstWhere((p) => p.year == DateTime.now().year).salary, 80000);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    tester.view.reset();
  });
}
