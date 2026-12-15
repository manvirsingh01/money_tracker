import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTabBar, CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/finance_store.dart';
import '../../state/ui_state.dart';
import '../../import/importer.dart';
import '../../update/update_service.dart';
import '../widgets/common.dart';
import '../theme.dart';
import 'dashboard_screen.dart';
import 'insights_screen.dart';
import 'onboarding_screen.dart';
import 'setup_screen.dart';
import 'transaction_editor.dart';
import 'transactions_screen.dart';

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(create: (_) => UiState(), child: const _SmsAutoSync(child: UpdateGate(child: _Shell())));
  }
}

/// Adds new bank-SMS payments when the app starts and every time it comes
/// back to the foreground (if auto-sync is on in Setup → Import transactions).
class _SmsAutoSync extends StatefulWidget {
  const _SmsAutoSync({required this.child});
  final Widget child;

  @override
  State<_SmsAutoSync> createState() => _SmsAutoSyncState();
}

class _SmsAutoSyncState extends State<_SmsAutoSync> with WidgetsBindingObserver {
  bool _running = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (SmsSync.supported) Future.delayed(const Duration(seconds: 1), _sync);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && SmsSync.supported) _sync();
  }

  Future<void> _sync() async {
    if (_running || !mounted) return;
    final store = context.read<FinanceStore>();
    if (!store.ready || !store.settings.onboarded && store.expenses.isEmpty) return;
    _running = true;
    try {
      final n = await SmsSync.syncNew(store);
      if (n > 0 && mounted) toast(context, 'Added $n new ${n == 1 ? 'payment' : 'payments'} from bank SMS');
    } catch (_) {
      // Permission revoked or inbox unreadable: try again next time.
    } finally {
      _running = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _Dest {
  const _Dest(this.label, this.icon, this.selectedIcon, this.iosIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final IconData iosIcon;
}

const _dests = [
  _Dest('Home', Icons.space_dashboard_outlined, Icons.space_dashboard_rounded, CupertinoIcons.house_fill),
  _Dest('Expenses', Icons.receipt_long_outlined, Icons.receipt_long_rounded, CupertinoIcons.list_bullet),
  _Dest('Insights', Icons.insights_outlined, Icons.insights_rounded, CupertinoIcons.chart_bar_alt_fill),
  _Dest('Setup', Icons.tune_outlined, Icons.tune_rounded, CupertinoIcons.slider_horizontal_3),
];

class _Shell extends StatelessWidget {
  const _Shell();

  @override
  Widget build(BuildContext context) {
    final ui = context.watch<UiState>();
    final store = context.watch<FinanceStore>();
    final ios = isCupertino(context);
    final wide = MediaQuery.sizeOf(context).width >= 840;

    // First run for this account: ask for salary etc. and show the tour.
    // Accounts that already have expenses (from before this screen existed) skip it.
    if (store.ready && !store.settings.onboarded && store.expenses.isEmpty) {
      return const OnboardingScreen();
    }

    final pages = const [DashboardScreen(), TransactionsScreen(), InsightsScreen(), SetupScreen()];
    final body = !store.ready
        ? Center(child: ios ? const CircularProgressIndicator.adaptive() : const LoadingIndicator.contained())
        : AnimatedSwitcher(
            duration: const Duration(milliseconds: 320),
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: ScaleTransition(scale: Tween(begin: .97, end: 1.0).animate(a), child: child),
            ),
            child: KeyedSubtree(key: ValueKey(ui.tab), child: pages[ui.tab]),
          );

    void select(int i) {
      HapticFeedback.selectionClick();
      ui.goTo(i);
    }

    final fab = (ui.tab <= 1 && store.ready)
        ? FloatingActionButton.extended(
            heroTag: 'add',
            onPressed: () => showExpenseEditor(context),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add expense'),
          )
        : null;

    if (wide && !ios) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: ui.tab,
            onDestinationSelected: select,
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: FloatingActionButton(
                heroTag: 'rail-add',
                onPressed: () => showExpenseEditor(context),
                child: const Icon(Icons.add_rounded),
              ),
            ),
            destinations: [
              for (final d in _dests)
                NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: Text(d.label)),
            ],
          ),
          Expanded(child: body),
        ]),
      );
    }

    return Scaffold(
      body: body,
      floatingActionButton: fab,
      bottomNavigationBar: ios
          ? CupertinoTabBar(
              currentIndex: ui.tab,
              onTap: select,
              activeColor: Theme.of(context).colorScheme.primary,
              items: [for (final d in _dests) BottomNavigationBarItem(icon: Icon(d.iosIcon), label: d.label)],
            )
          : NavigationBar(
              selectedIndex: ui.tab,
              onDestinationSelected: select,
              destinations: [
                for (final d in _dests)
                  NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
              ],
            ),
    );
  }
}
