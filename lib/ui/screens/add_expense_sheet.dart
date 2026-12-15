import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/seed.dart' show newId;
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../design/motion.dart';
import '../design/mt_icons.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../format.dart';
import '../widgets/common.dart';

/// Opens the "New expense" keypad sheet (§5.3). Returns the saved expense,
/// or null if it was closed.
Future<Expense?> showAddExpenseSheet(BuildContext context) {
  return showModalBottomSheet<Expense>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    useSafeArea: true,
    backgroundColor: context.mt.sheet,
    sheetAnimationStyle: const AnimationStyle(duration: Duration(milliseconds: 500), curve: MtMotion.sheet),
    builder: (_) => const AddExpenseSheet(),
  );
}

class AddExpenseSheet extends StatefulWidget {
  const AddExpenseSheet({super.key});

  @override
  State<AddExpenseSheet> createState() => _AddExpenseSheetState();
}

class _AddExpenseSheetState extends State<AddExpenseSheet> with SingleTickerProviderStateMixin {
  late final AnimationController _caret = AnimationController(vsync: this, duration: const Duration(seconds: 1));
  String _amount = '';
  SpendCategory? _cat;
  PaymentMode? _mode;
  DateTime _date = dateOnly(DateTime.now());
  String _note = '';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (Penny.animate) _caret.repeat();
    final store = context.read<FinanceStore>();
    // Start on the category and mode you used last.
    final last = store.expenses.firstOrNull;
    _cat = (last != null ? store.category(last.categoryId) : null) ?? store.categories.firstOrNull;
    _mode = (last != null ? store.paymentMode(last.paymentModeId) : null) ??
        store.paymentModes.where((m) => m.name.toLowerCase().contains('upi')).firstOrNull ??
        store.paymentModes.firstOrNull;
  }

  @override
  void dispose() {
    _caret.dispose();
    super.dispose();
  }

  double get _value => double.tryParse(_amount) ?? 0;

  /// Keypad rules: max 7 characters, one decimal point (2 decimals), no leading 0.
  void _press(String key) {
    HapticFeedback.selectionClick();
    setState(() {
      var a = _amount;
      if (key == 'del') {
        if (a.isNotEmpty) a = a.substring(0, a.length - 1);
      } else if (key == '.') {
        if (!a.contains('.')) a = '${a.isEmpty ? '0' : a}.';
      } else if (a.length < 7) {
        final dot = a.indexOf('.');
        if (dot < 0 || a.length - dot <= 2) a = (a == '0' ? '' : a) + key;
      }
      _amount = a;
    });
  }

  Future<void> _save() async {
    final cat = _cat;
    if (_value <= 0 || cat == null || _saving) return;
    setState(() => _saving = true);
    HapticFeedback.lightImpact();
    final e = Expense(
      id: newId(),
      date: _date,
      description: _note.trim().isNotEmpty ? _note.trim() : cat.name,
      categoryId: cat.id,
      amount: _value,
      paymentModeId: _mode?.id ?? '',
      type: cat.type,
      createdAt: DateTime.now(),
    );
    await context.read<FinanceStore>().saveExpense(e);
    if (mounted) Navigator.pop(context, e);
  }

  Future<void> _pickMode() async {
    final store = context.read<FinanceStore>();
    final m = await showModalBottomSheet<PaymentMode>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final m in store.paymentModes)
            ListTile(
              title: Text(m.name),
              trailing: m.id == _mode?.id ? Icon(Icons.check_rounded, color: ctx.mt.accent) : null,
              onTap: () => Navigator.pop(ctx, m),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (m != null) setState(() => _mode = m);
  }

  Future<void> _editNote() async {
    final ctl = TextEditingController(text: _note);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('What was it?'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Groceries, Zepto'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Done')),
        ],
      ),
    );
    if (v != null) setState(() => _note = v);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final symbol = store.settings.currencySymbol;
    final cat = _cat;
    final saveColor = _value > 0 && cat != null ? t.bucket(cat.type) : t.disabled;
    final today = dateOnly(DateTime.now());
    final dateLabel = _date == today
        ? 'Today'
        : _date == today.subtract(const Duration(days: 1))
            ? 'Yesterday'
            : Fmt.dayShort.format(_date);

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 12, 22, 26 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: Container(width: 40, height: 5, decoration: BoxDecoration(color: t.track, borderRadius: BorderRadius.circular(3))),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('New expense', style: MtText.section(t.ink))),
          MtPress(
            semanticLabel: 'Close',
            onTap: () => Navigator.pop(context),
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: t.surface, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: MtIcon(MtGlyph.close, size: 18, stroke: 2.4, color: t.ink),
            ),
          ),
        ]),
        const SizedBox(height: 4),

        // Amount + blinking caret.
        Semantics(
          liveRegion: true,
          label: 'Amount $symbol${_amount.isEmpty ? '0' : _amount}',
          child: ExcludeSemantics(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Flexible(
                child: FittedBox(
                  child: Text('$symbol${_amount.isEmpty ? '0' : _amount}', style: MtText.sheetAmount(t.ink)),
                ),
              ),
              const SizedBox(width: 4),
              AnimatedBuilder(
                animation: _caret,
                builder: (_, _) => Opacity(
                  opacity: _caret.value < .5 ? 1 : 0,
                  child: Container(width: 3, height: 46, color: t.accent),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 8),

        // Category chips.
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: store.categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final c = store.categories[i];
              final on = c.id == cat?.id;
              final color = t.bucket(c.type);
              return MtPress(
                semanticLabel: '${c.name}, ${c.type.label}',
                onTap: () => setState(() => _cat = c),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: on ? t.tint(color) : Colors.transparent,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: on ? color : t.track, width: 2),
                  ),
                  child: Text(c.name, style: MtText.chip(t.ink)),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        // Details: when, how, what.
        Row(children: [
          _Detail(icon: Icons.event_rounded, label: dateLabel, onTap: () async {
            final d = await pickDate(context, _date);
            if (d != null) setState(() => _date = dateOnly(d));
          }),
          const SizedBox(width: 8),
          _Detail(icon: Icons.account_balance_wallet_outlined, label: _mode?.name ?? 'Mode', onTap: _pickMode),
          const SizedBox(width: 8),
          Expanded(
            child: _Detail(
              icon: Icons.edit_note_rounded,
              label: _note.trim().isEmpty ? 'Add note' : _note.trim(),
              onTap: _editNote,
              expand: true,
            ),
          ),
        ]),
        const SizedBox(height: 14),

        // Keypad.
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: ((MediaQuery.sizeOf(context).width - 44 - 16) / 3) / 56,
          children: [
            for (final k in const ['1', '2', '3', '4', '5', '6', '7', '8', '9', '.', '0', 'del'])
              MtPress(
                semanticLabel: k == 'del' ? 'Delete digit' : k,
                onTap: () => _press(k),
                child: Container(
                  decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(18)),
                  alignment: Alignment.center,
                  child: k == 'del'
                      ? Icon(Icons.backspace_outlined, color: t.ink, size: 24)
                      : Text(k, style: MtText.keypad(t.ink)),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),

        // Save, in the colour of the chosen bucket.
        MtPress(
          semanticLabel: cat == null ? 'Save' : 'Save to ${cat.name}',
          onTap: _value > 0 && cat != null && !_saving ? _save : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: saveColor, borderRadius: BorderRadius.circular(29)),
            child: Text(
              cat == null ? 'Save' : 'Save to ${cat.name}',
              style: MtText.button(Colors.white).copyWith(fontWeight: FontWeight.w800),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ]),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.icon, required this.label, required this.onTap, this.expand = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return MtPress(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(17)),
        child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [
          Icon(icon, size: 16, color: t.muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: MtText.subtitle(t.muted).copyWith(fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }
}
