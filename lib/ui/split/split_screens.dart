import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../split/balances.dart';
import '../../split/split_models.dart';
import '../../split/split_store.dart';
import '../../state/finance_store.dart';
import '../design/motion.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../format.dart';
import '../screens/assistant_screen.dart';
import '../widgets/common.dart';
import 'bill_editor_screen.dart';
import 'request_sheet.dart';
import 'split_widgets.dart';

void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

/// The Split tab: balances, groups, friends and the + Split button.
class SplitHomeScreen extends StatelessWidget {
  const SplitHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    final bal = sp.balances;
    final stale = bal.keys.any((id) => sp.daysOpenWith(id) > 14);
    final mood = bal.isEmpty ? PennyMood.happy : (stale ? PennyMood.worried : PennyMood.cheer);
    final bottom = MediaQuery.paddingOf(context).bottom;

    return ListView(
      padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, 120 + bottom),
      children: [
        Row(children: [
          Expanded(child: Semantics(header: true, child: Text('Split', style: MtText.headline(t.ink)))),
          IconButton(tooltip: 'History', onPressed: () => _push(context, const SplitHistoryScreen()), icon: const Icon(Icons.history_rounded)),
          IconButton(tooltip: 'Your name & UPI id', onPressed: () => _meDialog(context), icon: const Icon(Icons.badge_outlined)),
        ]),
        const SizedBox(height: 8),
        // ------------------------------------------------- balance hero
        Rise(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(24)),
            child: Row(children: [
              Penny(mood: mood, size: 72),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (bal.isEmpty)
                    Text(sp.isEmpty ? 'Split bills with friends, free and unlimited.' : 'Everyone is settled up. 🎉', style: MtText.bodyBold(t.accentInk))
                  else ...[
                    Text("You'll get", style: MtText.small(t.accentInk)),
                    Text(money(context, sp.toGet), style: MtText.title(t.save)),
                    const SizedBox(height: 4),
                    Text('You owe ${money(context, sp.toPay)}', style: MtText.bodyBold(sp.toPay > 0 ? t.coral : t.accentInk)),
                  ],
                  if (stale) Text('Some debts are over 2 weeks old.', style: MtText.small(t.accentInk)),
                ]),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: () => _push(context, const BillEditorScreen()),
            icon: const Icon(Icons.call_split_rounded),
            label: const Text('Split a bill'),
          ),
          OutlinedButton.icon(
            onPressed: () => _push(context, const BillEditorScreen(scan: true)),
            icon: const Icon(Icons.document_scanner_outlined),
            label: const Text('Scan receipt'),
          ),
          OutlinedButton.icon(
            onPressed: () => openAssistant(context, prefill: 'Split '),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            label: const Text('Ask Penny'),
          ),
        ]),

        // ------------------------------------------------------ groups
        SplitSection('Groups', action: TextButton.icon(onPressed: () => newGroupDialog(context), icon: const Icon(Icons.add_rounded), label: const Text('New'))),
        if (sp.groups.isEmpty)
          SplitCard(
            onTap: () => newGroupDialog(context),
            child: Text('Make a group for a trip, your flat or office lunches.', style: MtText.body(t.muted)),
          ),
        for (final g in sp.groups)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SplitCard(
              onTap: () => _push(context, GroupScreen(groupId: g.id)),
              child: Row(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(color: t.tint(t.accent), borderRadius: BorderRadius.circular(14)),
                  alignment: Alignment.center,
                  child: Text(g.emoji, style: const TextStyle(fontSize: 24)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(g.name, style: MtText.rowTitle(t.ink)),
                    Text('${g.members.length} people · ${sp.billsIn(g.id).length} bills', style: MtText.small(t.muted)),
                  ]),
                ),
                BalanceText(sp.groupNet(g.id), view: BalanceView.mine, style: MtText.small(t.ink).copyWith(fontWeight: FontWeight.w700)),
              ]),
            ),
          ),

        // ----------------------------------------------------- friends
        SplitSection('Friends', action: TextButton.icon(onPressed: () => addFriendDialog(context), icon: const Icon(Icons.person_add_alt_rounded), label: const Text('Add'))),
        if (sp.friends.isEmpty) SplitCard(child: Text('Add the people you share costs with. Only names are needed.', style: MtText.body(t.muted))),
        if (sp.friends.isNotEmpty)
          SplitCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final f in [...sp.friends]..sort((a, b) => (bal[b.id] ?? 0).abs().compareTo((bal[a.id] ?? 0).abs())))
                ListTile(
                  leading: Avatar(id: f.id),
                  title: Text(f.name),
                  subtitle: sp.daysOpenWith(f.id) > 14 ? Text('open for ${sp.daysOpenWith(f.id)} days') : null,
                  trailing: BalanceText(bal[f.id] ?? 0, view: BalanceView.friend, style: MtText.small(t.ink).copyWith(fontWeight: FontWeight.w700)),
                  onTap: () => _push(context, FriendScreen(friendId: f.id)),
                ),
            ]),
          ),

        // ------------------------------------------------ recent bills
        if (sp.billsIn(null).isNotEmpty) ...[
          const SplitSection('Bills without a group'),
          for (final b in sp.billsIn(null).take(10)) _BillTile(b),
          if (sp.outstanding(null).isNotEmpty) ...[
            const SizedBox(height: 4),
            for (final tr in sp.outstanding(null)) _TransferTile(tr),
          ],
        ],
      ],
    );
  }
}

Future<void> _meDialog(BuildContext context) async {
  final sp = context.read<SplitStore>();
  final name = TextEditingController(text: sp.myName);
  final upi = TextEditingController(text: sp.myUpi ?? '');
  String? err;
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('You, in Split'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, maxLength: 40, decoration: const InputDecoration(labelText: 'Your name on requests')),
          TextField(
            controller: upi,
            autocorrect: false,
            keyboardType: TextInputType.emailAddress,
            decoration: InputDecoration(labelText: 'Your UPI id', hintText: 'name@okhdfc', errorText: err),
          ),
          const SizedBox(height: 6),
          const Text('Used only in pay links you choose to send. Penny never asks for a UPI PIN.'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (upi.text.trim().isNotEmpty && !isValidUpi(upi.text)) {
                set(() => err = 'Looks like name@bank');
                return;
              }
              await sp.setMe(name: name.text, upi: upi.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

const _emojis = ['👥', '🏖️', '🏠', '🍕', '✈️', '🎉', '💼', '🚗', '⛰️', '🎬', '☕', '🏏'];

Future<void> newGroupDialog(BuildContext context, {SplitGroup? edit}) async {
  final sp = context.read<SplitStore>();
  final name = TextEditingController(text: edit?.name ?? '');
  var emoji = edit?.emoji ?? _emojis.first;
  final members = <String>{...?edit?.members.where((m) => m != kMe)};
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final t = ctx.mt;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(edit == null ? 'New group' : 'Edit group', style: MtText.section(t.ink)),
                const SizedBox(height: 12),
                TextField(controller: name, maxLength: 40, autofocus: edit == null, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name', hintText: 'Goa Trip')),
                Wrap(spacing: 6, children: [
                  for (final e in _emojis)
                    ChoiceChip(label: Text(e, style: const TextStyle(fontSize: 18)), selected: emoji == e, onSelected: (_) => set(() => emoji = e)),
                ]),
                const SizedBox(height: 12),
                Text('Members', style: MtText.bodyBold(t.ink)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  PersonChip(id: kMe, selected: true, onTap: () {}),
                  for (final f in sp.friends)
                    PersonChip(id: f.id, selected: members.contains(f.id), onTap: () => set(() => members.contains(f.id) ? members.remove(f.id) : members.add(f.id))),
                  ActionChip(
                    avatar: const Icon(Icons.person_add_alt_rounded, size: 18),
                    label: const Text('Add person'),
                    onPressed: () async {
                      final f = await addFriendDialog(ctx);
                      if (f != null) set(() => members.add(f.id));
                    },
                  ),
                ]),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: () async {
                    if (name.text.trim().isEmpty || members.isEmpty) {
                      toast(ctx, 'Give it a name and pick at least one friend.');
                      return;
                    }
                    if (edit == null) {
                      await sp.addGroup(name.text, emoji, members.toList());
                    } else {
                      await sp.updateGroup(edit.copyWith(name: name.text.trim(), emoji: emoji, members: {kMe, ...members, ...edit.members}.toList()));
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: Text(edit == null ? 'Create group' : 'Save'),
                ),
              ]),
            ),
          ),
        );
      },
    ),
  );
}

class _BillTile extends StatelessWidget {
  const _BillTile(this.b);
  final Bill b;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.read<SplitStore>();
    final mine = b.paidBy(kMe) - b.owedBy(kMe);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(color: t.surface, borderRadius: BorderRadius.circular(12)),
        alignment: Alignment.center,
        child: Text('${b.date.day}', style: MtText.bodyBold(t.ink)),
      ),
      title: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${b.payers.keys.map(sp.nameOf).join(' & ')} paid ${money(context, b.totalPaise)}'),
      trailing: mine == 0
          ? Text('not involved', style: MtText.small(t.muted))
          : Text(mine > 0 ? 'you lent\n${money(context, mine)}' : 'you borrowed\n${money(context, -mine)}',
              textAlign: TextAlign.right, style: MtText.small(mine > 0 ? t.save : t.coral)),
      onTap: () => _push(context, BillEditorScreen(bill: b)),
    );
  }
}

class _TransferTile extends StatelessWidget {
  const _TransferTile(this.tr, {this.groupId});
  final Transfer tr;
  final String? groupId;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.read<SplitStore>();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SplitCard(
        onTap: () => showSettleSheet(context, tr, groupId: groupId),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Avatar(id: tr.from, size: 32),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward_rounded, size: 18, color: t.muted)),
          Avatar(id: tr.to, size: 32),
          const SizedBox(width: 12),
          Expanded(child: Text('${sp.nameOf(tr.from)} → ${sp.nameOf(tr.to)}', style: MtText.body(t.ink))),
          Text(money(context, tr.paise), style: MtText.amount(tr.to == kMe ? t.save : (tr.from == kMe ? t.coral : t.ink))),
          const SizedBox(width: 6),
          Text('Settle', style: MtText.small(t.accent).copyWith(fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}

// -------------------------------------------------------------------- group

class GroupScreen extends StatelessWidget {
  const GroupScreen({super.key, required this.groupId});
  final String groupId;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    final g = sp.group(groupId);
    if (g == null) return const Scaffold(body: Center(child: Text('Group not found')));
    final bills = sp.billsIn(g.id);
    final out = sp.outstanding(g.id);
    final n = nets(bills, sp.settlementsIn(g.id));
    final pw = sp.pairwiseCount(g.id);

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        title: Text('${g.emoji} ${g.name}'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'edit':
                  await newGroupDialog(context, edit: g);
                case 'recap':
                  showRecap(context, g);
                case 'archive':
                  await sp.updateGroup(g.copyWith(archived: !g.archived));
                  if (context.mounted) Navigator.pop(context);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit name & members')),
              const PopupMenuItem(value: 'recap', child: Text('Trip recap')),
              PopupMenuItem(value: 'archive', child: Text(g.archived ? 'Unarchive' : 'Archive group')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _push(context, BillEditorScreen(groupId: g.id)),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add bill'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 120), children: [
            Wrap(spacing: 6, runSpacing: 6, children: [for (final m in g.members) Avatar(id: m, size: 34)]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonalIcon(onPressed: () => showRoulette(context, g), icon: const Text('🎡'), label: const Text('Who pays?')),
              OutlinedButton.icon(onPressed: () => showRecap(context, g), icon: const Icon(Icons.auto_awesome_rounded), label: const Text('Recap')),
            ]),
            SplitSection('Settle up',
                action: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Simplify', style: MtText.small(t.muted)),
                  Switch(value: g.simplify, onChanged: (v) => sp.updateGroup(g.copyWith(simplify: v))),
                ])),
            if (out.isEmpty)
              SplitCard(child: Row(children: [
                const Penny(mood: PennyMood.happy, size: 44),
                const SizedBox(width: 12),
                Expanded(child: Text(bills.isEmpty ? 'No bills yet. Tap Add bill.' : 'Everyone is settled up. 🎉', style: MtText.body(t.ink))),
              ]))
            else ...[
              if (g.simplify && pw > out.length)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Instead of $pw payments → ${out.length}. Simplified so fewer people pay each other; everyone ends up even.', style: MtText.small(t.muted)),
                ),
              for (final tr in out) _TransferTile(tr, groupId: g.id),
            ],
            const SplitSection('Balances'),
            SplitCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final m in g.members)
                  ListTile(
                    dense: true,
                    leading: Avatar(id: m, size: 30),
                    title: Text(sp.nameOf(m)),
                    trailing: BalanceText(n[m] ?? 0, view: m == kMe ? BalanceView.mine : BalanceView.net, style: MtText.small(t.ink).copyWith(fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
            _FairOMeter(g),
            SplitSection('Bills (${bills.length})'),
            for (final b in bills) _BillTile(b),
          ]),
        ),
      ),
    );
  }
}

/// How evenly the group shares paying: "Rahul paid 4 of the last 5 bills".
class _FairOMeter extends StatelessWidget {
  const _FairOMeter(this.g);
  final SplitGroup g;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    final bills = sp.billsIn(g.id);
    if (bills.length < 3) return const SizedBox.shrink();
    final paid = <String, int>{}, used = <String, int>{};
    for (final b in bills) {
      b.payers.forEach((k, v) => paid[k] = (paid[k] ?? 0) + v);
      b.owed.forEach((k, v) => used[k] = (used[k] ?? 0) + v);
    }
    final total = paid.values.fold<int>(0, (a, b) => a + b);
    final last5 = bills.take(5).map((b) => b.payers.entries.reduce((a, b) => a.value >= b.value ? a : b).key).toList();
    final top = {for (final id in last5) id: last5.where((x) => x == id).length}.entries.reduce((a, b) => a.value >= b.value ? a : b);
    // 100 = everyone paid exactly what they used.
    final gap = g.members.fold<int>(0, (s, m) => s + ((paid[m] ?? 0) - (used[m] ?? 0)).abs());
    final score = total == 0 ? 100 : (100 - gap * 50 / total).clamp(0, 100).round();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SplitSection('Fair-o-meter'),
      SplitCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('$score / 100', style: MtText.title(score > 80 ? t.save : (score > 50 ? t.want : t.coral)))),
            Text(score > 80 ? 'Very fair' : (score > 50 ? 'A bit lopsided' : 'Lopsided'), style: MtText.small(t.muted)),
          ]),
          const SizedBox(height: 8),
          BudgetBar(progress: score / 100, height: 8, color: score > 80 ? t.save : (score > 50 ? t.want : t.coral)),
          const SizedBox(height: 8),
          if (top.value >= 3 && last5.length >= 4)
            Text('${top.key == kMe ? 'You have' : '${sp.nameOf(top.key)} has'} paid ${top.value} of the last ${last5.length} bills.', style: MtText.small(t.ink)),
        ]),
      ),
    ]);
  }
}

// ------------------------------------------------------------------- friend

class FriendScreen extends StatelessWidget {
  const FriendScreen({super.key, required this.friendId});
  final String friendId;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    final f = sp.friend(friendId);
    final bal = sp.balances[friendId] ?? 0;
    final bills = sp.bills.where((b) => b.people.contains(friendId)).toList();
    final settles = sp.settlements.where((s) => {s.from, s.to}.contains(friendId)).toList();
    final entries = <(DateTime, Widget)>[
      for (final b in bills) (b.date, _BillTile(b)),
      for (final s in settles)
        (
          s.at,
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: t.tint(t.save), borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.check_rounded, color: t.save),
            ),
            title: Text('${sp.nameOf(s.from)} paid ${s.to == kMe ? 'you' : sp.nameOf(s.to)}'),
            subtitle: Text('${relativeDay(s.at)} · ${s.method.label}'),
            trailing: Text(money(context, s.paise), style: MtText.amount(t.ink)),
          )
        ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(backgroundColor: t.bg, title: Text(f.name), actions: [
        IconButton(tooltip: 'Edit', onPressed: () => addFriendDialog(context, edit: f), icon: const Icon(Icons.edit_outlined)),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
            SplitCard(
              child: Column(children: [
                Avatar(id: friendId, size: 64),
                const SizedBox(height: 10),
                if (bal == 0)
                  Text('All settled up', style: MtText.section(t.ink))
                else
                  Text(bal > 0 ? '${f.name.split(' ').first} owes you ${money(context, bal)}' : 'You owe ${f.name.split(' ').first} ${money(context, -bal)}',
                      style: MtText.section(bal > 0 ? t.save : t.coral), textAlign: TextAlign.center),
                if (f.upi != null) Text(f.upi!, style: MtText.small(t.muted)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                  if (bal > 0) FilledButton.icon(onPressed: () => showRequestSheet(context, friendId, bal), icon: const Icon(Icons.send_rounded), label: const Text('Request')),
                  if (bal < 0) FilledButton.icon(onPressed: () => showSettleSheet(context, Transfer(kMe, friendId, -bal)), icon: const Icon(Icons.currency_rupee_rounded), label: const Text('Pay')),
                  if (bal != 0)
                    OutlinedButton(
                      onPressed: () => showSettleSheet(context, bal > 0 ? Transfer(friendId, kMe, bal) : Transfer(kMe, friendId, -bal)),
                      child: const Text('Mark settled'),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _push(context, BillEditorScreen(bill: null, groupId: null)),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('New bill'),
                  ),
                ]),
              ]),
            ),
            SplitSection('History (${entries.length})'),
            if (entries.isEmpty) Text('Nothing shared yet.', style: MtText.body(t.muted)),
            for (final e in entries) e.$2,
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ history

class SplitHistoryScreen extends StatefulWidget {
  const SplitHistoryScreen({super.key});

  @override
  State<SplitHistoryScreen> createState() => _SplitHistoryScreenState();
}

class _SplitHistoryScreenState extends State<SplitHistoryScreen> {
  String _filter = 'all';
  String _q = '';

  static const _filters = {
    'all': 'All',
    'bill': 'Bills',
    'settled': 'Payments',
    'request': 'Requests',
    'deleted': 'Deleted',
  };

  Future<void> _export() async {
    final csv = context.read<SplitStore>().toCsv();
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(utf8.encode(csv), mimeType: 'text/csv', name: 'penny-split.csv')],
      fileNameOverrides: const ['penny-split.csv'],
      subject: 'Penny split history',
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    final events = sp.events.where((e) {
      final okType = switch (_filter) {
        'bill' => e.type.startsWith('bill_'),
        'settled' => e.type.startsWith('settle'),
        'request' => e.type == 'request_sent',
        'deleted' => e.type == 'bill_deleted',
        _ => true,
      };
      return okType && (_q.isEmpty || e.text.toLowerCase().contains(_q.toLowerCase()));
    }).toList();
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(backgroundColor: t.bg, title: const Text('Split history'), actions: [
        IconButton(tooltip: 'Export CSV', onPressed: _export, icon: const Icon(Icons.file_download_outlined)),
      ]),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search history', isDense: true, border: OutlineInputBorder()),
                onChanged: (v) => setState(() => _q = v.trim()),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                for (final e in _filters.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(label: Text(e.value), selected: _filter == e.key, onSelected: (_) => setState(() => _filter = e.key)),
                  ),
              ]),
            ),
            Expanded(
              child: events.isEmpty
                  ? const EmptyState(icon: Icons.history_rounded, title: 'Nothing here yet', message: 'Bills, payments and requests will show up here.')
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                      itemCount: events.length,
                      itemBuilder: (_, i) {
                        final e = events[i];
                        final canUndo = e.type == 'bill_deleted' && e.refId != null && (sp.bill(e.refId!)?.deleted ?? false);
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          leading: Icon(switch (e.type) {
                            'bill_added' => Icons.receipt_long_rounded,
                            'bill_edited' => Icons.edit_note_rounded,
                            'bill_deleted' => Icons.delete_outline_rounded,
                            'bill_restored' => Icons.restore_rounded,
                            'settled' => Icons.check_circle_outline_rounded,
                            'request_sent' => Icons.send_rounded,
                            _ => Icons.group_outlined,
                          }, color: t.muted),
                          title: Text(e.text),
                          subtitle: Text('${relativeDay(e.at)} · ${TimeOfDay.fromDateTime(e.at).format(context)}'),
                          trailing: canUndo ? TextButton(onPressed: () => sp.restoreBill(e.refId!), child: const Text('Undo')) : null,
                          onTap: e.refId != null && sp.bill(e.refId!) != null && !sp.bill(e.refId!)!.deleted
                              ? () => _push(context, BillEditorScreen(bill: sp.bill(e.refId!)))
                              : null,
                        );
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}

// --------------------------------------------------------- roulette & recap

void showRoulette(BuildContext context, SplitGroup g) {
  final sp = context.read<SplitStore>();
  final paid = <String, int>{};
  for (final b in sp.billsIn(g.id)) {
    b.payers.forEach((k, v) => paid[k] = (paid[k] ?? 0) + v);
  }
  final pick = roulette(g.members, paid, math.Random().nextDouble());
  showDialog<void>(context: context, builder: (_) => _RouletteDialog(members: g.members, pick: pick));
}

class _RouletteDialog extends StatefulWidget {
  const _RouletteDialog({required this.members, required this.pick});
  final List<String> members;
  final String pick;

  @override
  State<_RouletteDialog> createState() => _RouletteDialogState();
}

class _RouletteDialogState extends State<_RouletteDialog> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  late final int _target = widget.members.length * 4 + widget.members.indexOf(widget.pick);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() => HapticFeedback.heavyImpact());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.read<SplitStore>();
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AlertDialog(
      title: const Text('Who pays this round?'),
      content: AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final v = reduce ? 1.0 : Curves.easeOutCubic.transform(_c.value);
          final i = (v * _target).floor() % widget.members.length;
          final id = v >= 1 ? widget.pick : widget.members[i];
          return Column(mainAxisSize: MainAxisSize.min, children: [
            Penny(mood: v >= 1 ? PennyMood.cheer : PennyMood.happy, size: 90),
            const SizedBox(height: 12),
            Avatar(id: id, size: 64),
            const SizedBox(height: 8),
            Text(v >= 1 ? '${id == kMe ? 'You pay' : '${sp.nameOf(id)} pays'}!' : sp.nameOf(id), style: MtText.title(t.ink)),
            if (v >= 1) Text('People who paid less lately get a bigger slice.', style: MtText.small(t.muted), textAlign: TextAlign.center),
          ]);
        },
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}

void showRecap(BuildContext context, SplitGroup g) {
  final sp = context.read<SplitStore>();
  final fin = context.read<FinanceStore>();
  final bills = sp.billsIn(g.id);
  final total = bills.fold<int>(0, (s, b) => s + b.totalPaise);
  final byCat = <String, int>{};
  final paid = <String, int>{};
  for (final b in bills) {
    final name = fin.categories.where((c) => c.id == b.categoryId).firstOrNull?.name ?? 'Other';
    byCat[name] = (byCat[name] ?? 0) + b.totalPaise;
    b.payers.forEach((k, v) => paid[k] = (paid[k] ?? 0) + v);
  }
  final cats = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final mvp = paid.entries.isEmpty ? null : paid.entries.reduce((a, b) => a.value >= b.value ? a : b);
  final dates = bills.map((b) => b.date).toList()..sort();
  showDialog<void>(
    context: context,
    builder: (ctx) {
      final t = ctx.mt;
      return AlertDialog(
        title: Text('${g.emoji} ${g.name} recap'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (dates.isNotEmpty) Text('${relativeDay(dates.first)} – ${relativeDay(dates.last)} · ${bills.length} bills', style: MtText.small(t.muted)),
          const SizedBox(height: 8),
          Text('Total spent', style: MtText.small(t.muted)),
          Text(money(ctx, total), style: MtText.title(t.accent)),
          const SizedBox(height: 4),
          Text('${money(ctx, g.members.isEmpty ? 0 : total ~/ g.members.length)} per person on average', style: MtText.small(t.ink)),
          const SizedBox(height: 12),
          for (final c in cats.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [Expanded(child: Text(c.key)), Text(money(ctx, c.value), style: MtText.bodyBold(t.ink))]),
            ),
          if (mvp != null) ...[
            const SizedBox(height: 8),
            Text('🏆 MVP payer: ${mvp.key == kMe ? 'You' : sp.nameOf(mvp.key)} (${money(ctx, mvp.value)})', style: MtText.bodyBold(t.ink)),
          ],
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Nice'))],
      );
    },
  );
}
