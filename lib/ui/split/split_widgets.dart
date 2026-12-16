import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../split/split_models.dart';
import '../../split/split_store.dart';
import '../../state/finance_store.dart';
import '../design/tokens.dart';

/// ₹ formatting for paise, with the app's currency symbol.
String money(BuildContext context, int paise) => rupees(paise, symbol: context.read<FinanceStore>().settings.currencySymbol);

/// Parses "612.50" / "1,200" into paise (null if not a positive amount).
int? parsePaise(String s) {
  final v = double.tryParse(s.replaceAll(',', '').replaceAll('₹', '').trim());
  if (v == null || !v.isFinite || v < 0) return null;
  final p = (v * 100).round();
  return p > kMaxBillPaise ? null : p;
}

String paiseText(int paise) => paise % 100 == 0 ? '${paise ~/ 100}' : (paise / 100).toStringAsFixed(2);

const _palette = [Color(0xFF5B5BF0), Color(0xFFF2994A), Color(0xFF2EB67D), Color(0xFF8E5BD9), Color(0xFFE5577A), Color(0xFF3D8BD9), Color(0xFFC9A227)];

Color personColor(String id) => id == kMe ? _palette[0] : _palette[1 + id.hashCode.abs() % (_palette.length - 1)];

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.id, this.size = 36, this.selected = true});
  final String id;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final sp = context.watch<SplitStore>();
    final f = sp.friend(id);
    final c = personColor(id);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: selected ? c : c.withValues(alpha: .14),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(id == kMe ? 'Me' : f.initial,
          style: TextStyle(color: selected ? Colors.white : c, fontWeight: FontWeight.w800, fontSize: size * (id == kMe ? .34 : .42))),
    );
  }
}

/// A tappable person chip (pops when toggled).
class PersonChip extends StatelessWidget {
  const PersonChip({super.key, required this.id, required this.selected, required this.onTap, this.trailing});
  final String id;
  final bool selected;
  final VoidCallback onTap;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final sp = context.watch<SplitStore>();
    return Semantics(
      selected: selected,
      button: true,
      label: sp.nameOf(id),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutBack,
          scale: selected ? 1 : .94,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
            decoration: BoxDecoration(
              color: selected ? t.tint(personColor(id)) : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: selected ? personColor(id) : t.track, width: 1.5),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ExcludeSemantics(child: Avatar(id: id, size: 28, selected: selected)),
              const SizedBox(width: 8),
              ExcludeSemantics(child: Text(sp.nameOf(id), style: MtText.chip(t.ink))),
              if (trailing != null) ...[const SizedBox(width: 6), ExcludeSemantics(child: Text(trailing!, style: MtText.small(t.muted)))],
            ]),
          ),
        ),
      ),
    );
  }
}

enum BalanceView {
  /// A person's net in a group: "gets ₹612" / "owes ₹410".
  net,

  /// A friend's balance with me: "owes you ₹612" / "you owe ₹410".
  friend,

  /// My own net: "you get ₹612" / "you owe ₹410".
  mine,
}

/// Green when money comes to me (or the person), coral when it goes out.
class BalanceText extends StatelessWidget {
  const BalanceText(this.paise, {super.key, this.style, this.view = BalanceView.net});
  final int paise;
  final TextStyle? style;
  final BalanceView view;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    final base = style ?? MtText.amount(t.ink);
    if (paise == 0) return Text('settled', style: base.copyWith(color: t.muted, fontWeight: FontWeight.w600));
    return Text(
      switch (view) {
        BalanceView.net => paise > 0 ? 'gets ${money(context, paise)}' : 'owes ${money(context, -paise)}',
        BalanceView.friend => paise > 0 ? 'owes you ${money(context, paise)}' : 'you owe ${money(context, -paise)}',
        BalanceView.mine => paise > 0 ? 'you get ${money(context, paise)}' : 'you owe ${money(context, -paise)}',
      },
      style: base.copyWith(color: paise > 0 ? t.save : t.coral),
    );
  }
}

class SplitSection extends StatelessWidget {
  const SplitSection(this.title, {super.key, this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Row(children: [
        Expanded(child: Semantics(header: true, child: Text(title, style: MtText.section(t.ink)))),
        ?action,
      ]),
    );
  }
}

class SplitCard extends StatelessWidget {
  const SplitCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(16), this.color});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.mt;
    return Material(
      color: color ?? t.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Asks for a name (and optional UPI id / phone) and adds a friend.
Future<Friend?> addFriendDialog(BuildContext context, {Friend? edit}) async {
  final name = TextEditingController(text: edit?.name ?? '');
  final upi = TextEditingController(text: edit?.upi ?? '');
  final phone = TextEditingController(text: edit?.phone ?? '');
  String? err;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(edit == null ? 'Add a friend' : 'Edit ${edit.name}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, autofocus: edit == null, maxLength: 40, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name')),
            TextField(
              controller: upi,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: InputDecoration(labelText: 'UPI id (optional)', hintText: 'name@okhdfc', errorText: err),
            ),
            TextField(controller: phone, keyboardType: TextInputType.phone, maxLength: 16, decoration: const InputDecoration(labelText: 'Phone (optional, for WhatsApp)')),
            const SizedBox(height: 4),
            Text('Kept only on this phone, encrypted.', style: Theme.of(ctx).textTheme.bodySmall),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) return;
              if (upi.text.trim().isNotEmpty && !isValidUpi(upi.text)) {
                set(() => err = 'Looks like name@bank');
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  final sp = context.read<SplitStore>();
  final u = upi.text.trim(), p = phone.text.trim();
  if (edit != null) {
    final f = edit.copyWith(name: name.text.trim(), upi: u.isEmpty ? null : u, phone: p.isEmpty ? null : p, clearUpi: u.isEmpty, clearPhone: p.isEmpty);
    await sp.updateFriend(f);
    return f;
  }
  return sp.addFriend(name.text, upi: u.isEmpty ? null : u, phone: p.isEmpty ? null : p);
}
