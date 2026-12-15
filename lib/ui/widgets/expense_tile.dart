import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../format.dart';
import '../icons.dart';
import '../screens/transaction_editor.dart';
import '../theme.dart';
import 'common.dart';

class ExpenseTile extends StatelessWidget {
  const ExpenseTile({super.key, required this.expense, this.showDate = false});
  final Expense expense;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final fmt = Fmt(store.settings.currencySymbol);
    final cat = store.category(expense.categoryId);
    final mode = store.paymentMode(expense.paymentModeId);
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final color = Color(cat?.color ?? cs.primary.toARGB32());

    final subtitle = [
      if (showDate) relativeDay(expense.date),
      cat?.name ?? 'Uncategorised',
      if (mode != null) mode.name,
    ].join(' · ');

    return Pressable(
      scale: .98,
      onTap: () => showExpenseEditor(context, expense: expense),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Hero(
            tag: 'exp-${expense.id}',
            child: IconBadge(icon: AppIcons.of(cat?.icon ?? 'category'), color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(expense.description, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(subtitle, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant), maxLines: 1, overflow: TextOverflow.ellipsis),
              if (expense.notes.isNotEmpty)
                Text(expense.notes, style: t.bodySmall?.copyWith(color: cs.outline, fontStyle: FontStyle.italic), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('-${fmt.money(expense.amount)}', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            TypePill(expense.type),
          ]),
        ]),
      ),
    );
  }
}

class TypePill extends StatelessWidget {
  const TypePill(this.type, {super.key});
  final SpendType type;

  @override
  Widget build(BuildContext context) {
    final c = typeColor(type, Theme.of(context).colorScheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: .15), borderRadius: BorderRadius.circular(20)),
      child: Text(type.label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c)),
    );
  }
}
