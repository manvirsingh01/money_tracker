// Turns receipt OCR text into items, tax, service, tip, discount and
// total. Pure Dart rules tuned for Indian bills (CGST + SGST, service
// charge, packing, round off). Runs fully on the phone.

class ReceiptLine {
  const ReceiptLine(this.name, this.qty, this.linePaise);
  final String name;
  final int qty;
  final int linePaise;
}

class ParsedReceipt {
  const ParsedReceipt({
    this.merchant,
    this.items = const [],
    this.taxPaise = 0,
    this.servicePaise = 0,
    this.tipPaise = 0,
    this.discountPaise = 0,
    this.totalPaise,
  });
  final String? merchant;
  final List<ReceiptLine> items;
  final int taxPaise, servicePaise, tipPaise, discountPaise;
  final int? totalPaise; // printed total, if found

  int get itemsPaise => items.fold(0, (s, i) => s + i.linePaise);
  int get computedPaise => itemsPaise + taxPaise + servicePaise + tipPaise - discountPaise;

  /// Printed total minus what the lines add up to (0 = matches).
  int get mismatchPaise => totalPaise == null ? 0 : totalPaise! - computedPaise;
  bool get matches => mismatchPaise.abs() <= 100; // within ₹1
  bool get isEmpty => items.isEmpty && totalPaise == null;
}

final _amountAtEnd = RegExp(r'(-?)(?:rs\.?|₹|inr)?\s*(\d{1,3}(?:,\d{2,3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)\s*(?:cr|dr|/-)?\s*$', caseSensitive: false);
final _skip = RegExp(
  r'gstin|gst\s*no|fssai|ph(one)?\s*[:.]|mob(ile)?|tel\b|table|tbl|kot\b|bill\s*no|invoice|order\s*(no|id)|date|time|cashier|'
  r'server|steward|guest|cover|pax|thank|visit\s*again|www\.|\.com|upi\s*id|card\s*no|txn|auth|hsn|sac\b|^\W*$|^\d{4,}$',
  caseSensitive: false,
);
final _totalWord = RegExp(r'\b(grand\s*total|net\s*(amount|payable|total)|amount\s*(payable|due)|total\s*(amount|payable|due)?|to\s*pay|bill\s*amount)\b', caseSensitive: false);
final _subTotal = RegExp(r'\bsub\s*-?\s*total|\bitem\s*total|\bbasic\s*amount', caseSensitive: false);
final _tax = RegExp(r'\b(c\s*gst|s\s*gst|i\s*gst|u\s*gst|gst|vat|tax(es)?|cess)\b', caseSensitive: false);
final _service = RegExp(r'service\s*(charge|chg|tax)?|\bsc\b|packing|packaging|delivery\s*(fee|charge)|platform\s*fee|convenience', caseSensitive: false);
final _tip = RegExp(r'\btip\b|gratuity', caseSensitive: false);
final _discount = RegExp(r'discount|\bdisc\b|\boff\b|coupon|promo|savings|\bless\b', caseSensitive: false);
final _roundOff = RegExp(r'round(ed|ing)?\s*off|\br/?o\b', caseSensitive: false);
final _qtyRate = RegExp(r'^(.*?[a-zA-Z].*?)\s+(\d{1,3})\s*(?:x|@|\*)?\s+(\d+(?:\.\d{1,2})?)\s*$', caseSensitive: false);
final _leadQty = RegExp(r'^(\d{1,2})\s*(?:x|\*|nos?\.?)?\s+(.*[a-zA-Z].*)$', caseSensitive: false);

int _paise(String s) {
  final v = double.tryParse(s.replaceAll(',', '')) ?? 0;
  return (v * 100).round();
}

String _tidy(String s) => s
    .replaceAll(RegExp(r'[|_*=~]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAll(RegExp(r'^[\W\d]+(?=[A-Za-z])'), '')
    .trim();

/// Parses OCR text (one receipt row per line).
ParsedReceipt parseReceipt(String text) {
  final rows = text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  String? merchant;
  final items = <ReceiptLine>[];
  var tax = 0, service = 0, tip = 0, discount = 0, roundOff = 0;
  int? total;
  var seenTotal = false;

  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (merchant == null && i < 4 && RegExp(r'[A-Za-z]{3,}').hasMatch(row) && !_amountAtEnd.hasMatch(row) && !_skip.hasMatch(row)) {
      merchant = _tidy(row);
      continue;
    }
    final m = _amountAtEnd.firstMatch(row);
    if (m == null) continue;
    final label = row.substring(0, m.start).trim();
    if (!RegExp(r'[A-Za-z]').hasMatch(label)) continue;
    var amt = _paise(m.group(2)!);
    final negative = m.group(1) == '-';
    if (amt <= 0 || amt > 1000000000) continue;
    // "CGST @2.5%" → strip the rate so it isn't read as a price.
    final l = label.replaceAll(RegExp(r'@?\s*\d+(\.\d+)?\s*%'), '').trim();

    if (_subTotal.hasMatch(l)) continue;
    if (_roundOff.hasMatch(l)) {
      roundOff += negative ? -amt : amt;
      continue;
    }
    if (_totalWord.hasMatch(l) && !_tax.hasMatch(l)) {
      // The last "grand total" wins; later totals (e.g. "total qty") are ignored once found.
      if (!seenTotal || RegExp('grand|net|payable', caseSensitive: false).hasMatch(l)) total = amt;
      seenTotal = true;
      continue;
    }
    if (seenTotal) continue; // payment lines after the total (cash, change, UPI)
    if (_skip.hasMatch(l)) continue;
    if (_discount.hasMatch(l)) {
      discount += amt;
      continue;
    }
    if (_tip.hasMatch(l)) {
      tip += amt;
      continue;
    }
    if (_service.hasMatch(l)) {
      service += amt;
      continue;
    }
    if (_tax.hasMatch(l)) {
      tax += amt;
      continue;
    }
    if (negative) continue;

    // Item: "Paneer Tikka 2 180.00 360.00", "2 x Naan 80", "Coke 60".
    var name = l;
    var qty = 1;
    final qr = _qtyRate.firstMatch(l);
    if (qr != null) {
      final q = int.parse(qr.group(2)!);
      final rate = _paise(qr.group(3)!);
      // Accept "qty rate" only when qty × rate is the line amount.
      if (q > 0 && (q * rate - amt).abs() <= q) {
        name = qr.group(1)!;
        qty = q;
      } else if (q > 0 && q < 50 && rate == amt) {
        name = qr.group(1)!;
        qty = q;
      }
    } else {
      final lq = _leadQty.firstMatch(l);
      if (lq != null) {
        qty = int.parse(lq.group(1)!).clamp(1, 99);
        name = lq.group(2)!;
      }
    }
    name = _tidy(name);
    if (name.length < 2 || name.length > 60) continue;
    if (amt > 0) items.add(ReceiptLine(name, qty, amt));
    amt = 0;
  }
  // Round-off makes the printed total match; fold it into tax.
  tax += roundOff;
  return ParsedReceipt(
    merchant: merchant,
    items: items,
    taxPaise: tax,
    servicePaise: service,
    tipPaise: tip,
    discountPaise: discount,
    totalPaise: total,
  );
}

/// True if every number the model gave us appears in the OCR text (the
/// "no invented numbers" guard from the AI plan).
bool receiptGrounded(ParsedReceipt r, String ocr) {
  final text = ocr.replaceAll(',', '');
  bool has(int paise) {
    if (paise == 0) return true;
    final r = paise ~/ 100, p = paise % 100;
    return text.contains(p == 0 ? '$r' : '$r.${p.toString().padLeft(2, '0')}') || (p % 10 == 0 && text.contains('$r.${p ~/ 10}'));
  }

  return r.items.every((i) => has(i.linePaise)) && (r.totalPaise == null || has(r.totalPaise!));
}
