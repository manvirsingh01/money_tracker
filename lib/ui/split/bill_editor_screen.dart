import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../ai/assistant.dart';
import '../../data/seed.dart' show newId;
import '../../models/models.dart';
import '../../split/receipt_parser.dart';
import '../../split/receipt_scan.dart';
import '../../split/split_math.dart';
import '../../split/split_models.dart';
import '../../split/split_store.dart';
import '../../state/finance_store.dart';
import '../design/tokens.dart';
import '../format.dart';
import '../widgets/common.dart';
import 'request_sheet.dart';
import 'split_widgets.dart';

class _ItemRow {
  _ItemRow({String? id, String name = '', int paise = 0, this.qty = 1, Iterable<String> who = const [], Map<String, int>? weights})
      : id = id ?? newId(),
        name = TextEditingController(text: name),
        price = TextEditingController(text: paise == 0 ? '' : paiseText(paise)),
        consumers = {...who},
        weights = {...?weights};
  final String id;
  final TextEditingController name, price;
  int qty;
  final Set<String> consumers;
  final Map<String, int> weights;

  void dispose() {
    name.dispose();
    price.dispose();
  }
}

/// New or edit bill: who's in → who paid → how to split → review.
class BillEditorScreen extends StatefulWidget {
  const BillEditorScreen({super.key, this.bill, this.groupId, this.scan = false});
  final Bill? bill;
  final String? groupId;
  final bool scan; // open the receipt scanner straight away

  @override
  State<BillEditorScreen> createState() => _BillEditorScreenState();
}

class _BillEditorScreenState extends State<BillEditorScreen> {
  late final SplitStore sp = context.read<SplitStore>();
  late final FinanceStore fin = context.read<FinanceStore>();
  late final String _id = widget.bill?.id ?? newId();
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  final _tax = TextEditingController(), _service = TextEditingController(), _tip = TextEditingController(), _discount = TextEditingController();
  DateTime _date = DateTime.now();
  String _cat = '';
  String? _group;
  final List<String> _people = [kMe];
  String _payer = kMe;
  bool _multiPay = false;
  final Map<String, TextEditingController> _paid = {};
  SplitMethod _method = SplitMethod.equal;
  final Map<String, TextEditingController> _vals = {};
  final List<_ItemRow> _items = [];
  ExtrasMode _extrasMode = ExtrasMode.proportional;
  int? _printedTotal;
  bool _saving = false;
  bool _scanning = false;

  @override
  void initState() {
    super.initState();
    final b = widget.bill;
    final cats = fin.categories;
    _cat = cats.where((c) => c.type == SpendType.want).firstOrNull?.id ?? cats.firstOrNull?.id ?? '';
    if (b != null) {
      _title.text = b.title;
      _amount.text = paiseText(b.totalPaise);
      _notes.text = b.notes;
      _date = b.date;
      if (cats.any((c) => c.id == b.categoryId)) _cat = b.categoryId;
      _group = b.groupId;
      _people
        ..clear()
        ..addAll(b.participants.isEmpty ? b.people : b.participants);
      _multiPay = b.payers.length > 1;
      _payer = b.payers.keys.firstOrNull ?? kMe;
      for (final e in b.payers.entries) {
        _ctl(_paid, e.key).text = paiseText(e.value);
      }
      _method = b.method;
      for (final e in b.values.entries) {
        _ctl(_vals, e.key).text = switch (_method) {
          SplitMethod.percent => (e.value / 100).toStringAsFixed(e.value % 100 == 0 ? 0 : 2),
          SplitMethod.shares => '${e.value}',
          _ => paiseText(e.value),
        };
      }
      for (final i in b.items) {
        _items.add(_ItemRow(id: i.id, name: i.name, paise: i.linePaise, qty: i.qty, who: i.consumers, weights: i.weights));
      }
      _tax.text = b.taxPaise == 0 ? '' : paiseText(b.taxPaise);
      _service.text = b.servicePaise == 0 ? '' : paiseText(b.servicePaise);
      _tip.text = b.tipPaise == 0 ? '' : paiseText(b.tipPaise);
      _discount.text = b.discountPaise == 0 ? '' : paiseText(b.discountPaise);
      _extrasMode = b.extrasMode;
    } else if (widget.groupId != null) {
      _setGroup(widget.groupId);
    }
    if (widget.scan) WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  @override
  void dispose() {
    for (final c in [_title, _amount, _notes, _tax, _service, _tip, _discount, ..._paid.values, ..._vals.values]) {
      c.dispose();
    }
    for (final i in _items) {
      i.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctl(Map<String, TextEditingController> m, String id) => m.putIfAbsent(id, TextEditingController.new);

  void _setGroup(String? id) {
    _group = id;
    final g = sp.group(id);
    if (g != null) {
      _people
        ..clear()
        ..addAll(g.members);
      if (!_people.contains(_payer)) _payer = kMe;
    }
  }

  int _p(TextEditingController c) => parsePaise(c.text) ?? 0;

  Bill _build() {
    final total = _method == SplitMethod.items ? 0 : _p(_amount);
    final itemsTotal = _items.fold<int>(0, (s, i) => s + _p(i.price));
    final extras = _p(_tax) + _p(_service) + _p(_tip) - _p(_discount);
    final billTotal = _method == SplitMethod.items ? itemsTotal + extras : total;
    final values = <String, int>{
      if (_method != SplitMethod.equal && _method != SplitMethod.items)
        for (final id in _people)
          id: switch (_method) {
            SplitMethod.percent => ((double.tryParse(_ctl(_vals, id).text.trim()) ?? 0) * 100).round(),
            SplitMethod.shares => int.tryParse(_ctl(_vals, id).text.trim()) ?? 1,
            SplitMethod.adjust => (_ctl(_vals, id).text.trim().startsWith('-') ? -1 : 1) * (parsePaise(_ctl(_vals, id).text.replaceAll('-', '')) ?? 0),
            _ => _p(_ctl(_vals, id)),
          },
    };
    return Bill(
      id: _id,
      groupId: _group,
      title: _title.text.trim().isEmpty ? 'Shared bill' : _title.text.trim(),
      date: _date,
      totalPaise: billTotal,
      categoryId: _cat,
      payers: _multiPay ? {for (final id in _people) if (_p(_ctl(_paid, id)) > 0) id: _p(_ctl(_paid, id))} : {_payer: billTotal},
      participants: _method == SplitMethod.items ? {for (final i in _items) ...i.consumers}.toList() : [..._people],
      method: _method,
      values: values,
      items: [
        if (_method == SplitMethod.items)
          for (final i in _items)
            BillItem(
              id: i.id,
              name: i.name.text.trim().isEmpty ? 'Item' : i.name.text.trim(),
              qty: i.qty,
              linePaise: _p(i.price),
              consumers: i.consumers.where(_people.contains).toList(),
              weights: {for (final e in i.weights.entries) if (e.value > 1) e.key: e.value},
            ),
      ],
      taxPaise: _method == SplitMethod.items ? _p(_tax) : 0,
      servicePaise: _method == SplitMethod.items ? _p(_service) : 0,
      tipPaise: _method == SplitMethod.items ? _p(_tip) : 0,
      discountPaise: _method == SplitMethod.items ? _p(_discount) : 0,
      extrasMode: _extrasMode,
      notes: _notes.text.trim(),
      createdAt: widget.bill?.createdAt ?? DateTime.now(),
    );
  }

  Future<void> _addPerson() async {
    final f = await addFriendDialog(context);
    if (f != null && mounted) setState(() => _people.add(f.id));
  }

  Future<void> _scan() async {
    final source = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Take a photo'), onTap: () => Navigator.pop(ctx, true)),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(ctx, false)),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Text('Read on this phone. The photo is not kept or uploaded.'),
          ),
        ]),
      ),
    );
    if (source == null || !mounted) return;
    setState(() => _scanning = true);
    try {
      final engine = context.read<AssistantStore>().engine;
      final r = await ReceiptScanner.scan(camera: source, engine: fin.settings.aiModel ? engine : null);
      if (!mounted || r == null) return;
      _applyReceipt(r.receipt);
    } catch (_) {
      if (mounted) toast(context, "Couldn't read that photo. Try a sharper, flatter picture.");
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _applyReceipt(ParsedReceipt r) {
    if (r.isEmpty) {
      toast(context, 'No prices found on that receipt. You can type the items instead.');
      return;
    }
    setState(() {
      if (_title.text.trim().isEmpty && r.merchant != null) _title.text = r.merchant!;
      for (final i in _items) {
        i.dispose();
      }
      _items
        ..clear()
        ..addAll([for (final l in r.items) _ItemRow(name: l.qty > 1 ? '${l.name} ×${l.qty}' : l.name, paise: l.linePaise, qty: l.qty, who: _people)]);
      _tax.text = r.taxPaise == 0 ? '' : paiseText(r.taxPaise.abs());
      _service.text = r.servicePaise == 0 ? '' : paiseText(r.servicePaise);
      _tip.text = r.tipPaise == 0 ? '' : paiseText(r.tipPaise);
      _discount.text = r.discountPaise == 0 ? '' : paiseText(r.discountPaise);
      _printedTotal = r.totalPaise;
      _method = r.items.isEmpty ? SplitMethod.equal : SplitMethod.items;
      if (r.items.isEmpty && r.totalPaise != null) _amount.text = paiseText(r.totalPaise!);
    });
    toast(context, 'Found ${r.items.length} ${r.items.length == 1 ? 'item' : 'items'}${r.matches ? ' · total matches ✓' : ''}. Tap faces to say who had what.');
  }

  Future<void> _save() async {
    if (_saving) return;
    HapticFeedback.selectionClick();
    final b = _build();
    try {
      computeSplit(b);
    } on SplitError catch (e) {
      toast(context, e.message);
      return;
    }
    setState(() => _saving = true);
    try {
      final saved = await sp.saveBill(b);
      if (!mounted) return;
      Navigator.of(context).pop();
      final owers = [for (final id in saved.owed.keys) if (id != kMe && (sp.balances[id] ?? 0) > 0) id];
      final root = Navigator.of(context, rootNavigator: true).context;
      if (owers.isNotEmpty && root.mounted) {
        await showAfterSaveSheet(root, owers, saved);
      } else if (root.mounted) {
        toast(root, 'Saved ${saved.title}${saved.owedBy(kMe) > 0 ? ' · your share ${money(root, saved.owedBy(kMe))} added to your budget' : ''}');
      }
    } on SplitError catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, e.message);
      }
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(context, title: 'Delete this bill?', message: 'You can undo this from Split history for 30 days.');
    if (!ok || !mounted) return;
    await sp.deleteBill(_id);
    if (!mounted) return;
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.of(context).pop();
    if (root.mounted) toast(root, 'Bill deleted', actionLabel: 'Undo', onAction: () => sp.restoreBill(_id));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    context.watch<SplitStore>();
    final b = _build();
    SplitResult? result;
    String? error;
    try {
      result = computeSplit(b);
    } on SplitError catch (e) {
      error = e.message;
    }
    final candidates = <String>{..._people, if (_group == null) ...sp.frequent.take(8).map((f) => f.id)}.toList();

    InputDecoration dec(String label, {String? prefix, String? hint}) =>
        InputDecoration(labelText: label, prefixText: prefix, hintText: hint, isDense: true, border: const OutlineInputBorder());
    final symbol = fin.settings.currencySymbol;

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        title: Text(widget.bill == null ? 'Split a bill' : 'Edit bill'),
        actions: [
          if (widget.bill != null) IconButton(tooltip: 'Delete bill', onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
            children: [
              if (_scanning) const LinearProgressIndicator(),
              // ---------------------------------------------------- basics
              Row(children: [
                Expanded(
                  flex: 3,
                  child: TextField(controller: _title, maxLength: 60, textCapitalization: TextCapitalization.sentences, decoration: dec('What for?', hint: 'Dinner at Toit'), onChanged: (_) => setState(() {})),
                ),
                const SizedBox(width: 10),
                if (_method != SplitMethod.items)
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                      decoration: dec('Total', prefix: symbol),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
              ]),
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ActionChip(
                  avatar: const Icon(Icons.event_rounded, size: 18),
                  label: Text(relativeDay(_date)),
                  onPressed: () async {
                    final d = await pickDate(context, _date);
                    if (d != null) setState(() => _date = d);
                  },
                ),
                DropdownButton<String?>(
                  value: sp.group(_group) == null ? null : _group,
                  hint: const Text('No group'),
                  underline: const SizedBox.shrink(),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('No group')),
                    for (final g in sp.groups) DropdownMenuItem(value: g.id, child: Text('${g.emoji} ${g.name}')),
                  ],
                  onChanged: (v) => setState(() => _setGroup(v)),
                ),
                ActionChip(
                  avatar: const Icon(Icons.document_scanner_outlined, size: 18),
                  label: const Text('Scan receipt'),
                  onPressed: _scanning ? null : _scan,
                ),
              ]),

              // ---------------------------------------------------- people
              const SplitSection("Who's in?"),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final id in candidates)
                  PersonChip(
                    id: id,
                    selected: _people.contains(id),
                    onTap: () => setState(() {
                      if (_people.contains(id)) {
                        if (_people.length > 1) _people.remove(id);
                      } else {
                        _people.add(id);
                      }
                      if (!_people.contains(_payer)) _payer = _people.first;
                    }),
                  ),
                ActionChip(avatar: const Icon(Icons.person_add_alt_rounded, size: 18), label: const Text('Add person'), onPressed: _addPerson),
              ]),

              // ---------------------------------------------------- payers
              SplitSection('Who paid?',
                  action: TextButton(
                    onPressed: () => setState(() => _multiPay = !_multiPay),
                    child: Text(_multiPay ? 'One person paid' : 'Several paid'),
                  )),
              if (!_multiPay)
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final id in _people) PersonChip(id: id, selected: _payer == id, onTap: () => setState(() => _payer = id)),
                ])
              else
                for (final id in _people)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Avatar(id: id, size: 30),
                      const SizedBox(width: 10),
                      Expanded(child: Text(sp.nameOf(id), style: MtText.body(t.ink))),
                      SizedBox(
                        width: 130,
                        child: TextField(
                          controller: _ctl(_paid, id),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: dec('Paid', prefix: symbol),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ]),
                  ),

              // ---------------------------------------------------- method
              const SplitSection('How to split?'),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<SplitMethod>(
                  showSelectedIcon: false,
                  segments: [for (final m in SplitMethod.values) ButtonSegment(value: m, label: Text(m.label))],
                  selected: {_method},
                  onSelectionChanged: (s) => setState(() {
                    _method = s.first;
                    if (_method == SplitMethod.items && _items.isEmpty) _items.add(_ItemRow(who: _people));
                  }),
                ),
              ),
              const SizedBox(height: 12),
              if (_method == SplitMethod.items) ..._itemsEditor(context, dec, symbol) else ..._valuesEditor(context, dec, symbol),

              // ---------------------------------------------------- review
              const SplitSection('Review'),
              SplitCard(
                child: error != null
                    ? Row(children: [
                        Icon(Icons.info_outline_rounded, color: t.want),
                        const SizedBox(width: 10),
                        Expanded(child: Text(error, style: MtText.body(t.ink))),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final e in result!.owed.entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(children: [
                              Avatar(id: e.key, size: 30),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(sp.nameOf(e.key), style: MtText.rowTitle(t.ink)),
                                  if (result.parts[e.key] != null && result.parts[e.key]!.extras != 0)
                                    Text('items ${money(context, result.parts[e.key]!.items)} + tax/tip ${money(context, result.parts[e.key]!.extras)}',
                                        style: MtText.small(t.muted)),
                                ]),
                              ),
                              Text(money(context, e.value), style: MtText.amount(t.ink)),
                            ]),
                          ),
                        const Divider(height: 20),
                        Row(children: [
                          Expanded(child: Text('Total', style: MtText.bodyBold(t.ink))),
                          Text(money(context, result.total), style: MtText.amount(t.ink)),
                        ]),
                        if ((result.owed[kMe] ?? 0) > 0) ...[
                          const SizedBox(height: 10),
                          Row(children: [
                            Expanded(child: Text('Your share goes to your budget as', style: MtText.small(t.muted))),
                            DropdownButton<String>(
                              value: fin.categories.any((c) => c.id == _cat) ? _cat : null,
                              underline: const SizedBox.shrink(),
                              items: [for (final c in fin.categories) DropdownMenuItem(value: c.id, child: Text('${c.name} · ${c.type.label}'))],
                              onChanged: (v) => setState(() => _cat = v ?? _cat),
                            ),
                          ]),
                        ],
                      ]),
              ),
              const SizedBox(height: 12),
              TextField(controller: _notes, maxLength: 300, decoration: dec('Notes (optional)')),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                onPressed: error == null && !_saving ? _save : null,
                child: Text(widget.bill == null ? 'Save split' : 'Save changes'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _valuesEditor(BuildContext context, InputDecoration Function(String, {String? prefix, String? hint}) dec, String symbol) {
    final t = context.mt;
    if (_method == SplitMethod.equal) {
      return [Text('Everyone selected pays the same. Leftover paise go to the first people so it adds up exactly.', style: MtText.small(t.muted))];
    }
    final (label, prefix, hint) = switch (_method) {
      SplitMethod.exact => ('Amount', symbol, '0'),
      SplitMethod.percent => ('%', null, '0'),
      SplitMethod.shares => ('Shares', null, '1'),
      _ => ('+ / −', symbol, '0'),
    };
    return [
      Text(
        switch (_method) {
          SplitMethod.exact => 'Type what each person owes. It must add up to the total.',
          SplitMethod.percent => 'Percentages must add up to 100.',
          SplitMethod.shares => 'E.g. 2 for a couple, 1 for everyone else.',
          _ => 'Equal split, plus or minus a fixed amount (e.g. +200 for drinks).',
        },
        style: MtText.small(t.muted),
      ),
      const SizedBox(height: 8),
      for (final id in _people)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Avatar(id: id, size: 30),
            const SizedBox(width: 10),
            Expanded(child: Text(context.read<SplitStore>().nameOf(id), style: MtText.body(t.ink))),
            SizedBox(
              width: 120,
              child: TextField(
                controller: _ctl(_vals, id),
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: dec(label, prefix: prefix, hint: hint),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ]),
        ),
    ];
  }

  List<Widget> _itemsEditor(BuildContext context, InputDecoration Function(String, {String? prefix, String? hint}) dec, String symbol) {
    final t = context.mt;
    final sum = _items.fold<int>(0, (s, i) => s + _p(i.price)) + _p(_tax) + _p(_service) + _p(_tip) - _p(_discount);
    final off = _printedTotal == null ? 0 : _printedTotal! - sum;
    return [
      Text('Tap faces to say who had each item. Long-press a face for a bigger share.', style: MtText.small(t.muted)),
      const SizedBox(height: 8),
      for (final it in _items)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SplitCard(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: TextField(controller: it.name, decoration: dec('Item'), onChanged: (_) => setState(() {}))),
                const SizedBox(width: 8),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: it.price,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: dec('Price', prefix: symbol),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove item',
                  onPressed: () => setState(() {
                    _items.remove(it);
                    it.dispose();
                  }),
                  icon: const Icon(Icons.close_rounded),
                ),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                for (final id in _people)
                  Semantics(
                    button: true,
                    selected: it.consumers.contains(id),
                    label: '${context.read<SplitStore>().nameOf(id)} had ${it.name.text}',
                    child: GestureDetector(
                      onTap: () => setState(() => it.consumers.contains(id) ? it.consumers.remove(id) : it.consumers.add(id)),
                      onLongPress: () => setState(() {
                        it.consumers.add(id);
                        it.weights[id] = ((it.weights[id] ?? 1) % 3) + 1;
                      }),
                      child: Stack(clipBehavior: Clip.none, children: [
                        AnimatedScale(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutBack,
                          scale: it.consumers.contains(id) ? 1 : .86,
                          child: Avatar(id: id, size: 34, selected: it.consumers.contains(id)),
                        ),
                        if ((it.weights[id] ?? 1) > 1 && it.consumers.contains(id))
                          Positioned(
                            right: -4,
                            top: -4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(color: t.ink, borderRadius: BorderRadius.circular(8)),
                              child: Text('×${it.weights[id]}', style: TextStyle(color: t.bg, fontSize: 10, fontWeight: FontWeight.w800)),
                            ),
                          ),
                      ]),
                    ),
                  ),
                TextButton(
                  onPressed: () => setState(() {
                    if (it.consumers.length == _people.length) {
                      it.consumers.clear();
                    } else {
                      it.consumers.addAll(_people);
                    }
                  }),
                  child: Text(it.consumers.length == _people.length ? 'None' : 'Everyone'),
                ),
              ]),
            ]),
          ),
        ),
      OutlinedButton.icon(
        onPressed: () => setState(() => _items.add(_ItemRow(who: _people))),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add item'),
      ),
      const SizedBox(height: 14),
      Text('Tax, service, tip and discount', style: MtText.bodyBold(t.ink)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(controller: _tax, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: dec('Tax / GST', prefix: symbol), onChanged: (_) => setState(() {}))),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: _service, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: dec('Service', prefix: symbol), onChanged: (_) => setState(() {}))),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(controller: _tip, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: dec('Tip', prefix: symbol), onChanged: (_) => setState(() {}))),
        const SizedBox(width: 8),
        Expanded(child: TextField(controller: _discount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: dec('Discount', prefix: symbol), onChanged: (_) => setState(() {}))),
      ]),
      const SizedBox(height: 4),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Share extras by what each person had'),
        subtitle: Text(_extrasMode == ExtrasMode.proportional ? 'Fair for tax and tip (recommended)' : 'Everyone pays the same extras'),
        value: _extrasMode == ExtrasMode.proportional,
        onChanged: (v) => setState(() => _extrasMode = v ? ExtrasMode.proportional : ExtrasMode.equal),
      ),
      if (_printedTotal != null)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: t.tint(off.abs() <= 100 ? t.save : t.want), borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Icon(off.abs() <= 100 ? Icons.check_circle_rounded : Icons.warning_amber_rounded, color: off.abs() <= 100 ? t.save : t.want),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                off.abs() <= 100
                    ? 'Matches the receipt total of ${money(context, _printedTotal!)}'
                    : 'Receipt says ${money(context, _printedTotal!)}, this adds up to ${money(context, sum)} (off by ${money(context, off.abs())}).',
                style: MtText.small(t.ink),
              ),
            ),
            if (off > 100)
              TextButton(
                onPressed: () => setState(() => _items.add(_ItemRow(name: 'Other', paise: off, who: _people))),
                child: const Text("Add as 'Other'"),
              ),
          ]),
        ),
    ];
  }
}

/// After saving: one tap to ask everyone who owes you.
Future<void> showAfterSaveSheet(BuildContext context, List<String> owers, Bill bill) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final sp = ctx.watch<SplitStore>();
      final t = ctx.mt;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Saved ${bill.title} ✓', style: MtText.section(t.ink)),
            const SizedBox(height: 4),
            Text(
              bill.owedBy(kMe) > 0 ? 'Your share of ${money(ctx, bill.owedBy(kMe))} is now in your budget. Ask for the rest?' : 'Ask for the money now?',
              style: MtText.body(t.muted),
            ),
            const SizedBox(height: 12),
            for (final id in owers)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Avatar(id: id),
                title: Text(sp.nameOf(id)),
                subtitle: Text('owes you ${money(ctx, sp.balances[id] ?? 0)} in total'),
                trailing: FilledButton.tonal(
                  onPressed: () => showRequestSheet(ctx, id, sp.balances[id] ?? 0, bill: bill),
                  child: const Text('Request'),
                ),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Later')),
          ]),
        ),
      );
    },
  );
}
