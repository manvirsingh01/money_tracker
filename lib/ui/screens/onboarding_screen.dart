import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../design/mt_icons.dart';
import '../design/penny.dart';
import '../../auth/auth_service.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// First-run setup: asks for the monthly salary, currency, budget split and
/// weekly limit, then gives a short tour of the four tabs.
///
/// Shown automatically once per account (see [AppSettings.onboarded]) and
/// again from Setup → "Run setup & tour again". [onDone] is called after the
/// answers are saved.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.onDone});
  final VoidCallback? onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

const _currencies = ['₹', '\$', '€', '£', '¥'];

const _presets = [
  (label: '50 / 30 / 20', hint: 'The classic rule', split: BudgetSplit()),
  (label: '60 / 20 / 20', hint: 'Higher fixed costs', split: BudgetSplit(needs: 60, wants: 20, savings: 20)),
  (label: '70 / 20 / 10', hint: 'Tight month-to-month', split: BudgetSplit(needs: 70, wants: 20, savings: 10)),
  (label: '40 / 30 / 30', hint: 'Saving aggressively', split: BudgetSplit(needs: 40, wants: 30, savings: 30)),
];

class _Tour {
  const _Tour(this.glyph, this.color, this.title, this.body, this.tips);
  final MtGlyph glyph;
  final Color color;
  final String title;
  final String body;
  final List<String> tips;
}

const _tour = [
  _Tour(MtGlyph.home, Color(0xFF5B5BF0), 'Home', 'Your month at a glance, with Penny.', [
    'How much is left to spend, and how many days to go',
    'Needs, Wants and Savings bars turn coral when one goes over',
    'Penny cheers when you are on track and worries when you are not',
    'Tap “Today” to see, search and edit every expense',
  ]),
  _Tour(MtGlyph.plus, Color(0xFFF2994A), 'Add', 'Log a spend in two taps.', [
    'Tap + and type the amount on the keypad',
    'Pick a category: it decides if it is a Need, Want or Saving',
    'Change the date, payment mode or add a note if you like',
  ]),
  _Tour(MtGlyph.insights, Color(0xFF2EB67D), 'Insights', 'See where the money really goes.', [
    'Week, Month and Year bar charts',
    'Weeks over your limit show in coral',
    'Penny sums up what the numbers mean',
  ]),
  _Tour(MtGlyph.ask, Color(0xFF3D8BD9), 'Ask Penny', 'Type it like you would say it.', [
    '“Spent 120 on lunch by UPI” adds the expense for you',
    '“How much on food this month?” answers from your data',
    'Runs on your phone. Answers are AI-generated and can be wrong',
  ]),
  _Tour(MtGlyph.split, Color(0xFFE5577A), 'Split', 'Share bills with friends, free and unlimited.', [
    'Split equally, by item, exact, %, shares or ± adjust',
    'Scan a receipt: items are read on your phone',
    'Request money with a UPI pay link and settle in one tap',
    'Your share lands in your budget automatically',
  ]),
  _Tour(MtGlyph.plan, Color(0xFF8E5BD9), 'Plan', 'Make the plan yours.', [
    'Change your salary, split and weekly limit',
    'Import transactions from a Paytm or bank statement (CSV or Excel)',
    'Edit categories and payment modes, switch dark mode',
  ]),
];

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pages = PageController();
  final _salaryCtl = TextEditingController();
  final _limitCtl = TextEditingController();
  int _page = 0;
  bool _limitEdited = false;
  bool _saving = false;

  late String _currency;
  late BudgetSplit _split;

  // Welcome, salary, split, weekly limit, 4 tour pages, done.
  static const _setupSteps = 4;
  int get _pageCount => _setupSteps + _tour.length + 2; // + privacy + done
  int get _privacyPage => _pageCount - 2;

  @override
  void initState() {
    super.initState();
    final store = context.read<FinanceStore>();
    _currency = store.settings.currencySymbol;
    _split = store.settings.split;
    final year = DateTime.now().year;
    final plan = store.yearPlans.where((p) => p.year == year && p.salary != null).firstOrNull;
    // Prefill only when re-running the setup; on first run the field starts empty.
    if (store.settings.onboarded && plan != null) _salaryCtl.text = plan.salary!.round().toString();
    if (store.settings.onboarded) {
      _limitCtl.text = store.settings.weeklyLimit.round().toString();
      _limitEdited = true;
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    _salaryCtl.dispose();
    _limitCtl.dispose();
    super.dispose();
  }

  double? get _salary {
    final v = double.tryParse(_salaryCtl.text.replaceAll(',', '').trim());
    return v == null || v <= 0 ? null : v;
  }

  YearBudget get _budget =>
      YearBudget(year: DateTime.now().year, salary: _salary ?? 0, projected: false, split: _split);

  /// A weekly limit that matches the monthly Needs + Wants budget, rounded to 500.
  double get _suggestedLimit {
    final weekly = (_budget.needs + _budget.wants) * 12 / 52;
    return weekly <= 0 ? 10000 : (weekly / 500).round().clamp(1, 1 << 30) * 500;
  }

  bool get _canContinue => switch (_page) {
        1 => _salary != null,
        3 => (double.tryParse(_limitCtl.text.trim()) ?? 0) > 0,
        _ => true,
      };

  void _next() {
    if (!_canContinue) return;
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    if (_page == 2 && !_limitEdited) _limitCtl.text = _suggestedLimit.round().toString();
    if (_page == _pageCount - 1) {
      _finish();
      return;
    }
    _pages.nextPage(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
  }

  void _back() {
    FocusScope.of(context).unfocus();
    _pages.previousPage(duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
  }

  /// Jumps past the tour (but never past the questions).
  void _skipTour() => _pages.animateToPage(_privacyPage,
      duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    final store = context.read<FinanceStore>();
    try {
      await store.saveYearPlan(YearPlan(year: DateTime.now().year, salary: _salary));
      await store.saveSettings(store.settings.copyWith(
        currencySymbol: _currency,
        split: _split,
        weeklyLimit: double.tryParse(_limitCtl.text.trim()) ?? _suggestedLimit,
        onboarded: true,
      ));
      HapticFeedback.mediumImpact();
      widget.onDone?.call();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, 'Could not save: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inTour = _page >= _setupSteps && _page < _privacyPage;
    final last = _page == _pageCount - 1;

    return PopScope(
      canPop: _page == 0 && widget.onDone != null && context.read<FinanceStore>().settings.onboarded,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _page > 0) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            // ------------------------------------------------- progress + skip
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Row(children: [
                IconButton(
                  onPressed: _page == 0 ? null : _back,
                  icon: Icon(_page == 0 ? null : Icons.arrow_back_rounded),
                  tooltip: 'Back',
                ),
                Expanded(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: (_page + 1) / _pageCount),
                    duration: const Duration(milliseconds: 380),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(value: v, minHeight: 8),
                    ),
                  ),
                ),
                SizedBox(
                  width: 72,
                  child: inTour ? TextButton(onPressed: _skipTour, child: const Text('Skip')) : null,
                ),
              ]),
            ),

            // ---------------------------------------------------------- pages
            Expanded(
              child: PageView(
                controller: _pages,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  _welcome(context),
                  _salaryPage(context),
                  _splitPage(context),
                  _limitPage(context),
                  for (var i = 0; i < _tour.length; i++) _tourPage(context, _tour[i], i),
                  _privacyPageView(context),
                  _donePage(context),
                ],
              ),
            ),

            // --------------------------------------------------------- button
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: _canContinue && !_saving ? _next : null,
                  child: _saving
                      ? SizedBox.square(
                          dimension: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: cs.onPrimary))
                      : Text(
                          switch (_page) {
                            0 => "Let's set up",
                            3 => 'Save & take the tour',
                            _ when last => 'Start tracking',
                            _ when _page == _privacyPage => 'Got it',
                            _ => 'Continue',
                          },
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                        ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // =================================================================== pages

  Widget _frame(BuildContext context, {required Widget icon, required String title, String? subtitle, required List<Widget> children}) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      children: [
        Appear(child: Align(alignment: Alignment.centerLeft, child: icon)),
        const SizedBox(height: 20),
        Appear(index: 1, child: Text(title, style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800))),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Appear(index: 2, child: Text(subtitle, style: t.bodyLarge?.copyWith(color: cs.onSurfaceVariant))),
        ],
        const SizedBox(height: 28),
        for (var i = 0; i < children.length; i++) Appear(index: 3 + i, child: children[i]),
      ],
    );
  }

  Widget _welcome(BuildContext context) {
    final user = context.read<AuthService>().user;
    final name = user is GoogleUser ? user.displayName.split(' ').first : null;
    final cs = Theme.of(context).colorScheme;
    return _frame(
      context,
      icon: const Penny(mood: PennyMood.happy, size: 96),
      title: name == null ? "Hi, I'm Penny!" : 'Hi $name, I\'m Penny!',
      subtitle: 'I split your salary into three buckets and show you how well you stick to them. Let us set up your plan.',
      children: [
        for (final t in SpendType.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: IconBadge(
                  icon: switch (t) {
                    SpendType.need => Icons.home_rounded,
                    SpendType.want => Icons.local_mall_rounded,
                    SpendType.saving => Icons.savings_rounded,
                  },
                  color: typeColor(t, cs),
                ),
                title: Text(t.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(switch (t) {
                  SpendType.need => 'Rent, groceries, bills: things you must pay',
                  SpendType.want => 'Eating out, shopping, trips: nice to have',
                  SpendType.saving => 'Investments and savings for later',
                }),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Text('It takes about a minute.', style: TextStyle(color: cs.onSurfaceVariant)),
      ],
    );
  }

  Widget _salaryPage(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _frame(
      context,
      icon: IconBadge(icon: Icons.payments_rounded, color: cs.primary, size: 64),
      title: "What's your monthly salary?",
      subtitle: 'Your take-home pay each month, after tax. You can change it later in Plan.',
      children: [
        Wrap(spacing: 8, children: [
          for (final c in _currencies)
            ChoiceChip(
              label: Text(c, style: const TextStyle(fontSize: 16)),
              selected: _currency == c,
              onSelected: (_) => setState(() => _currency = c),
            ),
        ]),
        const SizedBox(height: 16),
        TextField(
          controller: _salaryCtl,
          autofocus: false,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            prefixText: '$_currency ',
            hintText: '50000',
            labelText: 'Monthly salary',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _next(),
        ),
      ],
    );
  }

  Widget _splitPage(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fmt = Fmt(_currency);
    final b = _budget;
    return _frame(
      context,
      icon: IconBadge(icon: Icons.pie_chart_rounded, color: cs.primary, size: 64),
      title: 'How do you want to split it?',
      subtitle: 'Needs / Wants / Savings, as a share of ${fmt.money(b.salary)} a month.',
      children: [
        for (final p in _presets)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              margin: EdgeInsets.zero,
              color: _sameSplit(p.split) ? cs.primaryContainer : null,
              child: ListTile(
                onTap: () => setState(() => _split = p.split),
                title: Text(p.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(p.hint),
                trailing: Icon(
                  _sameSplit(p.split) ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: _sameSplit(p.split) ? cs.primary : cs.outline,
                ),
              ),
            ),
          ),
        if (!_presets.any((p) => _sameSplit(p.split)))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Custom: ${_split.needs.round()} / ${_split.wants.round()} / ${_split.savings.round()}',
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              for (final t in SpendType.values)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    CircleAvatar(radius: 6, backgroundColor: typeColor(t, cs)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(t.label, style: const TextStyle(fontWeight: FontWeight.w600))),
                    Text('${fmt.money(b.budgetFor(t))} / month', style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                ),
            ]),
          ),
        ),
      ],
    );
  }

  bool _sameSplit(BudgetSplit s) => s.needs == _split.needs && s.wants == _split.wants && s.savings == _split.savings;

  Widget _limitPage(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fmt = Fmt(_currency);
    return _frame(
      context,
      icon: IconBadge(icon: Icons.date_range_rounded, color: cs.primary, size: 64),
      title: 'Set a weekly spending limit',
      subtitle: 'Insights compares each Monday-to-Sunday week against it. '
          'Your Needs + Wants budget works out to about ${fmt.money(_suggestedLimit)} a week.',
      children: [
        TextField(
          controller: _limitCtl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            prefixText: '$_currency ',
            labelText: 'Weekly limit',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          ),
          onChanged: (_) => setState(() => _limitEdited = true),
          onSubmitted: (_) => _next(),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _limitCtl.text = _suggestedLimit.round().toString();
              _limitEdited = true;
            }),
            icon: const Icon(Icons.auto_fix_high_rounded),
            label: Text('Use suggested ${fmt.money(_suggestedLimit)}'),
          ),
        ),
      ],
    );
  }

  Widget _tourPage(BuildContext context, _Tour s, int i) {
    final cs = Theme.of(context).colorScheme;
    return _frame(
      context,
      icon: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(color: context.mt.tint(s.color), borderRadius: BorderRadius.circular(24)),
        alignment: Alignment.center,
        child: MtIcon(s.glyph, size: 34, color: s.color, stroke: 2.4),
      ),
      title: s.title,
      subtitle: s.body,
      children: [
        Text('${i + 1} of ${_tour.length}', style: TextStyle(color: cs.onSurfaceVariant, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        for (final tip in s.tips)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.check_circle_rounded, color: s.color, size: 22),
              const SizedBox(width: 12),
              Expanded(child: Text(tip, style: Theme.of(context).textTheme.bodyLarge)),
            ]),
          ),
        const SizedBox(height: 12),
        _NavPreview(highlight: i),
      ],
    );
  }

  /// Data security: everything stays on the phone, encrypted; moving phones
  /// needs the end-to-end encrypted backup that only the owner can open.
  Widget _privacyPageView(BuildContext context) {
    final mt = context.mt;
    Widget point(IconData icon, Color c, String title, String body) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: mt.tint(c), borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: c, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: MtText.rowTitle(mt.ink)),
                const SizedBox(height: 2),
                Text(body, style: MtText.body(mt.muted)),
              ]),
            ),
          ]),
        );
    return _frame(
      context,
      icon: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(color: mt.tint(mt.save), borderRadius: BorderRadius.circular(24)),
        alignment: Alignment.center,
        child: Icon(Icons.shield_rounded, size: 36, color: mt.save),
      ),
      title: 'Your data stays yours',
      subtitle: 'Money is private. Here is how Penny keeps it that way.',
      children: [
        point(Icons.phone_android_rounded, mt.save, 'Everything is on this phone',
            'Expenses, plans and chats are stored only here, encrypted with AES-256. No server holds a readable copy.'),
        point(Icons.swap_horiz_rounded, mt.want, 'Changing phones? Back up first',
            'Your data does not move by itself. Turn on backup in Profile → Privacy & security before you switch or reset.'),
        point(Icons.lock_rounded, mt.accent, 'End-to-end encrypted backup',
            'The backup is locked on your phone with a passphrase only you know, plus a recovery code. '
                'Google, Firebase and even Penny\'s developer can\'t read it.'),
        point(Icons.fingerprint_rounded, mt.need, 'Only you get in',
            'Turn on app lock to open Penny with your fingerprint, face or phone PIN. Screenshots are blocked.'),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: mt.tint(mt.coral), borderRadius: BorderRadius.circular(16)),
          child: Text(
            'If you forget both your passphrase and recovery code, nobody can open the backup. Keep the code somewhere safe.',
            style: MtText.small(mt.ink),
          ),
        ),
      ],
    );
  }

  Widget _donePage(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fmt = Fmt(_currency);
    final b = _budget;
    return _frame(
      context,
      icon: const Penny(mood: PennyMood.cheer, size: 96),
      title: "You're all set!",
      subtitle: 'Here is your plan for this month. Tap + to log your first expense.',
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Column(children: [
            ListTile(
              title: const Text('Monthly salary'),
              trailing: Text(fmt.money(b.salary), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
            for (final t in SpendType.values)
              ListTile(
                leading: CircleAvatar(radius: 6, backgroundColor: typeColor(t, cs)),
                title: Text(t.label),
                trailing: Text(fmt.money(b.budgetFor(t)), style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ListTile(
              title: const Text('Weekly limit'),
              trailing: Text(fmt.money(double.tryParse(_limitCtl.text) ?? _suggestedLimit),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      ],
    );
  }
}

/// A small copy of the floating nav bar with one button highlighted, so the
/// tour shows where each screen lives.
class _NavPreview extends StatelessWidget {
  const _NavPreview({required this.highlight});
  final int highlight;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final items = [(0, MtGlyph.home), (2, MtGlyph.insights), (5, MtGlyph.plan), (4, MtGlyph.split), (3, MtGlyph.ask)];
    final w = ((MediaQuery.sizeOf(context).width - 60) / 6).clamp(36.0, 56.0);
    Widget tab(int i, MtGlyph g) => AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: w,
          height: 48,
          decoration: BoxDecoration(color: i == highlight ? t.accentSoft : Colors.transparent, borderRadius: BorderRadius.circular(24)),
          alignment: Alignment.center,
          child: MtIcon(g, color: i == highlight ? t.accentInk : t.muted),
        );
    return ExcludeSemantics(
      child: Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(color: t.navBg, borderRadius: BorderRadius.circular(34)),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          for (final (i, g) in items) tab(i, g),
          AnimatedScale(
            duration: const Duration(milliseconds: 300),
            curve: MtMotion.pop,
            scale: highlight == 1 ? 1.15 : 1,
            child: Container(
              width: w,
              height: w,
              decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: const MtIcon(MtGlyph.plus, size: 26, stroke: 2.6, color: Colors.white),
            ),
          ),
        ]),
      ),
    );
  }
}
