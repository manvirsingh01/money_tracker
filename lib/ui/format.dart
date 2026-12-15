import 'package:intl/intl.dart';

class Fmt {
  Fmt(this.symbol);
  final String symbol;

  late final NumberFormat _money = NumberFormat.currency(symbol: symbol, decimalDigits: 0);
  late final NumberFormat _money2 = NumberFormat.currency(symbol: symbol, decimalDigits: 2);
  late final NumberFormat _compact = NumberFormat.compactCurrency(symbol: symbol, decimalDigits: 0);

  // Non-finite values (never stored now, but be safe) show as 0 instead of
  // throwing inside a build method (security audit #11).
  String money(num v) => !v.isFinite ? _money.format(0) : (v % 1 == 0 ? _money : _money2).format(v);
  String compact(num v) => !v.isFinite ? _money.format(0) : (v.abs() < 10000 ? _money.format(v) : _compact.format(v));

  static final month = DateFormat('MMMM yyyy');
  static final monthShort = DateFormat('MMM');
  static final monthYearShort = DateFormat('MMM yy');
  static final day = DateFormat('EEE, d MMM');
  static final dayFull = DateFormat('EEEE, d MMMM yyyy');
  static final dayShort = DateFormat('d MMM');
  static final weekday1 = DateFormat('E');
}

String relativeDay(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  if (diff > 1 && diff < 7) return DateFormat('EEEE').format(d);
  return d.year == now.year ? Fmt.day.format(d) : Fmt.dayFull.format(d);
}
