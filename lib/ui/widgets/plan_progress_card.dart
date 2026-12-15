import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../ai/assistant.dart' show endSavingsPlan;
import '../../logic/savings_planner.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../design/tokens.dart';
import '../format.dart';
import 'common.dart';

/// The applied savings plan on Home: each cap's spend against its limit and
/// what has been put aside so far.
class PlanProgressCard extends StatelessWidget {
  const PlanProgressCard({super.key, required this.plan});
  final SavingsPlan plan;

  Future<void> _end(BuildContext context) async {
    final store = context.read<FinanceStore>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End savings plan?'),
        content: Text('Your weekly limit goes back to ${Fmt(store.settings.currencySymbol).money(plan.previousWeeklyLimit)}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('End plan')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await endSavingsPlan(store);
    } catch (_) {
      if (context.mounted) toast(context, "Couldn't end the plan.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final fmt = Fmt(store.settings.currencySymbol);
    final spent = planProgress(plan, store.expenses);
    final saved = store.expenses
        .where((e) => plan.activeOn(e.date) && (store.category(e.categoryId)?.type ?? e.type) == SpendType.saving)
        .fold(0.0, (a, e) => a + e.amount);
    final caps = plan.caps.where((c) => c.cut >= 10).take(4).toList();
    final savedPct = plan.achievable <= 0 ? 0.0 : (saved / plan.achievable).clamp(0, 1).toDouble();

    return Semantics(
      container: true,
      label: 'Savings plan: ${fmt.money(saved)} of ${fmt.money(plan.achievable)} put aside',
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
        decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.savings_outlined, color: t.save, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text('Savings plan', style: MtText.section(t.ink))),
            TextButton(onPressed: () => _end(context), child: const Text('End')),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('${fmt.money(saved)} of ${fmt.money(plan.achievable)} put aside · ${fmt.money(plan.dailyAllowance)} a day',
                  style: MtText.small(t.muted)),
              const SizedBox(height: 8),
              BudgetBar(progress: savedPct, color: t.save, height: 8),
              for (final c in caps) ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: Text(store.category(c.categoryId)?.name ?? 'Category',
                        style: MtText.small(t.ink), overflow: TextOverflow.ellipsis),
                  ),
                  Text('${shortMoney(fmt.symbol, spent[c.categoryId] ?? 0)} of ${shortMoney(fmt.symbol, c.cap)}',
                      style: MtText.small((spent[c.categoryId] ?? 0) > c.cap ? t.coral : t.muted)),
                ]),
                const SizedBox(height: 4),
                BudgetBar(
                  height: 8,
                  progress: c.cap <= 0 ? 1 : ((spent[c.categoryId] ?? 0) / c.cap).clamp(0, 1).toDouble(),
                  color: (spent[c.categoryId] ?? 0) > c.cap ? t.coral : t.bucket(store.category(c.categoryId)?.type ?? SpendType.want),
                ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
