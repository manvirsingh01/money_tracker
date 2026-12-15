import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/seed.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../icons.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Shared editor result for categories and payment modes.
class _ItemDraft {
  _ItemDraft(this.name, this.color, this.icon, this.type);
  String name;
  int color;
  String icon;
  SpendType? type; // null for payment modes
}

Future<_ItemDraft?> _editItem(BuildContext context, {required String title, required _ItemDraft draft}) {
  final ctl = TextEditingController(text: draft.name);
  return showModalBottomSheet<_ItemDraft>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      final t = Theme.of(ctx).textTheme;
      final cs = Theme.of(ctx).colorScheme;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
          Row(children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: IconBadge(
                key: ValueKey('${draft.icon}${draft.color}'),
                icon: AppIcons.of(draft.icon),
                color: Color(draft.color),
                size: 56,
              ),
            ),
            const SizedBox(width: 14),
            Text(title, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 16),
          TextField(
            controller: ctl,
            autofocus: draft.name.isEmpty,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          if (draft.type != null) ...[
            const SizedBox(height: 16),
            Text('Counts as', style: t.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<SpendType>(
              segments: [for (final s in SpendType.values) ButtonSegment(value: s, label: Text(s.label))],
              selected: {draft.type!},
              onSelectionChanged: (v) => set(() => draft.type = v.first),
            ),
          ],
          const SizedBox(height: 16),
          Text('Colour', style: t.labelLarge),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in kSwatches)
              Pressable(
                onTap: () => set(() => draft.color = c),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Color(c),
                    borderRadius: BorderRadius.circular(draft.color == c ? 10 : 18),
                    border: draft.color == c ? Border.all(color: cs.onSurface, width: 3) : null,
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          Text('Icon', style: t.labelLarge),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in AppIcons.all.entries)
              Pressable(
                onTap: () => set(() => draft.icon = e.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: draft.icon == e.key ? Color(draft.color).withValues(alpha: .25) : cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(draft.icon == e.key ? 14 : 22),
                  ),
                  child: Icon(e.value, color: draft.icon == e.key ? Color(draft.color) : cs.onSurfaceVariant),
                ),
              ),
          ]),
          const SizedBox(height: 24),
          SizedBox(
            height: 56,
            child: FilledButton(
              onPressed: () {
                if (ctl.text.trim().isEmpty) return;
                draft.name = ctl.text.trim();
                Navigator.pop(ctx, draft);
              },
              child: const Text('Save', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      );
    }),
  );
}

Future<String?> _pickReplacement(BuildContext context, String what, int count, List<(String, String)> options) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('$count expenses use this $what. Move them to:',
              style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        for (final o in options)
          ListTile(leading: const Icon(Icons.arrow_forward_rounded), title: Text(o.$2), onTap: () => Navigator.pop(ctx, o.$1)),
      ]),
    ),
  );
}

// ============================================================ CATEGORIES

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});

  Future<void> _edit(BuildContext context, SpendCategory? c) async {
    final store = context.read<FinanceStore>();
    final d = await _editItem(
      context,
      title: c == null ? 'New category' : 'Edit category',
      draft: _ItemDraft(c?.name ?? '', c?.color ?? kSwatches[store.categories.length % kSwatches.length], c?.icon ?? 'category',
          c?.type ?? SpendType.want),
    );
    if (d == null) return;
    await store.saveCategory(c == null
        ? SpendCategory(id: newId(), name: d.name, type: d.type!, color: d.color, icon: d.icon, order: store.categories.length)
        : c.copyWith(name: d.name, type: d.type, color: d.color, icon: d.icon));
  }

  Future<void> _delete(BuildContext context, SpendCategory c) async {
    final store = context.read<FinanceStore>();
    // Keep at least one category: without one the Add sheet has nothing to
    // pick and imports can't be sorted (security audit #10).
    if (store.categories.length <= 1) {
      toast(context, 'Keep at least one category. Add another before deleting this one.');
      return;
    }
    final used = store.usageOfCategory(c.id);
    if (used > 0) {
      final others = store.categories.where((x) => x.id != c.id).toList();
      if (others.isEmpty) {
        toast(context, 'Add another category first');
        return;
      }
      final to = await _pickReplacement(context, 'category', used, [for (final o in others) (o.id, o.name)]);
      if (to == null) return;
      await store.reassignCategory(c.id, others.firstWhere((o) => o.id == to));
    } else if (context.mounted && !await confirm(context, title: 'Delete "${c.name}"?', message: 'No expenses use it.')) {
      return;
    }
    await store.deleteCategory(c);
    if (context.mounted) toast(context, 'Deleted ${c.name}', actionLabel: 'Undo', onAction: () => store.saveCategory(c));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Category'),
      ),
      body: ReorderableListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 120),
        itemCount: store.categories.length,
        onReorderItem: (from, to) async {
          final list = [...store.categories];
          list.insert(to, list.removeAt(from));
          for (var i = 0; i < list.length; i++) {
            if (list[i].order != i) await store.saveCategory(list[i].copyWith(order: i));
          }
        },
        itemBuilder: (context, i) {
          final c = store.categories[i];
          return Padding(
            key: ValueKey(c.id),
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                leading: IconBadge(icon: AppIcons.of(c.icon), color: Color(c.color)),
                title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${c.type.label} · ${store.usageOfCategory(c.id)} expenses',
                    style: TextStyle(color: typeColor(c.type, cs))),
                onTap: () => _edit(context, c),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _delete(context, c)),
                  ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ========================================================= PAYMENT MODES

class PaymentModesScreen extends StatelessWidget {
  const PaymentModesScreen({super.key});

  Future<void> _edit(BuildContext context, PaymentMode? m) async {
    final store = context.read<FinanceStore>();
    final d = await _editItem(
      context,
      title: m == null ? 'New payment mode' : 'Edit payment mode',
      draft: _ItemDraft(m?.name ?? '', m?.color ?? kSwatches[(store.paymentModes.length + 5) % kSwatches.length], m?.icon ?? 'wallet', null),
    );
    if (d == null) return;
    await store.savePaymentMode(m == null
        ? PaymentMode(id: newId(), name: d.name, color: d.color, icon: d.icon, order: store.paymentModes.length)
        : m.copyWith(name: d.name, color: d.color, icon: d.icon));
  }

  Future<void> _delete(BuildContext context, PaymentMode m) async {
    final store = context.read<FinanceStore>();
    if (store.paymentModes.length <= 1) {
      toast(context, 'Keep at least one payment mode. Add another before deleting this one.');
      return;
    }
    final used = store.usageOfPaymentMode(m.id);
    if (used > 0) {
      final others = store.paymentModes.where((x) => x.id != m.id).toList();
      if (others.isEmpty) {
        toast(context, 'Add another payment mode first');
        return;
      }
      final to = await _pickReplacement(context, 'payment mode', used, [for (final o in others) (o.id, o.name)]);
      if (to == null) return;
      await store.reassignPaymentMode(m.id, to);
    } else if (context.mounted && !await confirm(context, title: 'Delete "${m.name}"?', message: 'No expenses use it.')) {
      return;
    }
    await store.deletePaymentMode(m);
    if (context.mounted) toast(context, 'Deleted ${m.name}', actionLabel: 'Undo', onAction: () => store.savePaymentMode(m));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<FinanceStore>();
    return Scaffold(
      appBar: AppBar(title: const Text('Payment modes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, null),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Payment mode'),
      ),
      body: ReorderableListView.builder(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 120),
        itemCount: store.paymentModes.length,
        onReorderItem: (from, to) async {
          final list = [...store.paymentModes];
          list.insert(to, list.removeAt(from));
          for (var i = 0; i < list.length; i++) {
            if (list[i].order != i) await store.savePaymentMode(list[i].copyWith(order: i));
          }
        },
        itemBuilder: (context, i) {
          final m = store.paymentModes[i];
          return Padding(
            key: ValueKey(m.id),
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                leading: IconBadge(icon: AppIcons.of(m.icon), color: Color(m.color)),
                title: Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${store.usageOfPaymentMode(m.id)} expenses'),
                onTap: () => _edit(context, m),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _delete(context, m)),
                  ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}
