import '../models/models.dart';
import 'parsing.dart';

/// Decides the category (and with it Need / Want / Saving) and the payment
/// mode of an imported payment.
///
/// 1. **Your history first.** If you have filed this merchant before, it goes
///    to the same category. Fixing a category in the review screen is saved
///    as an expense, so the app learns from every correction.
/// 2. **Keywords** for common Indian merchants (Swiggy → Want, rent → Need,
///    Zerodha → Saving…), then the best-matching category of that type.
/// 3. Otherwise your most-used category, flagged as a guess.
class Categorizer {
  Categorizer({required this.categories, required this.paymentModes, required List<Expense> history}) {
    final counts = <String, Map<String, int>>{};
    final overall = <String, int>{};
    for (final e in history) {
      final cat = category(e.categoryId);
      if (cat == null) continue;
      // The fallback for unknown payees is a spending category: an unknown
      // UPI / card payment is almost never a saving, and counting savings
      // here made every unmatched import snowball into the savings bucket.
      if (cat.type != SpendType.saving) overall[e.categoryId] = (overall[e.categoryId] ?? 0) + 1;
      for (final k in {merchantKey(e.description), ..._tokens(e.description)}) {
        if (k.isEmpty) continue;
        (counts[k] ??= {})[e.categoryId] = (counts[k]![e.categoryId] ?? 0) + 1;
      }
    }
    _learned = {
      for (final MapEntry(:key, :value) in counts.entries)
        key: (value.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key,
    };
    _mostUsed = overall.isEmpty ? null : (overall.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
  }

  final List<SpendCategory> categories;
  final List<PaymentMode> paymentModes;
  late final Map<String, String> _learned; // merchant key / token -> categoryId
  String? _mostUsed;

  SpendCategory? category(String id) => categories.where((c) => c.id == id).firstOrNull;

  /// Lower-case merchant without spaces/punctuation: "Swiggy Instamart" -> "swiggyinstamart".
  static String merchantKey(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static Iterable<String> _tokens(String s) =>
      s.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.length >= 4 && !_common.contains(w));

  static const _common = {'with', 'from', 'payment', 'paid', 'order', 'bill', 'store', 'shop', 'india', 'online', 'services', 'service', 'upi'};

  /// Guess for one payment. [confident] is false for pure fallbacks, so the
  /// review screen can ask you to check them.
  ({SpendCategory category, bool confident}) categorize(ImportedTxn t) {
    // 1. History: exact merchant, then any distinctive word of it.
    final exact = _learned[merchantKey(t.merchant)];
    if (exact != null && category(exact) != null) return (category: category(exact)!, confident: true);
    for (final w in _tokens(t.merchant)) {
      final id = _learned[w];
      if (id != null && category(id) != null) return (category: category(id)!, confident: true);
    }

    // 2. Keywords.
    final text = '${t.merchant} ${t.raw}'.toLowerCase();
    for (var i = 0; i < _rules.length; i++) {
      final rule = _rules[i];
      if (_ruleRx[i].hasMatch(text)) {
        final c = _bestOfType(rule.type, rule.hints);
        if (c != null) return (category: c, confident: true);
      }
    }

    // 3. Fallback.
    final c = (_mostUsed != null ? category(_mostUsed!) : null) ??
        _bestOfType(SpendType.need, const []) ??
        categories.first;
    return (category: c, confident: false);
  }

  SpendCategory? _bestOfType(SpendType type, List<String> hints) {
    final ofType = categories.where((c) => c.type == type).toList();
    if (ofType.isEmpty) return null;
    for (final h in hints) {
      final hit = ofType.where((c) => c.name.toLowerCase().contains(h)).firstOrNull;
      if (hit != null) return hit;
    }
    return ofType.first;
  }

  PaymentMode? paymentMode(ImportedTxn t) {
    final text = t.raw.toLowerCase();
    final want = switch (text) {
      _ when text.contains('credit card') || RegExp(r'\bcc\b').hasMatch(text) => ['credit'],
      _ when text.contains('debit card') || text.contains('pos ') || text.contains('card') => ['debit', 'card'],
      _ when text.contains('upi') || text.contains('vpa') || text.contains('@') => ['upi'],
      _ when RegExp(r'\b(neft|imps|rtgs|nach|ach)\b').hasMatch(text) => ['bank', 'transfer', 'net'],
      _ when text.contains('atm') || text.contains('cash') => ['cash'],
      _ => ['upi'],
    };
    for (final w in want) {
      final m = paymentModes.where((p) => p.name.toLowerCase().contains(w)).firstOrNull;
      if (m != null) return m;
    }
    return paymentModes.firstOrNull;
  }
}

/// One whole-word regex per rule, so "ola" doesn't match "cola".
final _ruleRx = [
  for (final r in _rules)
    RegExp('(?<![a-z0-9])(?:${r.words.map((w) => RegExp.escape(w.trim())).join('|')})(?![a-z0-9])'),
];

class _Rule {
  const _Rule(this.type, this.words, [this.hints = const []]);
  final SpendType type;
  final List<String> words;
  final List<String> hints; // preferred words in your category names
}

const _rules = [
  _Rule(SpendType.saving, [
    'zerodha', 'groww', 'upstox', 'kuvera', 'smallcase', 'indmoney', 'etmoney', 'angel one', 'angelone', 'paytm money',
    'mutual fund', 'mutualfund', ' sip', 'nps', 'ppf', 'recurring deposit', 'fixed deposit', ' fd ', 'sukanya', 'gold bond',
    'digital gold', 'investment', 'icclzerodha', 'bse ltd', 'nse clearing', 'iccl',
  ], ['future', 'saving', 'invest']),
  _Rule(SpendType.need, [
    'rent', 'maintenance', 'society', 'electricity', 'bescom', 'tneb', 'msedcl', 'tata power', 'adani', 'bses', 'water bill',
    'gas', 'indane', 'hp gas', 'bharat gas', 'broadband', 'act fibernet', 'airtel', 'jio', 'vodafone', ' vi ', 'bsnl',
    'recharge', 'postpaid', 'dth', 'tata play', 'insurance', 'lic', 'premium', 'emi', 'loan', 'school', 'college', 'tuition',
    'fees', 'grocery', 'groceries', 'bigbasket', 'blinkit', 'zepto', 'instamart', 'dmart', 'reliance fresh', 'more retail',
    'jiomart', 'supermarket', 'kirana', 'milk', 'dairy', 'vegetable', 'fruits', 'pharmacy', 'medical', 'chemist',
    'apollo', 'medplus', 'netmeds', 'pharmeasy', '1mg', 'hospital', 'clinic', 'doctor', 'diagnostic', 'lab',
    'petrol', 'fuel', 'diesel', 'hpcl', 'iocl', 'bpcl', 'indian oil', 'shell', 'fastag', 'metro', 'irctc', 'railway',
    'uber', 'ola', 'rapido', 'auto', 'bus', 'redbus', 'gym', 'cult', 'course', 'udemy', 'coursera', 'books',
  ], ['life', 'infra', 'need', 'bill', 'home', 'growth', 'health']),
  _Rule(SpendType.want, [
    'swiggy', 'zomato', 'restaurant', 'cafe', 'coffee', 'starbucks', 'chaayos', 'dominos', 'domino', 'pizza', 'mcdonald',
    'kfc', 'burger', 'subway', 'haldiram', 'bakery', 'dine', 'eatclub', 'box8', 'faasos', 'amazon', 'flipkart', 'myntra',
    'ajio', 'nykaa', 'meesho', 'tatacliq', 'croma', 'reliance digital', 'decathlon', 'zara', 'h&m', 'lifestyle', 'westside',
    'netflix', 'spotify', 'hotstar', 'prime video', 'youtube', 'sonyliv', 'zee5', 'bookmyshow', 'pvr', 'inox', 'cinepolis',
    'movie', 'makemytrip', 'goibibo', 'cleartrip', 'ixigo', 'yatra', 'indigo', 'air india', 'vistara', 'akasa', 'oyo',
    'airbnb', 'hotel', 'resort', 'travel', 'trip', 'steam', 'playstation', 'game', 'bar', 'pub', 'brewery', 'liquor',
    'wine', 'salon', 'spa', 'gift', 'ferns', 'igp',
  ], ['lifestyle', 'enjoy', 'want', 'fun', 'food', 'shopping']),
];
