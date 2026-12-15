import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../ai/assistant.dart';
import '../../ai/tools/query_tool.dart';
import '../../data/seed.dart' show newId;
import '../../logic/insights_engine.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../design/motion.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../format.dart';
import '../../split/split_models.dart';
import '../../split/split_store.dart';
import '../screens/transaction_editor.dart';
import '../split/bill_editor_screen.dart';
import '../split/request_sheet.dart';
import 'common.dart';

/// One message in the Ask Penny chat.
class ChatItemView extends StatelessWidget {
  const ChatItemView({super.key, required this.item});
  final ChatItem item;

  @override
  Widget build(BuildContext context) {
    return switch (item) {
      UserItem(:final text) => _UserBubble(text),
      TextItem(:final text, :final byModel) => _PennyRow(child: _Bubble(text: text, ai: byModel)),
      AnswerItem() => _PennyRow(child: _AnswerCard(item as AnswerItem)),
      DraftItem() => _PennyRow(child: _DraftCard(item as DraftItem)),
      AdviceItem() => _PennyRow(child: _AdviceCard(item as AdviceItem)),
      PlanItem() => _PennyRow(child: _PlanCard(item as PlanItem)),
      DeleteItem() => _PennyRow(child: _DeleteCard(item as DeleteItem)),
      SplitBillItem() => _PennyRow(child: _SplitCard(item as SplitBillItem)),
      SettleItem() => _PennyRow(child: _SettleCard(item as SettleItem)),
      GroupItem() => _PennyRow(child: _GroupCard(item as GroupItem)),
      RequestItem() => _PennyRow(child: _RequestCard(item as RequestItem)),
    };
  }
}

double _maxBubble(BuildContext context) => math.min(560, MediaQuery.sizeOf(context).width * .86);

class _UserBubble extends StatelessWidget {
  const _UserBubble(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Align(
      alignment: Alignment.centerRight,
      child: Rise(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: _maxBubble(context) * .9),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: BoxDecoration(
              color: t.accentSoft,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(20),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(6),
              ),
            ),
            child: SelectableText(text, style: MtText.bodyLarge(t.accentInk)),
          ),
        ),
      ),
    );
  }
}

/// Penny's avatar next to her message.
class _PennyRow extends StatelessWidget {
  const _PennyRow({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Rise(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const ExcludeSemantics(child: Penny(mood: PennyMood.happy, size: 32)),
          const SizedBox(width: 8),
          Flexible(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: _maxBubble(context)), child: child)),
        ]),
      ),
    );
  }
}

BoxDecoration _cardBox(MtColors t, {Color? border}) => BoxDecoration(
      color: t.surface,
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(6),
        topRight: Radius.circular(20),
        bottomLeft: Radius.circular(20),
        bottomRight: Radius.circular(20),
      ),
      border: border == null ? null : Border.all(color: border, width: 1.5),
    );

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, this.ai = false});
  final String text;
  final bool ai;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: _cardBox(t),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SelectableText(text, style: MtText.bodyLarge(t.ink)),
        if (ai) const _AiFootnote(),
      ]),
    );
  }
}

/// The one-line reminder under answers and advice.
class _AiFootnote extends StatelessWidget {
  const _AiFootnote({this.advice = false});
  final bool advice;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.auto_awesome_rounded, size: 14, color: t.muted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            advice ? 'AI-generated. May be wrong. General budgeting tips, not financial advice.' : 'AI-generated. May be wrong; check the numbers.',
            style: MtText.axis(t.muted),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- answers

class _AnswerCard extends StatelessWidget {
  const _AnswerCard(this.item);
  final AnswerItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final r = item.result;
    final store = context.read<FinanceStore>();
    final sym = store.settings.currencySymbol;
    final color = r.over ? t.coral : t.accent;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardBox(t),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(r.headline, style: MtText.headline(r.over ? t.coral : t.ink)),
        ),
        Text(r.caption, style: MtText.subtitle(t.muted)),
        if (r.progress != null) ...[
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: r.progress!.clamp(0, 1).toDouble(),
              minHeight: 10,
              backgroundColor: t.track,
              color: color,
            ),
          ),
        ],
        if (r.bars.isNotEmpty) ...[
          const SizedBox(height: 12),
          _MiniBars(bars: r.bars, symbol: sym),
        ],
        const SizedBox(height: 12),
        SelectableText(item.text, style: MtText.bodyLarge(t.ink)),
        _AiFootnote(advice: false),
      ]),
    );
  }
}

class _MiniBars extends StatelessWidget {
  const _MiniBars({required this.bars, required this.symbol});
  final List<AnswerBar> bars;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final ratios = bars.every((b) => b.value <= 3);
    final max = bars.map((b) => b.value).fold(0.0, math.max);
    return Column(children: [
      for (final b in bars)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            SizedBox(width: 96, child: Text(b.label, style: MtText.small(t.ink), overflow: TextOverflow.ellipsis)),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratios ? b.value.clamp(0, 1).toDouble() : (max <= 0 ? 0 : b.value / max),
                  minHeight: 8,
                  backgroundColor: t.track,
                  color: ratios && b.value > 1 ? t.coral : (b.color != null ? Color(b.color!) : t.accent),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 56,
              child: Text(ratios ? '${(b.value * 100).round()}%' : shortMoney(symbol, b.value),
                  style: MtText.barValue(t.muted), textAlign: TextAlign.right),
            ),
          ]),
        ),
    ]);
  }
}

// ------------------------------------------------------------ expense draft

class _DraftCard extends StatelessWidget {
  const _DraftCard(this.item);
  final DraftItem item;

  Future<void> _pickCategory(BuildContext context) async {
    final store = context.read<FinanceStore>();
    final t = context.mt;
    final c = await showModalBottomSheet<SpendCategory>(
      context: context,
      showDragHandle: true,
      backgroundColor: t.sheet,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final c in store.categories)
            ListTile(
              leading: CircleAvatar(radius: 8, backgroundColor: Color(c.color)),
              title: Text(c.name, style: MtText.rowTitle(t.ink)),
              subtitle: Text(c.type.label, style: MtText.subtitle(t.muted)),
              selected: c.id == item.draft.category.id,
              onTap: () => Navigator.pop(ctx, c),
            ),
        ]),
      ),
    );
    if (c != null && context.mounted) {
      item.draft
        ..category = c
        ..categoryUnsure = false;
      context.read<AssistantStore>().refresh();
    }
  }

  Future<void> _pickMode(BuildContext context) async {
    final store = context.read<FinanceStore>();
    final t = context.mt;
    final m = await showModalBottomSheet<PaymentMode>(
      context: context,
      showDragHandle: true,
      backgroundColor: t.sheet,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final m in store.paymentModes)
            ListTile(
              title: Text(m.name, style: MtText.rowTitle(t.ink)),
              selected: m.id == item.draft.mode.id,
              onTap: () => Navigator.pop(ctx, m),
            ),
        ]),
      ),
    );
    if (m != null && context.mounted) {
      item.draft
        ..mode = m
        ..modeUnsure = false;
      context.read<AssistantStore>().refresh();
    }
  }

  Future<void> _pickDate(BuildContext context) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: item.draft.date,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (d != null && context.mounted) {
      item.draft.date = d;
      context.read<AssistantStore>().refresh();
    }
  }

  Future<void> _edit(BuildContext context) async {
    final store = context.read<FinanceStore>();
    final a = context.read<AssistantStore>();
    final d = item.draft;
    final before = store.expenses.length;
    final draft = d.toExpense(newId());
    if (d.existing != null) {
      await showExpenseEditor(context, expense: draft);
      final now = store.expenses.where((e) => e.id == d.existing!.id).firstOrNull;
      if (now != null && (now.amount != d.existing!.amount || now.description != d.existing!.description || now.categoryId != d.existing!.categoryId)) {
        a.markDone(item, 'Updated in the editor.');
      }
    } else {
      await showExpenseEditor(context, template: draft);
      if (store.expenses.length > before) a.markDone(item, 'Saved from the editor.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    context.watch<AssistantStore>();
    final fmt = Fmt(store.settings.currencySymbol);
    final d = item.draft;
    final color = t.bucket(d.category.type);
    final pending = item.state == CardState.pending;

    if (item.state == CardState.done) {
      return _Bubble(text: item.savedText ?? 'Saved.');
    }
    if (item.state == CardState.cancelled) {
      return Opacity(
        opacity: .6,
        child: _Bubble(text: 'Not saved: ${fmt.money(d.amount)} for ${d.description}.'),
      );
    }

    Widget field(String label, String value, {required bool unsure, required VoidCallback onTap, IconData? icon}) => MtPress(
          semanticLabel: '$label: $value${unsure ? ', please check' : ''}. Tap to change',
          onTap: pending ? onTap : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: unsure ? t.tint(t.want) : t.bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: unsure ? t.want : t.track, width: unsure ? 1.5 : 1),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 15, color: t.muted), const SizedBox(width: 5)],
              Flexible(child: Text(value, style: MtText.chip(t.ink), overflow: TextOverflow.ellipsis)),
              if (unsure) ...[const SizedBox(width: 4), Icon(Icons.help_outline_rounded, size: 15, color: t.want)],
            ]),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardBox(t, border: color.withValues(alpha: .5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(d.existing != null ? 'Change this expense?' : 'Add this expense?', style: MtText.subtitle(t.muted)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(fmt.money(d.amount), style: MtText.title(t.ink)),
        ),
        Text(d.description, style: MtText.rowTitle(t.ink)),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          field('Category', d.category.name, unsure: d.categoryUnsure, onTap: () => _pickCategory(context), icon: Icons.label_outline_rounded),
          field('Paid by', d.mode.name, unsure: d.modeUnsure, onTap: () => _pickMode(context), icon: Icons.payments_outlined),
          field('Date', relativeDay(d.date), unsure: false, onTap: () => _pickDate(context), icon: Icons.event_outlined),
        ]),
        if (d.categoryUnsure || d.modeUnsure) ...[
          const SizedBox(height: 8),
          Text('Orange fields are my best guess. Tap to change.', style: MtText.axis(t.muted)),
        ],
        const SizedBox(height: 14),
        Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
          TextButton(onPressed: () => context.read<AssistantStore>().cancel(item), child: const Text('Cancel')),
          OutlinedButton(onPressed: () => _edit(context), child: const Text('Edit')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
            onPressed: () async {
              HapticFeedback.mediumImpact();
              try {
                await context.read<AssistantStore>().saveDraft(item);
              } catch (_) {
                if (context.mounted) toast(context, "Couldn't save that expense.");
              }
            },
            child: Text(d.existing != null ? 'Update' : 'Save'),
          ),
        ]),
      ]),
    );
  }
}

// ------------------------------------------------------------------ advice

class _AdviceCard extends StatelessWidget {
  const _AdviceCard(this.item);
  final AdviceItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final fmt = Fmt(context.read<FinanceStore>().settings.currencySymbol);
    final f = item.findings;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardBox(t),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(item.byModel ? item.text : "Here's what I found", style: item.byModel ? MtText.bodyLarge(t.ink) : MtText.section(t.ink)),
        const SizedBox(height: 10),
        for (var i = 0; i < f.length; i++) _FindingRow(n: i + 1, finding: f[i], fmt: fmt),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.tonal(
            onPressed: () => context.read<AssistantStore>().planFromAdvice(),
            child: const Text('Make this a plan'),
          ),
        ),
        const _AiFootnote(advice: true),
      ]),
    );
  }
}

class _FindingRow extends StatelessWidget {
  const _FindingRow({required this.n, required this.finding, required this.fmt});
  final int n;
  final Finding finding;
  final Fmt fmt;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: t.accentSoft, shape: BoxShape.circle),
          child: Text('$n', style: MtText.barValue(t.accentInk)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(finding.action, style: MtText.rowTitle(t.ink)),
            const SizedBox(height: 2),
            Text(finding.fact, style: MtText.subtitle(t.muted)),
            if (finding.saving >= 50) ...[
              const SizedBox(height: 4),
              Text('≈ ${fmt.money(finding.saving.roundToDouble())} a month saved', style: MtText.bodyBold(t.save)),
            ],
          ]),
        ),
      ]),
    );
  }
}

// -------------------------------------------------------------------- plan

class _PlanCard extends StatefulWidget {
  const _PlanCard(this.item);
  final PlanItem item;

  @override
  State<_PlanCard> createState() => _PlanCardState();
}

class _PlanCardState extends State<_PlanCard> {
  bool _adjust = false;
  double? _target;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final store = context.watch<FinanceStore>();
    final a = context.watch<AssistantStore>();
    final fmt = Fmt(store.settings.currencySymbol);
    final item = widget.item;
    final p = item.plan;
    final saving = store.categories.where((c) => c.type == SpendType.saving).firstOrNull;
    final salary = store.summary(p.start).budget.salary;

    if (item.state == CardState.done) {
      return _Bubble(text: 'Plan on! Your weekly limit is now ${fmt.money(p.newWeeklyLimit)}. I\'ll track your caps on Home until ${relativeDay(p.end.subtract(const Duration(days: 1)))}.');
    }
    if (item.state == CardState.cancelled) {
      return Opacity(opacity: .6, child: _Bubble(text: 'No problem. Ask me again whenever you want a plan.'));
    }

    final rows = p.caps.where((c) => c.cut >= 10).toList();
    final max = math.max(1000.0, (salary * .5 / 500).floor() * 500.0);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardBox(t, border: t.save.withValues(alpha: .5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(item.text, style: MtText.body(t.muted)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(fmt.money(p.achievable), style: MtText.title(t.save)),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('to put aside', style: MtText.small(t.muted)),
          ),
        ]),
        if (p.shortOfTarget) Text('You asked for ${fmt.money(p.target)}.', style: MtText.subtitle(t.want)),
        const SizedBox(height: 12),
        if (rows.isNotEmpty) ...[
          Text('New caps', style: MtText.bodyBold(t.ink)),
          const SizedBox(height: 6),
          for (final c in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text(store.category(c.categoryId)?.name ?? 'Category', style: MtText.small(t.ink), overflow: TextOverflow.ellipsis)),
                Text(shortMoney(fmt.symbol, c.forecast), style: MtText.small(t.muted).copyWith(decoration: TextDecoration.lineThrough)),
                Icon(Icons.arrow_right_alt_rounded, size: 18, color: t.muted),
                Text(shortMoney(fmt.symbol, c.cap), style: MtText.amount(t.ink)),
              ]),
            ),
          const SizedBox(height: 10),
        ] else
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('No cuts needed: at your usual pace this fits your budget.', style: MtText.small(t.muted)),
          ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _Stat(label: 'Daily allowance', value: fmt.money(p.dailyAllowance)),
          _Stat(label: 'Weekly limit', value: fmt.money(p.newWeeklyLimit)),
        ]),
        const SizedBox(height: 12),
        for (final s in p.actions)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.check_circle_outline_rounded, size: 16, color: t.save),
              const SizedBox(width: 6),
              Expanded(child: Text(s, style: MtText.small(t.ink))),
            ]),
          ),
        if (saving != null && p.reserveNow > 0)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: item.logReserve,
            onChanged: (v) => setState(() => item.logReserve = v ?? false),
            title: Text('Also log ${fmt.money(p.reserveNow)} to ${saving.name} now', style: MtText.small(t.ink)),
          ),
        if (_adjust) ...[
          Text('Target: ${fmt.money(_target ?? p.target)}', style: MtText.bodyBold(t.ink)),
          Slider(
            min: 500,
            max: max,
            divisions: math.max(1, ((max - 500) / 500).round()),
            value: (_target ?? p.target).clamp(500, max).toDouble(),
            label: fmt.money(_target ?? p.target),
            onChanged: (v) => setState(() => _target = v),
            onChangeEnd: (v) => a.adjustPlan(item, v),
          ),
        ],
        const SizedBox(height: 6),
        Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
          TextButton(onPressed: () => a.cancel(item), child: const Text('Not now')),
          OutlinedButton(onPressed: () => setState(() => _adjust = !_adjust), child: Text(_adjust ? 'Done' : 'Adjust')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: t.save, foregroundColor: Colors.white),
            onPressed: p.achievable <= 0
                ? null
                : () async {
                    HapticFeedback.mediumImpact();
                    try {
                      await a.applyPlan(item);
                    } catch (_) {
                      if (context.mounted) toast(context, "Couldn't apply the plan.");
                    }
                  },
            child: const Text('Apply plan'),
          ),
        ]),
        const _AiFootnote(advice: true),
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: MtText.axis(t.muted)),
        Text(value, style: MtText.amount(t.ink)),
      ]),
    );
  }
}

// ------------------------------------------------------------------ delete

class _DeleteCard extends StatelessWidget {
  const _DeleteCard(this.item);
  final DeleteItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final a = context.watch<AssistantStore>();
    final fmt = Fmt(context.read<FinanceStore>().settings.currencySymbol);
    final e = item.expense;
    return switch (item.state) {
      CardState.done => _Bubble(text: 'Deleted ${fmt.money(e.amount)} for ${e.description}.'),
      CardState.cancelled => Opacity(opacity: .6, child: _Bubble(text: 'Kept ${fmt.money(e.amount)} for ${e.description}.')),
      CardState.pending => Container(
          padding: const EdgeInsets.all(16),
          decoration: _cardBox(t, border: t.coral.withValues(alpha: .5)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Delete your last expense?', style: MtText.subtitle(t.muted)),
            const SizedBox(height: 4),
            Text('${fmt.money(e.amount)} · ${e.description}', style: MtText.section(t.ink)),
            Text(relativeDay(e.date), style: MtText.small(t.muted)),
            const SizedBox(height: 12),
            Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
              TextButton(onPressed: () => a.cancel(item), child: const Text('Keep')),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: t.coral, foregroundColor: Colors.white),
                onPressed: () => a.confirmDelete(item),
                child: const Text('Delete'),
              ),
            ]),
          ]),
        ),
    };
  }
}

// ------------------------------------------------------------------ split

String _rs(BuildContext context, int paise) => rupees(paise, symbol: context.read<FinanceStore>().settings.currencySymbol);

class _SplitCard extends StatelessWidget {
  const _SplitCard(this.item);
  final SplitBillItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final a = context.watch<AssistantStore>();
    final sp = context.watch<SplitStore>();
    final b = item.bill;
    String name(String id) => item.newNames[id] ?? sp.nameOf(id);
    final payer = b.payers.keys.map(name).join(' & ');
    switch (item.state) {
      case CardState.done:
        return _Bubble(text: 'Saved ${b.title}: ${_rs(context, b.totalPaise)} split ${b.owed.length} ways.'
            '${b.owedBy(kMe) > 0 ? ' Your share of ${_rs(context, b.owedBy(kMe))} is in your budget.' : ''}');
      case CardState.cancelled:
        return Opacity(opacity: .6, child: _Bubble(text: 'Cancelled the ${b.title} split.'));
      case CardState.pending:
        return Container(
          padding: const EdgeInsets.all(16),
          decoration: _cardBox(t, border: t.accent.withValues(alpha: .4)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Split ${b.title}', style: MtText.subtitle(t.muted)),
            const SizedBox(height: 2),
            Text(_rs(context, b.totalPaise), style: MtText.section(t.ink)),
            Text('$payer paid · split equally${b.groupId == null ? '' : ' · ${sp.group(b.groupId)?.name ?? ''}'}', style: MtText.small(t.muted)),
            const SizedBox(height: 10),
            for (final e in b.owed.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      '${name(e.key)}${item.newNames.containsKey(e.key) ? '  (new)' : ''}',
                      style: MtText.body(item.newNames.containsKey(e.key) ? t.want : t.ink),
                    ),
                  ),
                  Text(_rs(context, e.value), style: MtText.bodyBold(t.ink)),
                ]),
              ),
            if (item.error != null) Text(item.error!, style: MtText.small(t.coral)),
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
              TextButton(onPressed: () => a.cancel(item), child: const Text('Cancel')),
              if (item.newNames.isEmpty)
                OutlinedButton(
                  onPressed: () {
                    a.cancel(item);
                    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BillEditorScreen(bill: b)));
                  },
                  child: const Text('Edit'),
                ),
              FilledButton(onPressed: () => a.saveSplit(item), child: const Text('Save split')),
            ]),
          ]),
        );
    }
  }
}

class _SettleCard extends StatelessWidget {
  const _SettleCard(this.item);
  final SettleItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final a = context.watch<AssistantStore>();
    final sp = context.watch<SplitStore>();
    final text = item.from == kMe
        ? 'You paid ${sp.nameOf(item.to)} ${_rs(context, item.paise)}'
        : '${sp.nameOf(item.from)} paid you ${_rs(context, item.paise)}';
    return switch (item.state) {
      CardState.done => _Bubble(text: 'Recorded: $text. ${() {
          final left = sp.balances[item.from == kMe ? item.to : item.from] ?? 0;
          return left == 0 ? 'You two are settled up. 🎉' : (left > 0 ? '${sp.nameOf(item.from == kMe ? item.to : item.from)} still owes you ${_rs(context, left)}.' : 'You still owe ${_rs(context, -left)}.');
        }()}'),
      CardState.cancelled => Opacity(opacity: .6, child: _Bubble(text: 'Not recorded.')),
      CardState.pending => Container(
          padding: const EdgeInsets.all(16),
          decoration: _cardBox(t, border: t.save.withValues(alpha: .5)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Settle up', style: MtText.subtitle(t.muted)),
            const SizedBox(height: 2),
            Text(text, style: MtText.section(t.ink)),
            Text('by ${item.method.label}', style: MtText.small(t.muted)),
            const SizedBox(height: 12),
            Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
              TextButton(onPressed: () => a.cancel(item), child: const Text('Cancel')),
              FilledButton(onPressed: () => a.confirmSettle(item), child: const Text('Record payment')),
            ]),
          ]),
        ),
    };
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard(this.item);
  final GroupItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final a = context.watch<AssistantStore>();
    return switch (item.state) {
      CardState.done => _Bubble(text: 'Created ${item.name} with ${item.people.join(', ')}. Add bills to it from Split.'),
      CardState.cancelled => Opacity(opacity: .6, child: _Bubble(text: 'No group created.')),
      CardState.pending => Container(
          padding: const EdgeInsets.all(16),
          decoration: _cardBox(t, border: t.accent.withValues(alpha: .4)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('New group', style: MtText.subtitle(t.muted)),
            Text(item.name, style: MtText.section(t.ink)),
            Text('You, ${item.people.join(', ')}', style: MtText.small(t.muted)),
            const SizedBox(height: 12),
            Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
              TextButton(onPressed: () => a.cancel(item), child: const Text('Cancel')),
              FilledButton(onPressed: () => a.createGroup(item), child: const Text('Create group')),
            ]),
          ]),
        ),
    };
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard(this.item);
  final RequestItem item;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    final name = sp.nameOf(item.friendId);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardBox(t),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$name owes you ${_rs(context, item.paise)}', style: MtText.section(t.ink)),
        const SizedBox(height: 4),
        Text('Pick a tone and send a friendly request with a UPI pay link. Nothing is sent until you choose.', style: MtText.small(t.muted)),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: () => showRequestSheet(context, item.friendId, item.paise),
            icon: const Icon(Icons.send_rounded),
            label: const Text('Write request'),
          ),
        ),
      ]),
    );
  }
}
