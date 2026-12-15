import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/seed.dart';
import '../../logic/validation.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../format.dart';
import '../icons.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Opens the add / edit sheet. Pass [expense] to edit, [template] to duplicate.
Future<void> showExpenseEditor(BuildContext context, {Expense? expense, Expense? template, DateTime? date}) {
  final store = context.read<FinanceStore>();
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => ChangeNotifierProvider.value(
      value: store,
      child: ExpenseEditor(expense: expense, template: template, date: date),
    ),
  );
}

class ExpenseEditor extends StatefulWidget {
  const ExpenseEditor({super.key, this.expense, this.template, this.date});
  final Expense? expense;
  final Expense? template;
  final DateTime? date;

  @override
  State<ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends State<ExpenseEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late final TextEditingController _notes;
  TextEditingController? _desc;
  late DateTime _date;
  String? _categoryId;
  String? _modeId;
  SpendType _type = SpendType.need;
  bool _saving = false;

  bool get _editing => widget.expense != null;

  @override
  void initState() {
    super.initState();
    final store = context.read<FinanceStore>();
    final src = widget.expense ?? widget.template;
    _amount = TextEditingController(text: src == null ? '' : _num(src.amount));
    _notes = TextEditingController(text: src?.notes ?? '');
    _date = widget.expense?.date ?? widget.date ?? dateOnly(DateTime.now());
    _categoryId = src?.categoryId ?? (store.categories.isNotEmpty ? store.categories.first.id : null);
    _modeId = src?.paymentModeId ?? (store.paymentModes.isNotEmpty ? store.paymentModes.first.id : null);
    _type = src?.type ?? store.category(_categoryId ?? '')?.type ?? SpendType.need;
  }

  static String _num(double v) => v % 1 == 0 ? v.toInt().toString() : v.toString();

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _pickCategory(SpendCategory c) {
    setState(() {
      _categoryId = c.id;
      _type = c.type; // like the template: Type follows the category
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) {
      HapticFeedback.heavyImpact();
      return;
    }
    final store = context.read<FinanceStore>();
    setState(() => _saving = true);
    final e = Expense(
      id: widget.expense?.id ?? newId(),
      date: _date,
      description: _desc!.text.trim(),
      categoryId: _categoryId!,
      amount: parseNumberInput(_amount.text) ?? 0,
      paymentModeId: _modeId!,
      type: _type,
      notes: _notes.text.trim(),
      createdAt: widget.expense?.createdAt ?? DateTime.now(),
    );
    // Fire and forget: Firestore applies writes to its local cache instantly.
    store.saveExpense(e);
    HapticFeedback.mediumImpact();
    if (mounted) {
      Navigator.pop(context);
      toast(context, _editing ? 'Expense updated' : 'Expense added');
    }
  }

  Future<void> _delete() async {
    final store = context.read<FinanceStore>();
    final e = widget.expense!;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    await store.deleteExpense(e);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text('Deleted "${e.description}"'),
      action: SnackBarAction(label: 'Undo', onPressed: () => store.restoreExpense(e)),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final fmt = Fmt(store.settings.currencySymbol);
    final today = dateOnly(DateTime.now());
    final yesterday = today.subtract(const Duration(days: 1));

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Row(children: [
              Expanded(
                child: Text(_editing ? 'Edit expense' : 'New expense',
                    style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              ),
              if (_editing)
                IconButton.filledTonal(
                  tooltip: 'Delete',
                  onPressed: _delete,
                  icon: Icon(Icons.delete_outline_rounded, color: cs.error),
                ),
            ]),
            const SizedBox(height: 16),

            // ---- Amount (big, expressive)
            TextFormField(
              controller: _amount,
              autofocus: !_editing,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), LengthLimitingTextInputFormatter(16)],
              style: t.displaySmall?.copyWith(fontWeight: FontWeight.w800, color: typeColor(_type, cs)),
              decoration: InputDecoration(
                prefixText: '${fmt.symbol} ',
                prefixStyle: t.displaySmall?.copyWith(fontWeight: FontWeight.w300, color: cs.onSurfaceVariant),
                hintText: '0',
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
              ),
              validator: (v) {
                final n = parseNumberInput(v);
                if (n == null || n <= 0) return 'Enter an amount greater than 0';
                return null;
              },
            ),
            const SizedBox(height: 14),

            // ---- Description with autocomplete from history
            Autocomplete<String>(
              initialValue: TextEditingValue(text: (widget.expense ?? widget.template)?.description ?? ''),
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                if (q.isEmpty) return const Iterable<String>.empty();
                return store.descriptionSuggestions.where((s) => s.toLowerCase().contains(q)).take(6);
              },
              onSelected: (s) {
                final last = store.lastWithDescription(s);
                if (last != null) {
                  setState(() {
                    _categoryId = last.categoryId;
                    _modeId = last.paymentModeId;
                    _type = last.type;
                    if (_amount.text.isEmpty) _amount.text = _num(last.amount);
                  });
                }
              },
              fieldViewBuilder: (ctx, controller, focus, onSubmit) {
                _desc = controller;
                return TextFormField(
                  controller: controller,
                  focusNode: focus,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    prefixIcon: Icon(Icons.edit_note_rounded),
                  ),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'What was it for?' : null,
                );
              },
            ),
            const SizedBox(height: 18),

            // ---- Date
            _Label('Date'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(label: const Text('Today'), selected: _date == today, onSelected: (_) => setState(() => _date = today)),
              ChoiceChip(
                  label: const Text('Yesterday'),
                  selected: _date == yesterday,
                  onSelected: (_) => setState(() => _date = yesterday)),
              ActionChip(
                avatar: const Icon(Icons.calendar_month_rounded, size: 18),
                label: Text(_date == today || _date == yesterday ? 'Pick date' : Fmt.dayFull.format(_date)),
                onPressed: () async {
                  final d = await pickDate(context, _date);
                  if (d != null) setState(() => _date = dateOnly(d));
                },
              ),
            ]),
            const SizedBox(height: 18),

            // ---- SpendCategory
            _Label('Category'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in store.categories)
                ChoiceChip(
                  avatar: Icon(AppIcons.of(c.icon), size: 18, color: Color(c.color)),
                  label: Text(c.name),
                  selected: _categoryId == c.id,
                  selectedColor: Color(c.color).withValues(alpha: .22),
                  onSelected: (_) => _pickCategory(c),
                ),
            ]),
            if (_categoryId == null)
              Text('Add a category in Setup first', style: TextStyle(color: cs.error)),
            const SizedBox(height: 18),

            // ---- Type (Need / Want / Saving)
            _Label('Type'),
            SegmentedButton<SpendType>(
              segments: [
                for (final s in SpendType.values)
                  ButtonSegment(
                    value: s,
                    label: Text(s.label),
                    icon: Icon(switch (s) {
                      SpendType.need => Icons.shield_rounded,
                      SpendType.want => Icons.favorite_rounded,
                      SpendType.saving => Icons.savings_rounded,
                    }),
                  ),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 18),

            // ---- Payment mode
            _Label('Payment mode'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in store.paymentModes)
                ChoiceChip(
                  avatar: Icon(AppIcons.of(m.icon), size: 18, color: Color(m.color)),
                  label: Text(m.name),
                  selected: _modeId == m.id,
                  onSelected: (_) => setState(() => _modeId = m.id),
                ),
            ]),
            const SizedBox(height: 18),

            TextFormField(
              controller: _notes,
              maxLines: 2,
              minLines: 1,
              decoration: const InputDecoration(labelText: 'Notes (optional)', prefixIcon: Icon(Icons.sticky_note_2_outlined)),
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 58,
              child: FilledButton.icon(
                onPressed: _saving || _categoryId == null || _modeId == null ? null : _save,
                icon: const Icon(Icons.check_rounded),
                label: Text(_editing ? 'Save changes' : 'Add expense',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 4),
        child: Text(text,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}
