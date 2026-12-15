import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/seed.dart' show newId;
import '../../split/split_math.dart';
import '../../split/split_models.dart';
import '../../split/split_store.dart';
import '../../split/upi.dart';
import '../design/penny.dart';
import '../design/tokens.dart';
import '../widgets/common.dart';
import 'split_widgets.dart';

/// What [friendId] had on [bill], e.g. ["Pizza ₹350", "Beer ₹180", "tax/tip ₹82"].
List<String> shareBreakdown(BuildContext context, Bill bill, String friendId) {
  if (bill.method != SplitMethod.items) return const [];
  final out = <String>[];
  for (final it in bill.items) {
    if (!it.consumers.contains(friendId)) continue;
    final share = distribute(it.linePaise, {for (final id in it.consumers) id: it.weights[id] ?? 1})[friendId] ?? 0;
    if (share > 0) out.add('${it.name} ${money(context, share)}');
  }
  try {
    final extras = computeSplit(bill).parts[friendId]?.extras ?? 0;
    if (extras != 0) out.add('tax/tip ${money(context, extras)}');
  } catch (_) {}
  return out;
}

String _day(DateTime d) => '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';

Future<void> showRequestSheet(BuildContext context, String friendId, int paise, {Bill? bill}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _RequestSheet(friendId: friendId, paise: paise, bill: bill),
    );

class _RequestSheet extends StatefulWidget {
  const _RequestSheet({required this.friendId, required this.paise, this.bill});
  final String friendId;
  final int paise;
  final Bill? bill;

  @override
  State<_RequestSheet> createState() => _RequestSheetState();
}

class _RequestSheetState extends State<_RequestSheet> {
  final _card = GlobalKey();
  final _upi = TextEditingController();
  RequestTone _tone = RequestTone.chill;
  late final String _ref = 'PN${newId().replaceAll('-', '').substring(0, 10).toUpperCase()}';

  @override
  void dispose() {
    _upi.dispose();
    super.dispose();
  }

  Uri? _link(SplitStore sp) {
    final upi = sp.myUpi;
    if (upi == null || !isValidUpi(upi)) return null;
    final note = widget.bill == null ? 'Split with Penny' : '${widget.bill!.title} · Penny';
    return Upi.payLink(vpa: upi, name: sp.myName, paise: widget.paise, note: note, ref: _ref);
  }

  List<String> _lines(BuildContext context, SplitStore sp) {
    final b = widget.bill;
    if (b != null) {
      final parts = shareBreakdown(context, b, widget.friendId);
      return ['${b.title} (${_day(b.date)})', if (parts.isNotEmpty) parts.join(' · ')];
    }
    final shared = sp.bills.where((x) => x.owedBy(widget.friendId) > 0 && x.paidBy(kMe) > 0).take(3);
    return [for (final x in shared) '${x.title} (${_day(x.date)}): ${money(context, x.owedBy(widget.friendId))}'];
  }

  Future<void> _send(String channel) async {
    final sp = context.read<SplitStore>();
    final f = sp.friend(widget.friendId);
    final text = requestMessage(
      friendName: f.name,
      paise: widget.paise,
      money: money(context, widget.paise),
      tone: _tone,
      lines: _lines(context, sp),
      payLink: _link(sp),
    );
    var ok = false;
    try {
      switch (channel) {
        case 'WhatsApp':
          ok = await launchUrl(Uri.parse('https://wa.me/${waNumber(f.phone)}?text=${Uri.encodeComponent(text)}'), mode: LaunchMode.externalApplication);
        case 'SMS':
          ok = await launchUrl(Uri(scheme: 'sms', path: f.phone, queryParameters: {'body': text}));
        default:
          final png = await _cardPng();
          final r = await SharePlus.instance.share(ShareParams(
            text: text,
            files: png == null ? null : [XFile.fromData(png, mimeType: 'image/png', name: 'penny-request.png')],
            fileNameOverrides: png == null ? null : ['penny-request.png'],
          ));
          ok = r.status != ShareResultStatus.dismissed;
      }
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok) {
      await sp.logRequest(widget.friendId, widget.paise, channel);
      if (mounted) Navigator.pop(context);
    } else {
      toast(context, channel == 'Share' ? 'Not sent.' : "Couldn't open $channel.");
    }
  }

  Future<Uint8List?> _cardPng() async {
    try {
      final b = _card.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return null;
      final img = await b.toImage(pixelRatio: 3);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    final f = sp.friend(widget.friendId);
    final link = _link(sp);
    final lines = _lines(context, sp);
    final hasPhone = waNumber(f.phone) != null;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Ask ${f.name} for ${money(context, widget.paise)}', style: MtText.section(t.ink)),
                const SizedBox(height: 12),
                // The card that is shared as an image.
                RepaintBoundary(
                  key: _card,
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: t.surface,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: t.accent.withValues(alpha: .35), width: 1.5),
                    ),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            const Penny(mood: PennyMood.happy, size: 40),
                            const SizedBox(width: 8),
                            Expanded(child: Text('Hey ${f.name.split(' ').first}!', style: MtText.rowTitle(t.ink))),
                          ]),
                          const SizedBox(height: 10),
                          for (final l in lines) Text(l, style: MtText.small(t.muted)),
                          const SizedBox(height: 8),
                          Text('Your share', style: MtText.small(t.muted)),
                          Text(money(context, widget.paise), style: MtText.title(t.accent)),
                        ]),
                      ),
                      if (link != null) ...[
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                          child: QrImageView(data: link.toString(), size: 112, padding: EdgeInsets.zero, semanticsLabel: 'UPI QR code'),
                        ),
                      ],
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                if (link == null) ...[
                  Text('Add your UPI id so ${f.name.split(' ').first} can pay in one tap (optional):', style: MtText.small(t.muted)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _upi,
                        autocorrect: false,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(hintText: 'yourname@okhdfc', isDense: true, border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () async {
                        if (!isValidUpi(_upi.text)) {
                          toast(context, 'That doesn\'t look like a UPI id (name@bank).');
                          return;
                        }
                        await sp.setMe(upi: _upi.text);
                      },
                      child: const Text('Save'),
                    ),
                  ]),
                  const SizedBox(height: 12),
                ],
                SegmentedButton<RequestTone>(
                  segments: [for (final x in RequestTone.values) ButtonSegment(value: x, label: Text(x.label))],
                  selected: {_tone},
                  onSelectionChanged: (s) => setState(() => _tone = s.first),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: t.tint(t.accent), borderRadius: BorderRadius.circular(14)),
                  child: Text(
                    requestMessage(friendName: f.name, paise: widget.paise, money: money(context, widget.paise), tone: _tone, lines: lines, payLink: link),
                    style: MtText.small(t.ink),
                  ),
                ),
                const SizedBox(height: 6),
                Text('Nothing is sent until you tap a button. Penny never sees the payment.', style: MtText.small(t.muted)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
                  if (hasPhone) OutlinedButton.icon(onPressed: () => _send('WhatsApp'), icon: const Icon(Icons.chat_rounded), label: const Text('WhatsApp')),
                  if (hasPhone) OutlinedButton.icon(onPressed: () => _send('SMS'), icon: const Icon(Icons.sms_outlined), label: const Text('SMS')),
                  FilledButton.icon(onPressed: () => _send('Share'), icon: const Icon(Icons.ios_share_rounded), label: const Text('Share')),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- settle up

Future<void> showSettleSheet(BuildContext context, Transfer t, {String? groupId}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SettleSheet(transfer: t, groupId: groupId),
    );

class _SettleSheet extends StatefulWidget {
  const _SettleSheet({required this.transfer, this.groupId});
  final Transfer transfer;
  final String? groupId;

  @override
  State<_SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends State<_SettleSheet> with WidgetsBindingObserver {
  late final _amount = TextEditingController(text: paiseText(widget.transfer.paise));
  bool _awaitingUpi = false;
  String? _ref;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amount.dispose();
    super.dispose();
  }

  int get _paise => parsePaise(_amount.text) ?? 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _awaitingUpi) {
      _awaitingUpi = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _didItGoThrough());
    }
  }

  /// UPI apps don't reliably report back, so ask.
  Future<void> _didItGoThrough() async {
    if (!mounted) return;
    final sp = context.read<SplitStore>();
    final ans = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Did ${money(ctx, _paise)} to ${sp.nameOf(widget.transfer.to)} go through?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'no'), child: const Text('Not yet')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'part'), child: const Text('Partly')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'yes'), child: const Text('Yes, settled')),
        ],
      ),
    );
    if (!mounted) return;
    if (ans == 'yes') {
      await _record(SettleMethod.upi);
    } else if (ans == 'part') {
      toast(context, 'Type the amount that went through, then tap "Paid another way".');
    }
  }

  Future<void> _payUpi() async {
    final sp = context.read<SplitStore>();
    var to = sp.friend(widget.transfer.to);
    if (to.upi == null) {
      final edited = await addFriendDialog(context, edit: to);
      if (edited == null || edited.upi == null || !mounted) return;
      to = edited;
    }
    if (_paise <= 0) return;
    _ref = 'PN${newId().replaceAll('-', '').substring(0, 10).toUpperCase()}';
    final link = Upi.payLink(vpa: to.upi!, name: to.name, paise: _paise, note: 'Settle up · Penny', ref: _ref);
    bool ok;
    try {
      ok = await launchUrl(link, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok) {
      _awaitingUpi = true;
    } else {
      toast(context, 'No UPI app found on this phone.');
    }
  }

  Future<void> _record(SettleMethod m) async {
    if (_paise <= 0) {
      toast(context, 'Enter an amount.');
      return;
    }
    HapticFeedback.mediumImpact();
    final sp = context.read<SplitStore>();
    final s = await sp.settle(from: widget.transfer.from, to: widget.transfer.to, paise: _paise, groupId: widget.groupId, method: m, ref: _ref);
    if (!mounted) return;
    final root = Navigator.of(context, rootNavigator: true).context;
    Navigator.pop(context);
    final allClear = sp.outstanding(widget.groupId).isEmpty;
    if (!root.mounted) return;
    if (allClear) {
      await showCelebration(root, widget.groupId == null ? 'All settled up!' : '${sp.group(widget.groupId)?.name ?? 'Group'} is all settled!');
    } else {
      toast(root, 'Recorded ${money(root, s.paise)}', actionLabel: 'Undo', onAction: () => sp.undoSettlement(s.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    final tr = widget.transfer;
    final iPay = tr.from == kMe;
    final iGet = tr.to == kMe;
    final title = iPay ? 'You pay ${sp.nameOf(tr.to)}' : (iGet ? '${sp.nameOf(tr.from)} pays you' : '${sp.nameOf(tr.from)} pays ${sp.nameOf(tr.to)}');
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Avatar(id: tr.from),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.arrow_forward_rounded, color: t.muted)),
            Avatar(id: tr.to),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: MtText.section(t.ink))),
          ]),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Amount (change it for a part payment)', prefixText: context.read<SplitStore>().finance.settings.currencySymbol, border: const OutlineInputBorder()),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          if (iPay)
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: _paise > 0 ? _payUpi : null,
              icon: const Icon(Icons.currency_rupee_rounded),
              label: Text('Pay ${money(context, _paise)} via UPI'),
            ),
          if (iGet)
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              onPressed: _paise > 0 ? () => showRequestSheet(context, tr.from, _paise) : null,
              icon: const Icon(Icons.send_rounded),
              label: Text('Request ${money(context, _paise)}'),
            ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => _record(SettleMethod.cash), child: const Text('Paid in cash'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => _record(SettleMethod.other), child: const Text('Paid another way'))),
          ]),
          const SizedBox(height: 8),
          Text('Penny never moves money: payments happen in your own UPI app.', style: MtText.small(t.muted), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}

/// Penny cheers with confetti when everyone is even.
Future<void> showCelebration(BuildContext context, String title) => showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      transitionDuration: const Duration(milliseconds: 380),
      pageBuilder: (ctx, _, _) => Center(
        child: Material(
          color: Colors.transparent,
          child: GestureDetector(
            onTap: () => Navigator.pop(ctx),
            child: Container(
              margin: const EdgeInsets.all(32),
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(color: ctx.mt.surface, borderRadius: BorderRadius.circular(28)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const _Confetti(),
                const Penny(mood: PennyMood.cheer, size: 120),
                const SizedBox(height: 12),
                Text(title, style: MtText.title(ctx.mt.ink), textAlign: TextAlign.center),
                const SizedBox(height: 6),
                Text('Zero balance. Penny approves. 🎉', style: MtText.body(ctx.mt.muted), textAlign: TextAlign.center),
              ]),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, a, _, child) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: child),
    );

class _Confetti extends StatefulWidget {
  const _Confetti();
  @override
  State<_Confetti> createState() => _ConfettiState();
}

class _ConfettiState extends State<_Confetti> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return SizedBox(
      height: 40,
      width: 220,
      child: reduce
          ? null
          : AnimatedBuilder(
              animation: _c,
              builder: (_, _) => CustomPaint(painter: _ConfettiPainter(_c.value)),
            ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.t);
  final double t;
  static const _colors = [Color(0xFF5B5BF0), Color(0xFFF2994A), Color(0xFF2EB67D), Color(0xFFE5577A), Color(0xFFC9A227)];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 22; i++) {
      final dx = (i * 37 % 100) / 100 * size.width;
      final fall = (t * (60 + i * 7 % 50)) - 20 + (i % 5) * 4;
      final p = Paint()..color = _colors[i % _colors.length].withValues(alpha: (1 - t).clamp(0, 1));
      canvas.save();
      canvas.translate(dx, fall);
      canvas.rotate(t * 6 + i);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-3, -5, 6, 10), const Radius.circular(2)), p);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter o) => o.t != t;
}
