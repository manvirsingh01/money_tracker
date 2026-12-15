import 'split_models.dart';

/// UPI pay links (NPCI standard, open GPay, PhonePe, Paytm, BHIM and bank
/// apps). Penny never handles money or a UPI PIN: the payment happens in
/// the user's own UPI app.
abstract final class Upi {
  /// upi://pay?pa=…&pn=…&am=…&cu=INR&tn=…&tr=…
  static Uri payLink({required String vpa, required String name, required int paise, String note = '', String? ref}) {
    if (!isValidUpi(vpa)) throw ArgumentError.value(vpa, 'vpa', 'not a UPI id');
    if (paise <= 0 || paise > kMaxBillPaise) throw ArgumentError.value(paise, 'paise');
    final clean = note.replaceAll(RegExp(r'[^\w .,&@()\-₹·]'), '').trim();
    final q = <String, String>{
      'pa': vpa.trim(),
      'pn': _clip(name.trim().isEmpty ? 'Friend' : name.trim(), 40),
      'am': amount(paise),
      'cu': 'INR',
      if (clean.isNotEmpty) 'tn': _clip(clean, 50),
      'tr': ?ref,
    };
    // Uri.encodeComponent, so spaces become %20 (some UPI apps reject '+').
    return Uri.parse('upi://pay?${q.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}');
  }

  /// "612.00": always two decimals, no grouping.
  static String amount(int paise) => '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';

  static String _clip(String s, int n) => s.length <= n ? s : s.substring(0, n);
}

enum RequestTone {
  chill('Chill', 'No rush 🙂'),
  nudge('Nudge', 'Quick reminder'),
  firm('Firm', 'Hey, it\'s been a while…');

  const RequestTone(this.label, this.opener);
  final String label, opener;
}

/// The text sent with a payment request (WhatsApp, SMS or any app). The
/// user sees exactly this before anything is sent.
String requestMessage({
  required String friendName,
  required int paise,
  required String money,
  required RequestTone tone,
  List<String> lines = const [],
  Uri? payLink,
}) {
  final first = friendName.trim().split(' ').first;
  final b = StringBuffer('${tone.opener}, $first!\n');
  for (final l in lines.take(6)) {
    b.writeln(l);
  }
  b.writeln('Your share: $money');
  if (payLink != null) {
    b.writeln('Pay in one tap: $payLink');
  }
  b.write('Sent with Penny');
  return b.toString();
}

/// Digits only, with country code; Indian 10-digit numbers get 91.
String? waNumber(String? phone) {
  if (phone == null) return null;
  final d = phone.replaceAll(RegExp(r'\D'), '');
  if (d.length == 10) return '91$d';
  if (d.length >= 11 && d.length <= 15) return d;
  return null;
}
