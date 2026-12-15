import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../import/importer.dart';
import '../../import/share_inbox.dart';
import '../../state/finance_store.dart';
import '../../state/ui_state.dart';
import '../../update/update_service.dart';
import '../design/motion.dart';
import '../design/mt_icons.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../widgets/common.dart';
import 'add_expense_sheet.dart';
import 'assistant_screen.dart';
import 'home_screen.dart';
import 'import_screen.dart' show reviewImported;
import 'insights_overview.dart';
import 'restore_offer.dart';
import 'plan_screen.dart';
import 'shell_scope.dart';
import '../split/split_screens.dart';

class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  @override
  Widget build(BuildContext context) {
    return const _ShareReceiver(
      child: _SmsAutoSync(child: UpdateGate(child: _Shell())),
    );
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

/// Handles "Share to Penny": bank SMS or statement files shared from another
/// app open the import review. Shares that arrive before data has loaded or
/// before first-run setup is done wait until then.
class _ShareReceiver extends StatefulWidget {
  const _ShareReceiver({required this.child});
  final Widget child;

  @override
  State<_ShareReceiver> createState() => _ShareReceiverState();
}

class _ShareReceiverState extends State<_ShareReceiver> {
  final _queue = <SharedPayload>[];
  bool _busy = false;
  FinanceStore? _store;

  @override
  void initState() {
    super.initState();
    ShareInbox.listen((p) {
      _queue.add(p);
      _drain();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = context.read<FinanceStore>();
    if (!identical(store, _store)) {
      _store?.removeListener(_drain);
      _store = store..addListener(_drain);
    }
  }

  @override
  void dispose() {
    _store?.removeListener(_drain);
    ShareInbox.stop();
    super.dispose();
  }

  Future<void> _drain() async {
    final store = _store;
    if (_busy || !mounted || _queue.isEmpty || store == null) return;
    if (!store.ready || !store.settings.onboarded) return; // after setup
    _busy = true;
    try {
      while (_queue.isNotEmpty && mounted) {
        final p = _queue.removeAt(0);
        try {
          final found = await ShareInbox.parse(p);
          if (!mounted) return;
          Navigator.of(context).popUntil((r) => r.isFirst);
          await reviewImported(context, found, p.files.isNotEmpty ? 'statement' : 'SMS');
        } on FormatException catch (e) {
          if (mounted) toast(context, e.message);
        } catch (_) {
          if (mounted) toast(context, "Couldn't read what was shared.");
        }
      }
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

const _tabs = [
  (label: 'Home', glyph: MtGlyph.home),
  (label: 'Insights', glyph: MtGlyph.insights),
  (label: 'Plan', glyph: MtGlyph.plan),
  (label: 'Split', glyph: MtGlyph.split),
];

class _Shell extends StatefulWidget {
  const _Shell();

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> with TickerProviderStateMixin {
  // Circular reveal of the new background when the theme flips (§6.3).
  late final AnimationController _reveal = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  Color _revealColor = Colors.transparent;

  // Save celebration: toast + confetti (§5.3).
  late final AnimationController _confetti = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  Timer? _toastTimer;
  bool _celebrating = false;
  String? _lastAddedId;
  int _burst = 0;

  @override
  void dispose() {
    _reveal.dispose();
    _confetti.dispose();
    _toastTimer?.cancel();
    super.dispose();
  }

  void _toggleTheme() {
    final store = context.read<FinanceStore>();
    final dark = context.mt.dark;
    HapticFeedback.lightImpact();
    if (!reducedMotion(context)) {
      setState(() => _revealColor = (dark ? MtColors.light : MtColors.darkTheme).bg);
      _reveal.forward(from: 0);
    }
    saveSettingsOrToast(context, store.settings.copyWith(themeMode: dark ? 'light' : 'dark'));
  }

  Future<void> _add() async {
    final e = await showAddExpenseSheet(context);
    if (e == null || !mounted) return;
    final ui = context.read<UiState>();
    ui.goTo(0);
    ui.setMonth(e.date);
    HapticFeedback.mediumImpact();
    _toastTimer?.cancel();
    setState(() {
      _lastAddedId = e.id;
      _celebrating = true;
      _burst++;
    });
    if (!reducedMotion(context)) _confetti.forward(from: 0);
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _celebrating = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ui = context.watch<UiState>();
    final store = context.watch<FinanceStore>();
    final t = context.mt;

    // First run for this account: ask for salary etc. and show the tour.
    // Accounts that already have expenses (from before this screen existed) skip it.
    if (store.ready && !store.settings.onboarded && store.expenses.isEmpty) {
      return const FirstRunGate();
    }

    final tab = ui.tab.clamp(0, _tabs.length - 1);
    const pages = [HomeScreen(), InsightsOverview(), PlanScreen(), SplitHomeScreen()];
    final bottom = MediaQuery.paddingOf(context).bottom;
    final size = MediaQuery.sizeOf(context);

    return ShellScope(
      toggleTheme: _toggleTheme,
      lastAddedId: _lastAddedId,
      celebrating: _celebrating,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            // 1. Background (cross-fades with the theme).
            Positioned.fill(
              child: AnimatedContainer(duration: const Duration(milliseconds: 500), color: t.bg),
            ),
            // 2. The new background growing from the theme button.
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _reveal,
                  builder: (_, _) => _reveal.isAnimating
                      ? CustomPaint(painter: _RevealPainter(Curves.easeInOutCubic.transform(_reveal.value), _revealColor))
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            // 3. Content.
            Positioned.fill(
              child: !store.ready
                  ? _Loading(store: store)
                  : AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      // Tablets, foldables and landscape: keep a readable column.
                      child: KeyedSubtree(
                        key: ValueKey(tab),
                        child: Center(
                          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: pages[tab]),
                        ),
                      ),
                    ),
            ),
            // Floating nav (§6.1).
            Positioned(
              left: 0,
              right: 0,
              bottom: 28 + bottom * .5,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Rise(
                      child: _NavBar(
                        tab: tab,
                        onSelect: (i) {
                          HapticFeedback.selectionClick();
                          ui.goTo(i);
                        },
                        onAsk: store.ready ? () => openAssistant(context) : null,
                        onAdd: store.ready ? _add : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Confetti.
            if (_burst > 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _confetti,
                    builder: (_, _) => _confetti.isAnimating
                        ? CustomPaint(painter: _ConfettiPainter(_confetti.value, _burst, t.confetti, Offset(size.width / 2, size.height - 150 - bottom)))
                        : const SizedBox.shrink(),
                  ),
                ),
              ),
            // Celebration toast.
            Positioned(
              left: math.max(24, (size.width - 480) / 2 + 24),
              right: math.max(24, (size.width - 480) / 2 + 24),
              bottom: 112 + bottom * .5,
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, .4), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: MtMotion.pop)),
                      child: c,
                    ),
                  ),
                  child: _celebrating
                      ? Semantics(
                          key: const ValueKey('toast'),
                          liveRegion: true,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(10, 8, 18, 8),
                            decoration: BoxDecoration(color: t.ink, borderRadius: BorderRadius.circular(26)),
                            child: Row(
                              children: [
                                const Penny(mood: PennyMood.cheer, size: 52),
                                const SizedBox(width: 10),
                                Expanded(child: Text('Saved! Penny updated your plan.', style: MtText.rowTitle(t.bg))),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox.shrink(key: ValueKey('none')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.tab, required this.onSelect, required this.onAsk, required this.onAdd});
  final int tab;
  final ValueChanged<int> onSelect;
  final VoidCallback? onAsk;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    // Six buttons share the bar: shrink them on narrow phones.
    return LayoutBuilder(
      builder: (context, box) {
        final w = ((box.maxWidth - 12) / 6).clamp(40.0, 56.0);
        return Container(
          height: 68,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(color: t.navBg, borderRadius: BorderRadius.circular(34)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < _tabs.length; i++)
                Semantics(
                  selected: i == tab,
                  child: MtPress(
                    semanticLabel: _tabs[i].label,
                    onTap: () => onSelect(i),
                    child: Tooltip(
                      message: _tabs[i].label,
                      excludeFromSemantics: true,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        curve: MtMotion.pop,
                        width: w,
                        height: 48,
                        decoration: BoxDecoration(color: i == tab ? t.accentSoft : Colors.transparent, borderRadius: BorderRadius.circular(24)),
                        alignment: Alignment.center,
                        child: MtIcon(_tabs[i].glyph, size: 24, color: i == tab ? t.accentInk : t.muted),
                      ),
                    ),
                  ),
                ),
              MtPress(
                semanticLabel: 'Ask Penny',
                onTap: onAsk,
                child: Tooltip(
                  message: 'Ask Penny',
                  excludeFromSemantics: true,
                  child: Container(
                    width: w,
                    height: 48,
                    decoration: BoxDecoration(color: t.tint(t.accent), borderRadius: BorderRadius.circular(24)),
                    alignment: Alignment.center,
                    child: MtIcon(MtGlyph.ask, size: 24, color: t.accent),
                  ),
                ),
              ),
              MtPress(
                semanticLabel: 'Add expense',
                haptic: true,
                onTap: onAdd,
                // Long-press + to tell Penny instead.
                child: GestureDetector(
                  onLongPress: onAsk,
                  child: Container(
                    width: w,
                    height: w,
                    decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: const MtIcon(MtGlyph.plus, size: 26, stroke: 2.6, color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RevealPainter extends CustomPainter {
  _RevealPainter(this.p, this.color);
  final double p;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Grows from the theme button (top-right) until it covers the screen, then fades into the new theme.
    final origin = Offset(size.width - 46, 80);
    final r = math.sqrt(origin.dx * origin.dx + size.height * size.height) * p;
    final fade = p < .8 ? 1.0 : (1 - p) / .2;
    canvas.drawCircle(origin, r, Paint()..color = color.withValues(alpha: color.a * fade));
  }

  @override
  bool shouldRepaint(_RevealPainter o) => o.p != p || o.color != color;
}

/// 14 pieces burst up and out from above the Add button, then fall and fade.
class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t, this.seed, this.colors, this.origin);
  final double t;
  final int seed;
  final List<Color> colors;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(seed);
    final e = MtMotion.confetti.transform(t);
    for (var i = 0; i < 14; i++) {
      final angle = -math.pi / 2 + (rnd.nextDouble() - .5) * math.pi * .9;
      final dist = 120 + rnd.nextDouble() * 140;
      final spin = (rnd.nextDouble() - .5) * 10;
      final pos = origin + Offset(math.cos(angle) * dist * e, math.sin(angle) * dist * e + 160 * t * t);
      final paint = Paint()..color = colors[i % colors.length].withValues(alpha: (1 - t * t).clamp(0, 1));
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(spin * t);
      if (i.isEven) {
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -7, 8, 14), const Radius.circular(2)), paint);
      } else {
        canvas.drawCircle(Offset.zero, 5, paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter o) => o.t != t;
}

/// Shown while data loads. If loading fails or takes too long, explains it
/// and offers Retry instead of spinning forever (security audit #4).
class _Loading extends StatelessWidget {
  const _Loading({required this.store});
  final FinanceStore store;

  @override
  Widget build(BuildContext context) {
    final stuck = store.timedOut || store.error != null;
    if (!stuck) return Center(child: Penny(mood: PennyMood.sleepy, size: 96));
    final t = context.mt;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Penny(mood: PennyMood.worried, size: 96),
            const SizedBox(height: 16),
            Text("Couldn't load your data", style: MtText.section(t.ink), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              store.error != null ? 'Check your connection and try again.' : 'This is taking longer than usual. Check your connection and try again.',
              style: MtText.bodyLarge(t.muted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: store.retry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
