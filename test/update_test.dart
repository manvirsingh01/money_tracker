import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_tracker/update/update_service.dart';

void main() {
  test('compareVersions orders dotted versions numerically', () {
    expect(compareVersions('1.0.1', '1.0.0'), greaterThan(0));
    expect(compareVersions('1.0.10', '1.0.9'), greaterThan(0));
    expect(compareVersions('1.2', '1.2.0'), 0);
    expect(compareVersions('1.0.0', '2.0.0'), lessThan(0));
  });

  testWidgets("What's new sheet turns release notes into bullets", (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showWhatsNew(context,
              version: '1.0.1',
              title: 'Budget alerts',
              notes: '## New\n- **Alerts** when you pass 80% of a budget\n* Faster start-up\nThanks for using the app!'),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text("What's new"), findsOneWidget);
    expect(find.text('Updated to v1.0.1'), findsOneWidget);
    expect(find.text('Budget alerts'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(find.text('Alerts when you pass 80% of a budget'), findsOneWidget);
    expect(find.text('Faster start-up'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text("What's new"), findsNothing);
  });
}
