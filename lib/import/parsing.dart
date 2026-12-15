/// Turns bank SMS and downloaded statements (Paytm, banks) into
/// [ImportedTxn]s. Pure Dart, so every rule here is unit-tested.
library;

/// One payment found in an SMS or a statement row.
class ImportedTxn {
  const ImportedTxn({
    required this.date,
    required this.amount,
    required this.merchant,
    required this.isDebit,
    required this.raw,
    this.ref,
    this.source = 'stmt',
  });

  final DateTime date;
  final double amount; // always positive
  final String merchant; // cleaned payee, e.g. "Swiggy"
  final bool isDebit; // money out (an expense) vs money in
  final String? ref; // UPI ref / UTR / cheque no, when present
  final String raw; // the original SMS / narration
  final String source; // 'sms' | 'stmt'

  /// Stable key used to skip payments imported before, from SMS or a
  /// statement alike: the UPI ref / UTR (last 12 digits, as statements pad
  /// it with zeros), else date + amount + payee.
  String get key {
    final digits = ref?.replaceAll(RegExp(r'\D'), '') ?? '';
    if (digits.length >= 6) return 'ref:${digits.length > 12 ? digits.substring(digits.length - 12) : digits}';
    return 'd:${date.year}-${date.month}-${date.day}:${amount.toStringAsFixed(2)}:${merchant.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}';
  }
}

// ---------------------------------------------------------------- amounts

final _amountRx = RegExp(r'(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)', caseSensitive: false);

/// "Rs. 1,234.50", "-₹250", "1,000 Dr", "(500.00)" -> 1234.5 / -250 / -1000 / -500.
/// Returns null for blanks and non-numbers.
double? parseAmount(String? s) {
  if (s == null) return null;
  var t = s.trim();
  if (t.isEmpty || t == '-') return null;
  var neg = false;
  if (t.startsWith('(') && t.endsWith(')')) {
    neg = true;
    t = t.substring(1, t.length - 1);
  }
  final lower = t.toLowerCase();
  if (RegExp(r'\bdr\.?$').hasMatch(lower)) neg = true;
  t = t.replaceAll(RegExp(r'(rs\.?|inr|₹|dr\.?$|cr\.?$|,|\s)', caseSensitive: false), '');
  if (t.startsWith('-')) {
    neg = !neg;
    t = t.substring(1);
  } else if (t.startsWith('+')) {
    t = t.substring(1);
  }
  final v = double.tryParse(t);
  if (v == null) return null;
  return neg ? -v : v;
}

// ------------------------------------------------------------------ dates

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
};

/// Understands the formats Indian banks and Paytm use:
/// 15/12/2026, 15-12-26, 15.12.2026, 2026-12-15, 15 Dec 2026, 15-Dec-26,
/// 15Dec26, "15 Dec 2026, 10:30 AM" and Excel serial numbers (46371).
DateTime? parseFlexibleDate(String? s) {
  if (s == null) return null;
  final t = s.trim();
  if (t.isEmpty) return null;

  // Excel serial date (days since 1899-12-30).
  final serial = double.tryParse(t);
  if (serial != null) {
    if (serial > 20000 && serial < 80000) {
      final d = DateTime(1899, 12, 30).add(Duration(days: serial.floor()));
      return DateTime(d.year, d.month, d.day);
    }
    return null;
  }

  int year(String y) {
    final v = int.parse(y);
    return y.length <= 2 ? 2000 + v : v;
  }

  DateTime? valid(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final r = DateTime(y, m, d);
    return r.month == m ? r : null;
  }

  // yyyy-mm-dd (ISO, possibly with time)
  var m = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})').firstMatch(t);
  if (m != null) return valid(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));

  // dd-mm-yyyy / dd/mm/yy / dd.mm.yyyy (Indian day-first order)
  m = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b').firstMatch(t);
  if (m != null) return valid(year(m[3]!), int.parse(m[2]!), int.parse(m[1]!));

  // dd Mon yyyy / dd-Mon-yy / ddMonyy
  m = RegExp(r'^(\d{1,2})[\s\-/]*([A-Za-z]{3})[A-Za-z]*[\s\-/,]*(\d{2,4})\b').firstMatch(t);
  if (m != null) {
    final mo = _months[m[2]!.toLowerCase()];
    if (mo != null) return valid(year(m[3]!), mo, int.parse(m[1]!));
  }

  // Mon dd, yyyy
  m = RegExp(r'^([A-Za-z]{3})[A-Za-z]*\s+(\d{1,2}),?\s+(\d{4})').firstMatch(t);
  if (m != null) {
    final mo = _months[m[1]!.toLowerCase()];
    if (mo != null) return valid(int.parse(m[3]!), mo, int.parse(m[2]!));
  }
  return null;
}

// --------------------------------------------------------------- merchants

const _noise = {
  'upi', 'vpa', 'dr', 'cr', 'p2a', 'p2m', 'payment', 'paid', 'to', 'from', 'transfer', 'trf', 'ref', 'refno',
  'imps', 'neft', 'rtgs', 'mmt', 'ib', 'mb', 'pos', 'ecom', 'txn', 'ach', 'na', 'null', 'sent', 'using', 'via',
  'collect', 'request', 'debit', 'credit', 'bil', 'onl', 'inb', 'bank', 'ltd', 'pvt', 'private', 'limited',
};

/// Bank IFSC-style prefixes that appear inside UPI narrations.
final _bankCode = RegExp(r'^[A-Z]{4}0?[A-Z0-9]{0,6}$');

String _titleCase(String s) => s
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

/// Pulls a readable payee out of a narration:
/// "UPI/DR/434512345678/SWIGGY/YESB/swiggy@ybl/Payment" -> "Swiggy",
/// "zomato.order@axisbank" -> "Zomato", "POS 4321 DMART AVENUE" -> "Dmart Avenue".
String cleanMerchant(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return 'Unknown';

  // Paytm: "Paid to Swiggy", "Money sent to Rahul Kumar"
  final paidTo = RegExp(r'^(?:paid|money sent|sent|transferred|payment)\s+to\s+(.+)$', caseSensitive: false).firstMatch(s);
  if (paidTo != null) s = paidTo[1]!;

  // A bare VPA: use the part before @, minus digits / separators.
  final vpaOnly = RegExp(r'^([A-Za-z0-9._-]+)@[A-Za-z]+$').firstMatch(s);
  if (vpaOnly != null) return _fromVpa(vpaOnly[1]!);

  // "UPI-SWIGGY-SWIGGY@YBL-..." (HDFC) uses hyphens; others use slashes.
  final coded = RegExp(r'^(upi|neft|imps|rtgs|pos|ach|nach|mmt|ib|bil|atw|nwd|eaw|ecom|vps|vin)[-/ ]', caseSensitive: false).hasMatch(s);
  final parts = s.split(coded ? RegExp(r'[/|\\-]+|:') : RegExp(r'[/|\\]+|\s-\s|:'));
  if (parts.length > 1) {
    for (final p in parts) {
      final w = p.trim();
      if (w.isEmpty) continue;
      if (w.contains('@')) continue; // VPA, used only as a fallback
      if (RegExp(r'^[\d\sX*x]+$').hasMatch(w)) continue; // numbers / masked a/c
      if (_noise.contains(w.toLowerCase())) continue;
      if (w.length <= 11 && _bankCode.hasMatch(w)) continue;
      if (w.replaceAll(RegExp(r'[^A-Za-z]'), '').length < 3) continue;
      return _titleCase(w.replaceAll(RegExp(r'\s+'), ' '));
    }
    final vpa = parts.map((p) => p.trim()).firstWhere((p) => p.contains('@'), orElse: () => '');
    if (vpa.isNotEmpty) return _fromVpa(vpa.split('@').first);
  }

  // Single phrase: drop leading noise words and long numbers.
  final words = s
      .split(RegExp(r'\s+'))
      .where((w) => !_noise.contains(w.toLowerCase()) && !RegExp(r'^[\dX*x#-]{4,}$').hasMatch(w))
      .toList();
  final out = words.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return out.isEmpty ? 'Unknown' : _titleCase(out.length > 40 ? out.substring(0, 40) : out);
}

String _fromVpa(String user) {
  final name = user
      .replaceAll(RegExp(r'[._-]+'), ' ')
      .replaceAll(RegExp(r'\d+'), ' ')
      .split(' ')
      .where((w) => w.length > 1 && !const {'paytmqr', 'bharatpe', 'gpay', 'phonepe', 'q', 'paytm', 'ybl', 'okaxis', 'okicici', 'oksbi', 'okhdfcbank', 'order', 'pay', 'payment', 'upi', 'merchant'}.contains(w.toLowerCase()))
      .join(' ');
  return name.trim().isEmpty ? 'UPI payment' : _titleCase(name);
}

// --------------------------------------------------------------------- SMS

final _debitWords = RegExp(
    r'\b(debited|debit|spent|paid|sent|withdrawn|withdrawal|purchase|purchased|dr\.?|transferred|deducted)\b',
    caseSensitive: false);
final _creditWords = RegExp(r'\b(credited|received|deposited|refund(?:ed)?|cr\.?)\b', caseSensitive: false);
final _skipWords = RegExp(
    r'\b(otp|one time password|will be debited|due (?:on|date|by)|is due|request(?:ed)? (?:of|for|from)|collect request|'
    r'declined|failed|unsuccessful|reversed|reversal|offer|cashback offer|win|pre-approved|loan offer|e-mandate|autopay (?:set|registered)|minimum amount due|statement)\b',
    caseSensitive: false);

/// Reads a bank / UPI transaction SMS. Returns null for OTPs, reminders,
/// offers, failed payments and anything that is not a completed transaction.
ImportedTxn? parseBankSms(String body, DateTime received, {String sender = ''}) {
  final text = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (_skipWords.hasMatch(text)) return null;
  // Personal numbers can't send bank alerts; banks use alphanumeric sender IDs.
  if (RegExp(r'^\+?\d{10,13}$').hasMatch(sender.trim())) return null;

  final amt = _amountRx.firstMatch(text) ?? RegExp(r'\b(?:debited|credited)\s+(?:by|for|with)\s+([0-9][0-9,]*(?:\.[0-9]{1,2})?)', caseSensitive: false).firstMatch(text);
  if (amt == null) return null;
  final amount = double.tryParse(amt[1]!.replaceAll(',', ''));
  if (amount == null || amount <= 0) return null;

  final debitAt = _debitWords.firstMatch(text)?.start;
  final creditAt = _creditWords.firstMatch(text)?.start;
  if (debitAt == null && creditAt == null) return null;
  // "debited ... and credited to X" is still a debit: the first verb wins.
  final isDebit = debitAt != null && (creditAt == null || debitAt <= creditAt);

  // The reference must contain a digit, so "UPI user" is never taken for one.
  final ref = RegExp(r'(?:upi\s*ref(?:erence)?(?:\s*no)?|upi|ref(?:erence)?\s*(?:no|number|id)?|refno|utr|txn\s*(?:id|no))[\s.:#-]*([A-Za-z]*\d[A-Za-z0-9]{5,})',
          caseSensitive: false)
      .firstMatch(text)?[1];

  return ImportedTxn(
    date: DateTime(received.year, received.month, received.day),
    amount: amount,
    merchant: _smsMerchant(text, isDebit),
    isDebit: isDebit,
    ref: ref,
    raw: body,
    source: 'sms',
  );
}

String _smsMerchant(String t, bool debit) {
  final stop = r'(?=\s+(?:on|ref|refno|upi|via|using|from|avl|avbl|bal|info|txn|for|dated|at\s+\d)\b|[.;,(]|$)';
  final patterns = debit
      ? [
          RegExp(r'\bto\s+vpa\s+(\S+@\S+)', caseSensitive: false),
          RegExp(r';\s*([A-Za-z][A-Za-z0-9 &.\x27-]{2,40}?)\s+credited', caseSensitive: false),
          RegExp(r'\btrf\s+to\s+([A-Za-z][A-Za-z0-9 &.\x27-]{1,40}?)' + stop, caseSensitive: false),
          RegExp(r'\b(?:paid|sent|transferred)\s+to\s+([A-Za-z0-9][A-Za-z0-9 &@.\x27-]{1,40}?)' + stop, caseSensitive: false),
          RegExp(r'\bto\s+([A-Za-z0-9][A-Za-z0-9 &@.\x27-]{1,40}?)' + stop, caseSensitive: false),
          RegExp(r'\bat\s+([A-Za-z][A-Za-z0-9 &.\x27-]{1,40}?)' + stop, caseSensitive: false),
          RegExp(r'\binfo[:\s-]+([A-Za-z0-9/@ ._-]{3,60})', caseSensitive: false),
        ]
      : [
          RegExp(r'\b(?:by|from)\s+vpa\s+(\S+@[A-Za-z]+)', caseSensitive: false),
          RegExp(r'\bfrom\s+(?:vpa\s+)?([A-Za-z0-9][A-Za-z0-9 &@.\x27-]{1,40}?)' + stop, caseSensitive: false),
          RegExp(r'\bby\s+([A-Za-z][A-Za-z0-9 &@.\x27-]{1,40}?)' + stop, caseSensitive: false),
        ];
  for (final p in patterns) {
    final m = p.firstMatch(t);
    if (m == null) continue;
    final cand = m[1]!.trim();
    // "to A/c XX1234" is our own account, not a payee.
    if (RegExp(r'^(a/?c|acct|account|your|xx|\*)', caseSensitive: false).hasMatch(cand)) continue;
    final name = cleanMerchant(cand);
    if (name != 'Unknown') return name;
  }
  return debit ? 'Bank payment' : 'Money received';
}

// --------------------------------------------------------------- statements

/// Column roles found in a statement header row.
class _Cols {
  int? date, desc, extra, debit, credit, amount, type, ref, status;
}

bool _has(String h, List<String> words) => words.any(h.contains);

_Cols? _detect(List<String> header) {
  final c = _Cols();
  for (var i = 0; i < header.length; i++) {
    final h = header[i].toLowerCase().trim();
    if (h.isEmpty) continue;
    if (c.date == null && _has(h, ['txn date', 'transaction date', 'tran date', 'date']) && !h.contains('value')) {
      c.date = i;
    } else if (c.desc == null && _has(h, ['narration', 'description', 'particular', 'transaction details', 'details', 'remarks', 'payee', 'merchant'])) {
      c.desc = i;
    } else if (c.extra == null && _has(h, ['other transaction details', 'upi id', 'vpa'])) {
      c.extra = i;
    } else if (c.debit == null && _has(h, ['debit', 'withdrawal', 'dr amount', 'paid out', 'money out'])) {
      c.debit = i;
    } else if (c.credit == null && _has(h, ['credit', 'deposit', 'cr amount', 'paid in', 'money in'])) {
      c.credit = i;
    } else if (c.ref == null && _has(h, ['ref', 'utr', 'chq', 'cheque', 'transaction id', 'txn id'])) {
      c.ref = i;
    } else if (c.status == null && h.contains('status')) {
      c.status = i;
    } else if (c.type == null && (h == 'type' || _has(h, ['dr/cr', 'cr/dr', 'debit/credit', 'txn type', 'transaction type']))) {
      c.type = i;
    } else if (c.amount == null && h.contains('amount')) {
      c.amount = i;
    }
  }
  // Value date as a last resort.
  if (c.date == null) {
    final i = header.indexWhere((h) => h.toLowerCase().contains('date'));
    if (i >= 0) c.date = i;
  }
  final ok = c.date != null && (c.debit != null || c.amount != null) && (c.desc != null || c.extra != null);
  return ok ? c : null;
}

/// Reads statement rows (from CSV or Excel). Finds the header row on its
/// own, so bank letterheads and summary lines above it are fine.
/// Returns the debits and credits it understood.
List<ImportedTxn> parseStatementRows(List<List<String>> rows) {
  _Cols? cols;
  var start = 0;
  for (var i = 0; i < rows.length && i < 60; i++) {
    cols = _detect(rows[i]);
    if (cols != null) {
      start = i + 1;
      break;
    }
  }
  if (cols == null) return const [];
  String cell(List<String> r, int? i) => i == null || i >= r.length ? '' : r[i].trim();

  final out = <ImportedTxn>[];
  for (final r in rows.skip(start)) {
    final date = parseFlexibleDate(cell(r, cols.date));
    if (date == null) continue; // totals, blank lines, footers
    final status = cell(r, cols.status).toLowerCase();
    if (status.isNotEmpty && _has(status, ['fail', 'pending', 'declin', 'revers'])) continue;

    double? amount;
    bool? debit;
    final dr = parseAmount(cell(r, cols.debit))?.abs();
    final cr = parseAmount(cell(r, cols.credit))?.abs();
    if (cols.debit != null && dr != null && dr > 0) {
      amount = dr;
      debit = true;
    } else if (cols.credit != null && cr != null && cr > 0) {
      amount = cr;
      debit = false;
    } else if (cols.amount != null) {
      final raw = cell(r, cols.amount);
      final v = parseAmount(raw);
      if (v != null && v != 0) {
        amount = v.abs();
        final type = cell(r, cols.type).toLowerCase();
        if (type.isNotEmpty) {
          debit = _has(type, ['dr', 'debit', 'paid', 'sent', 'withdraw']);
        } else {
          final lowerRaw = raw.toLowerCase();
          debit = v < 0 || lowerRaw.contains('dr');
          // Paytm writes "+ Rs.500" for money in and "- Rs.250" for money out.
          if (lowerRaw.trim().startsWith('+') || lowerRaw.contains('cr')) debit = false;
        }
      }
    }
    if (amount == null || debit == null) continue;

    final desc = cell(r, cols.desc);
    final extra = cell(r, cols.extra);
    final ref = cell(r, cols.ref).replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    var merchant = cleanMerchant(desc.isNotEmpty ? desc : extra);
    if ((merchant == 'Unknown' || merchant == 'UPI payment') && extra.isNotEmpty) merchant = cleanMerchant(extra);
    out.add(ImportedTxn(
      date: date,
      amount: amount,
      merchant: merchant,
      isDebit: debit,
      ref: ref.length >= 6 ? ref : null,
      raw: [desc, extra].where((s) => s.isNotEmpty).join(' · '),
    ));
  }
  return out;
}

/// Minimal RFC 4180 CSV reader (quoted fields, "" escapes, CRLF).
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final f = StringBuffer();
  var q = false;
  final s = text.startsWith('\uFEFF') ? text.substring(1) : text;
  // Some European-style exports use ';' between fields.
  final firstLine = s.split('\n').first;
  final sep = ';'.allMatches(firstLine).length > ','.allMatches(firstLine).length ? ';' : ',';
  for (var i = 0; i < s.length; i++) {
    final ch = s[i];
    if (q) {
      if (ch == '"') {
        if (i + 1 < s.length && s[i + 1] == '"') {
          f.write('"');
          i++;
        } else {
          q = false;
        }
      } else {
        f.write(ch);
      }
    } else if (ch == '"') {
      q = true;
    } else if (ch == sep) {
      row.add(f.toString());
      f.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < s.length && s[i + 1] == '\n') i++;
      row.add(f.toString());
      f.clear();
      if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
    } else {
      f.write(ch);
    }
  }
  row.add(f.toString());
  if (row.any((c) => c.trim().isNotEmpty)) rows.add(row);
  return rows;
}

// ------------------------------------------------------------ pasted / shared SMS

final _dateInText = RegExp(
    r'\b(\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}|\d{1,2}[\s\-/]?[A-Za-z]{3,9}[\s\-/,]*\d{2,4})\b');

/// The transaction date written inside an SMS ("on 12-12-26", "dt 03Dec26"),
/// if any. Dates in the future or more than two years back are ignored.
DateTime? dateInSms(String text, DateTime today) {
  final t0 = DateTime(today.year, today.month, today.day);
  for (final m in _dateInText.allMatches(text)) {
    final d = parseFlexibleDate(m[1]);
    if (d == null) continue;
    if (d.isAfter(t0) || t0.difference(d).inDays > 730) continue;
    return d;
  }
  return null;
}

/// Reads bank SMS that you pasted or shared into the app: one message, or many
/// separated by blank lines (or one per line). No SMS permission is involved:
/// only the text you chose to share is read. Each message's own date is used
/// when it has one, otherwise [today].
List<ImportedTxn> parsePastedSms(String text, {DateTime? today}) {
  final now = today ?? DateTime.now();
  final clean = text.replaceAll('\r\n', '\n').trim();
  if (clean.isEmpty) return const [];
  if (clean.length > 500000) throw const FormatException('That is too much text at once. Paste fewer messages.');

  ImportedTxn? one(String msg) {
    final d = dateInSms(msg, now) ?? DateTime(now.year, now.month, now.day);
    return parseBankSms(msg, d);
  }

  List<ImportedTxn> parseChunks(Iterable<String> chunks) =>
      [for (final c in chunks.map((c) => c.trim()).where((c) => c.isNotEmpty)) ?one(c)];

  final byBlank = clean.split(RegExp(r'\n\s*\n'));
  if (byBlank.length > 1) return parseChunks(byBlank);
  // A single block: either one multi-line SMS or one message per line.
  final perLine = parseChunks(clean.split('\n'));
  if (perLine.length >= 2) return perLine;
  return parseChunks([clean.replaceAll('\n', ' ')]);
}
