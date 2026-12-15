import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../../state/ui_state.dart';
import '../format.dart';
import '../icons.dart';
import '../widgets/common.dart';
import '../widgets/expense_tile.dart';
import 'transaction_editor.dart';

enum _Period { month, all, custom }

/// "Daily Expense Tracker" tab: every expense, searchable and filterable,
/// with swipe to delete (undo) and swipe to duplicate.
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final _search = TextEditingController();
  _Period _period = _Period.month;
  DateTimeRange? _range;
  final Set<String> _cats = {};
  final Set<String> _modes = {};
  final Set<SpendType> _types = {};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _filtered => _cats.isNotEmpty || _modes.isNotEmpty || _types.isNotEmpty || _search.text.isNotEmpty;

  List<Expense> _apply(List<Expense> all, DateTime month) {
    final q = _search.text.trim().toLowerCase();
    return all.where((e) {
      switch (_period) {
        case _Period.month:
          if (e.date.year != month.year || e.date.month != month.month) return false;
        case _Period.custom:
          if (_range != null && (e.date.isBefore(_range!.start) || e.date.isAfter(_range!.end))) return false;
        case _Period.all:
          break;
      }
      if (_cats.isNotEmpty && !_cats.contains(e.categoryId)) return false;
      if (_modes.isNotEmpty && !_modes.contains(e.paymentModeId)) return false;
      if (_types.isNotEmpty && !_types.contains(e.type)) return false;
      if (q.isNotEmpty && !e.description.toLowerCase().contains(q) && !e.notes.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  Future<void> _pickSet<T>(String title, List<(T, String, Widget?)> options, Set<T> target) async {
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            Row(children: [
              Expanded(child: Text(title, style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
              TextButton(
                onPressed: () {
                  set(target.clear);
                  setState(() {});
                },
                child: const Text('Clear'),
              ),
            ]),
            for (final o in options)
              CheckboxListTile.adaptive(
                value: target.contains(o.$1),
                secondary: o.$3,
                title: Text(o.$2),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                onChanged: (v) {
                  set(() => v! ? target.add(o.$1) : target.remove(o.$1));
                  setState(() {});
                },
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final ui = context.watch<UiState>();
    final fmt = Fmt(store.settings.currencySymbol);
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final items = _apply(store.expenses, ui.month);
    final total = items.fold<double>(0, (a, e) => a + e.amount);

    // Group by day
    final groups = <DateTime, List<Expense>>{};
    for (final e in items) {
      groups.putIfAbsent(dateOnly(e.date), () => []).add(e);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    return AdaptivePage(
      title: 'Expenses',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SearchBar(
              controller: _search,
              hintText: 'Search description or notes',
              leading: const Icon(Icons.search_rounded),
              elevation: const WidgetStatePropertyAll(0),
              trailing: [
                if (_search.text.isNotEmpty)
                  IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(_search.clear)),
              ],
              onChanged: (_) => setState(() {}),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              FilterChip(
                selected: true,
                avatar: const Icon(Icons.date_range_rounded, size: 18),
                showCheckmark: false,
                label: Text(switch (_period) {
                  _Period.month => Fmt.month.format(ui.month),
                  _Period.all => 'All time',
                  _Period.custom => _range == null
                      ? 'Custom'
                      : '${Fmt.dayShort.format(_range!.start)} - ${Fmt.dayShort.format(_range!.end)}',
                }),
                onSelected: (_) => _choosePeriod(ui),
              ),
              const SizedBox(width: 8),
              FilterChip(
                selected: _cats.isNotEmpty,
                label: Text(_cats.isEmpty ? 'Category' : 'Category (${_cats.length})'),
                onSelected: (_) => _pickSet(
                  'Category',
                  [for (final c in store.categories) (c.id, c.name, IconBadge(icon: AppIcons.of(c.icon), color: Color(c.color), size: 32))],
                  _cats,
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                selected: _types.isNotEmpty,
                label: Text(_types.isEmpty ? 'Type' : _types.map((e) => e.label).join(', ')),
                onSelected: (_) => _pickSet('Type', [for (final s in SpendType.values) (s, s.label, null)], _types),
              ),
              const SizedBox(width: 8),
              FilterChip(
                selected: _modes.isNotEmpty,
                label: Text(_modes.isEmpty ? 'Payment mode' : 'Payment (${_modes.length})'),
                onSelected: (_) => _pickSet(
                  'Payment mode',
                  [for (final m in store.paymentModes) (m.id, m.name, IconBadge(icon: AppIcons.of(m.icon), color: Color(m.color), size: 32))],
                  _modes,
                ),
              ),
              if (_filtered) ...[
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.filter_alt_off_rounded, size: 18),
                  label: const Text('Reset'),
                  onPressed: () => setState(() {
                    _cats.clear();
                    _modes.clear();
                    _types.clear();
                    _search.clear();
                  }),
                ),
              ],
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
            child: Row(children: [
              Text('${items.length} expenses', style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
              const Spacer(),
              AnimatedAmount(total, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
            ]),
          ),
        ),
        if (items.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.search_off_rounded,
              title: _filtered ? 'No matches' : 'Nothing here yet',
              message: _filtered ? 'Try clearing some filters.' : 'Add your first expense with the + button.',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            sliver: SliverList.builder(
              itemCount: days.length,
              itemBuilder: (context, i) {
                final day = days[i];
                final list = groups[day]!;
                final dayTotal = list.fold<double>(0, (a, e) => a + e.amount);
                return Appear(
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      child: Column(children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                          child: Row(children: [
                            Text(relativeDay(day), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: cs.primary)),
                            const Spacer(),
                            Text(fmt.money(dayTotal), style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                          ]),
                        ),
                        for (final e in list) _Swipe(expense: e),
                        const SizedBox(height: 6),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _choosePeriod(UiState ui) async {
    final choice = await showModalBottomSheet<_Period>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.calendar_view_month_rounded),
            title: const Text('A month'),
            subtitle: Text(Fmt.month.format(ui.month)),
            onTap: () => Navigator.pop(ctx, _Period.month),
          ),
          ListTile(
            leading: const Icon(Icons.all_inclusive_rounded),
            title: const Text('All time'),
            onTap: () => Navigator.pop(ctx, _Period.all),
          ),
          ListTile(
            leading: const Icon(Icons.date_range_rounded),
            title: const Text('Custom range'),
            onTap: () => Navigator.pop(ctx, _Period.custom),
          ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == _Period.month) {
      final m = await pickMonth(context, ui.month);
      if (m != null) ui.setMonth(m);
      setState(() => _period = _Period.month);
    } else if (choice == _Period.custom) {
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(2100),
        initialDateRange: _range,
      );
      if (r != null) {
        setState(() {
          _range = r;
          _period = _Period.custom;
        });
      }
    } else {
      setState(() => _period = _Period.all);
    }
  }
}

class _Swipe extends StatelessWidget {
  const _Swipe({required this.expense});
  final Expense expense;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final store = context.read<FinanceStore>();
    return Dismissible(
      key: ValueKey(expense.id),
      background: _bg(cs.tertiaryContainer, cs.onTertiaryContainer, Icons.copy_rounded, 'Duplicate', Alignment.centerLeft),
      secondaryBackground: _bg(cs.errorContainer, cs.onErrorContainer, Icons.delete_rounded, 'Delete', Alignment.centerRight),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          HapticFeedback.lightImpact();
          showExpenseEditor(context, template: expense);
          return false;
        }
        return true;
      },
      onDismissed: (_) {
        HapticFeedback.mediumImpact();
        store.deleteExpense(expense);
        toast(context, 'Deleted "${expense.description}"', actionLabel: 'Undo', onAction: () => store.restoreExpense(expense));
      },
      child: ExpenseTile(expense: expense),
    );
  }

  Widget _bg(Color bg, Color fg, IconData icon, String label, Alignment align) => Container(
        color: bg,
        alignment: align,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: fg),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
        ]),
      );
}
