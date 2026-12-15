import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../import/categorizer.dart';
import '../../import/importer.dart';
import '../../import/parsing.dart';
import '../../models/models.dart';
import '../../state/finance_store.dart';
import '../format.dart';
import '../icons.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Setup → "Import transactions": bank-SMS auto-sync and statement import.
class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});

  @override
  State<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  bool _smsOn = false;
  DateTime? _last;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final on = await SmsSync.isEnabled() && await SmsSync.hasPermission();
    final last = await SmsSync.lastSync();
    if (mounted) setState(() => (_smsOn = on, _last = last));
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } on FormatException catch (e) {
      if (mounted) _error(e.message);
    } on PlatformException catch (e) {
      if (mounted) _error(e.message ?? 'Something went wrong');
    } catch (e) {
      if (mounted) _error('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _load();
    }
  }

  void _error(String msg) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.error_outline_rounded),
          title: const Text("Couldn't import"),
          content: Text(msg),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );

  /// Opens the review screen; returns once the user saved or backed out.
  Future<void> _review(List<ImportedTxn> found, String source) => reviewImported(context, found, source);

  Future<void> _paste() => _run(() async {
        final text = await showPasteSmsSheet(context);
        if (text == null || !mounted) return;
        final found = parsePastedSms(text);
        if (found.isEmpty) {
          throw const FormatException(
              "No payments found. Paste the bank or UPI SMS that says an amount was debited or spent, like \"Rs 250 debited from A/c XX1234 to Swiggy\".");
        }
        await _review(found, 'SMS');
      });

  Future<void> _toggleSms(bool on) => _run(() async {
        if (!on) {
          await SmsSync.setEnabled(false);
          return;
        }
        if (!await _explainSms()) return;
        if (!await SmsSync.requestPermission()) {
          if (mounted) {
            _error('SMS permission was not given. To use auto-sync, allow "SMS" for Penny in '
                'Android Settings → Apps → Penny → Permissions.');
          }
          return;
        }
        if (!mounted) return;
        final from = await _askPastRange();
        final now = DateTime.now();
        await SmsSync.setEnabled(true, syncedUntil: now);
        if (from != null) {
          final found = await SmsSync.read(from);
          if (mounted) await _review(found, 'bank SMS');
        } else if (mounted) {
          toast(context, 'Auto-sync is on. New payments will be added automatically');
        }
      });

  Future<bool> _explainSms() async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.sms_rounded),
          title: const Text('Sync payments from bank SMS?'),
          content: const Text(
            'Your bank sends an SMS for every UPI, card and bank payment, including Paytm, PhonePe and Google Pay. '
            'Penny reads those alerts on this phone and adds each payment as an expense, sorted into '
            'Need, Want or Saving.\n\n'
            'OTPs, personal messages, offers and failed payments are ignored. SMS text never leaves your phone; '
            'only the payments are saved.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continue')),
          ],
        ),
      ) ??
      false;

  /// null = don't import past messages.
  Future<DateTime?> _askPastRange() async {
    final now = DateTime.now();
    final options = [
      ('This month', DateTime(now.year, now.month)),
      ('Last 3 months', DateTime(now.year, now.month - 2)),
      ('Last 6 months', DateTime(now.year, now.month - 5)),
    ];
    return showModalBottomSheet<DateTime?>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(
            title: Text('Import past payments too?', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            subtitle: Text("You'll review them before they are added."),
          ),
          for (final (label, from) in options)
            ListTile(
              leading: const Icon(Icons.history_rounded),
              title: Text(label),
              subtitle: Text('From ${Fmt.dayShort.format(from)}'),
              onTap: () => Navigator.pop(ctx, from),
            ),
          ListTile(
            leading: const Icon(Icons.fast_forward_rounded),
            title: const Text('Only new payments from now on'),
            onTap: () => Navigator.pop(ctx),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Import transactions')),
      body: Stack(children: [
        ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Text(
            'Bring in payments from your bank, Paytm, PhonePe or Google Pay. Each one is sorted into Need, Want or Saving automatically, '
            'and the app learns from every category you correct.',
            style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),

          // ------------------------------------------------------------ SMS
          if (SmsSync.supported)
            Card(
              child: Column(children: [
                SwitchListTile(
                  secondary: IconBadge(icon: Icons.sms_rounded, color: const Color(0xFF5B3CC4)),
                  title: const Text('Auto-sync from bank SMS', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(_smsOn
                      ? 'On · new payments are added each time you open the app'
                      : 'Adds UPI, card and bank payments from your bank alerts'),
                  value: _smsOn,
                  onChanged: _busy ? null : _toggleSms,
                ),
                if (_smsOn) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.sync_rounded),
                    title: const Text('Sync now'),
                    subtitle: Text(_last == null ? 'Never synced' : 'Last synced ${relativeDay(_last!)}, ${TimeOfDay.fromDateTime(_last!).format(context)}'),
                    onTap: _busy
                        ? null
                        : () => _run(() async {
                              final n = await SmsSync.syncNew(this.context.read<FinanceStore>());
                              if (mounted) toast(this.context, n == 0 ? 'No new payments' : 'Added $n expenses from SMS');
                            }),
                  ),
                  ListTile(
                    leading: const Icon(Icons.history_rounded),
                    title: const Text('Scan older messages'),
                    subtitle: const Text('Review and add payments from past months'),
                    onTap: _busy
                        ? null
                        : () => _run(() async {
                              final from = await _askPastRange();
                              if (from != null) await _review(await SmsSync.read(from), 'bank SMS');
                            }),
                  ),
                ],
              ]),
            ),
          const SizedBox(height: 12),

          // ---------------------------------------- SMS, permission-free
          if (!SmsSync.supported)
            Card(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(
                  leading: IconBadge(icon: Icons.sms_rounded, color: const Color(0xFF5B3CC4)),
                  title: const Text('Bank & UPI SMS', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: const Text('Paste or share payment messages. Penny never reads your inbox.'),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _paste,
                      icon: const Icon(Icons.content_paste_rounded),
                      label: const Text('Paste SMS'),
                    ),
                  ),
                ),
                const Divider(height: 1),
                const ExpansionTile(
                  leading: Icon(Icons.ios_share_rounded),
                  title: Text('Share to Penny'),
                  childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _HowTo('From Messages', 'Long-press a bank or UPI payment SMS (select several if you like) → Share → Penny.'),
                    _HowTo('Statements', 'In Paytm, your bank app, email or Files, open a .csv or .xlsx statement → Share → Penny.'),
                    _HowTo('Many at once', 'Copy several SMS and tap Paste SMS. Put each message on its own line or leave a blank line between them.'),
                  ],
                ),
              ]),
            ),
          const SizedBox(height: 12),

          // ----------------------------------------------------- statements
          Card(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ListTile(
                leading: IconBadge(icon: Icons.description_rounded, color: const Color(0xFF00696E)),
                title: const Text('Import a statement', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('CSV or Excel (.xlsx) from Paytm or your bank'),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                              final found = await StatementImport.pick();
                              if (found != null && mounted) await _review(found, 'statement');
                            }),
                    icon: const Icon(Icons.upload_file_rounded),
                    label: const Text('Choose file'),
                  ),
                ),
              ),
              const Divider(height: 1),
              const ExpansionTile(
                leading: Icon(Icons.help_outline_rounded),
                title: Text('Where do I get a statement?'),
                childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HowTo('Paytm', 'Balance & History → ⋮ / Download statement → pick dates → Excel. Open the email or download and share the file here.'),
                  _HowTo('Your bank', 'Net banking or the bank app → Account statement → choose dates → download as CSV or Excel (XLS/XLSX).'),
                  _HowTo('PhonePe / Google Pay', 'They only give PDF statements, which can\'t be read. Use your bank\'s statement instead. It has the same UPI payments. Or share the payment SMS to Penny.'),
                ],
              ),
            ]),
          ),
        ]),
        if (_busy) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator()),
      ]),
    );
  }
}

/// Opens the review for imported payments; returns once the user saved or
/// backed out. Used by Choose file, Paste SMS and "Share to Penny".
Future<void> reviewImported(BuildContext context, List<ImportedTxn> found, String source) async {
  final store = context.read<FinanceStore>();
  if (store.categories.isEmpty) {
    toast(context, 'Add at least one category (Profile → Categories) before importing.');
    return;
  }
  final plan = planImport(found, store);
  if (plan.rows.isEmpty) {
    toast(context, found.isEmpty ? 'No payments found' : 'Nothing new: ${plan.duplicates} already added, ${plan.credits} money received');
    return;
  }
  final added = await Navigator.of(context).push<int>(
    MaterialPageRoute(builder: (_) => ReviewImportScreen(plan: plan, source: source)),
  );
  if (added != null && added > 0 && context.mounted) toast(context, added == 1 ? 'Added 1 expense' : 'Added $added expenses');
}

/// Bottom sheet to paste one or many bank SMS. Returns the text, or null.
Future<String?> showPasteSmsSheet(BuildContext context) {
  final ctl = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Paste bank SMS', style: Theme.of(ctx).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('One message per line, or a blank line between messages. OTPs and offers are ignored.'),
          const SizedBox(height: 12),
          TextField(
            controller: ctl,
            minLines: 5,
            maxLines: 10,
            maxLength: 100000,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Rs 250 debited from A/c XX1234 on 12-12-26 to VPA swiggy@icici…',
              border: OutlineInputBorder(),
            ),
          ),
          Row(children: [
            TextButton.icon(
              onPressed: () async {
                final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
                if (clip != null) ctl.text = clip.length > 100000 ? clip.substring(0, 100000) : clip;
              },
              icon: const Icon(Icons.content_paste_rounded),
              label: const Text('Paste from clipboard'),
            ),
            const Spacer(),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctl.text.trim().isEmpty ? null : ctl.text),
              child: const Text('Find payments'),
            ),
          ]),
        ]),
      ),
    ),
  );
}

class _HowTo extends StatelessWidget {
  const _HowTo(this.title, this.body);
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(body),
        ]),
      );
}

// =========================================================================

/// Lists what an import found. Fix categories, untick anything that isn't
/// an expense (like transfers to your own account), then add them all.
class ReviewImportScreen extends StatefulWidget {
  const ReviewImportScreen({super.key, required this.plan, required this.source});
  final ImportPlan plan;
  final String source;

  @override
  State<ReviewImportScreen> createState() => _ReviewImportScreenState();
}

class _ReviewImportScreenState extends State<ReviewImportScreen> {
  bool _saving = false;
  List<ImportRow> get _rows => widget.plan.rows;
  Iterable<ImportRow> get _picked => _rows.where((r) => r.include);

  Future<void> _changeCategory(ImportRow row) async {
    final store = context.read<FinanceStore>();
    final cs = Theme.of(context).colorScheme;
    final picked = await showModalBottomSheet<SpendCategory>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(
            title: Text(row.txn.merchant, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
            subtitle: const Text('Choose a category. Other payments to the same payee change too.'),
          ),
          for (final c in store.categories)
            ListTile(
              leading: IconBadge(icon: AppIcons.of(c.icon), color: Color(c.color), size: 40),
              title: Text(c.name),
              subtitle: Text(c.type.label, style: TextStyle(color: typeColor(c.type, cs), fontWeight: FontWeight.w600)),
              trailing: c.id == row.category.id ? Icon(Icons.check_rounded, color: cs.primary) : null,
              onTap: () => Navigator.pop(ctx, c),
            ),
        ]),
      ),
    );
    if (picked == null) return;
    final key = Categorizer.merchantKey(row.txn.merchant);
    var n = 0;
    setState(() {
      for (final r in _rows) {
        if (Categorizer.merchantKey(r.txn.merchant) == key) {
          r.category = picked;
          r.confident = true;
          n++;
        }
      }
    });
    if (n > 1 && mounted) toast(context, 'Changed $n payments to ${row.txn.merchant}');
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final items = [for (final r in _picked) r.toExpense()];
    try {
      await context.read<FinanceStore>().addExpenses(items);
      HapticFeedback.mediumImpact();
      if (mounted) Navigator.pop(context, items.length);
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
    final store = context.watch<FinanceStore>();
    final fmt = Fmt(store.settings.currencySymbol);
    final byType = {for (final t in SpendType.values) t: 0.0};
    for (final r in _picked) {
      byType[r.category.type] = byType[r.category.type]! + r.txn.amount;
    }
    final total = byType.values.fold(0.0, (a, b) => a + b);
    final unsure = _rows.where((r) => r.include && !r.confident).length;
    final allOn = _rows.every((r) => r.include);

    return Scaffold(
      appBar: AppBar(
        title: Text(_rows.length == 1 ? 'Review 1 payment' : 'Review ${_rows.length} payments'),
        actions: [
          TextButton(
            onPressed: () => setState(() {
              for (final r in _rows) {
                r.include = !allOn;
              }
            }),
            child: Text(allOn ? 'Select none' : 'Select all'),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
        // ------------------------------------------------------- summary
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('From your ${widget.source}', style: TextStyle(color: cs.onSurfaceVariant)),
              const SizedBox(height: 4),
              Text(fmt.money(total), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in SpendType.values)
                  Chip(
                    avatar: CircleAvatar(backgroundColor: typeColor(t, cs), radius: 6),
                    label: Text('${t.label} ${fmt.compact(byType[t]!)}'),
                  ),
              ]),
              if (widget.plan.duplicates > 0 || widget.plan.credits > 0) ...[
                const SizedBox(height: 12),
                Text(
                  '${[
                    if (widget.plan.duplicates > 0) '${widget.plan.duplicates} already added',
                    if (widget.plan.credits > 0) '${widget.plan.credits} money received',
                  ].join(' · ')} (skipped)',
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ],
            ]),
          ),
        ),
        if (unsure > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              Icon(Icons.help_rounded, color: cs.tertiary, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text('$unsure payments are a best guess. Tap the category to fix it.')),
            ]),
          ),
        const SizedBox(height: 4),

        // ---------------------------------------------------------- rows
        for (final r in _rows)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 12, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Checkbox(value: r.include, onChanged: (v) => setState(() => r.include = v ?? false)),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(r.txn.merchant,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      Text('${Fmt.day.format(r.txn.date)} · ${r.paymentMode?.name ?? ''}',
                          style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
                    ]),
                  ),
                  Text(fmt.money(r.txn.amount), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ]),
                Padding(
                  padding: const EdgeInsets.only(left: 48),
                  child: Opacity(
                    opacity: r.include ? 1 : .45,
                    child: ActionChip(
                      avatar: Icon(AppIcons.of(r.category.icon), size: 18, color: Color(r.category.color)),
                      label: Text('${r.category.name} · ${r.category.type.label}${r.confident ? '' : '  (check)'}'),
                      side: BorderSide(color: r.confident ? cs.outlineVariant : cs.tertiary),
                      onPressed: () => _changeCategory(r),
                    ),
                  ),
                ),
              ]),
            ),
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            height: 56,
            child: FilledButton(
              onPressed: _picked.isEmpty || _saving ? null : _save,
              child: Text(_saving ? 'Adding…' : (_picked.length == 1 ? 'Add 1 expense' : 'Add ${_picked.length} expenses'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ),
    );
  }
}
