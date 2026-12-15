import '../logic/validation.dart';
import 'intent.dart';

/// The always-available parser: regexes and keywords, English and common
/// Hinglish. Works offline, instantly, on every phone. It is also the
/// fallback whenever an on-device model is missing, slow or wrong.
class RuleEngine {
  const RuleEngine();

  static final _amountRx = RegExp(
    r'(?:₹|\brs\.?|\binr)?\s*(\d{1,3}(?:,\d{2,3})+(?:\.\d+)?|\d+(?:\.\d+)?)\s*(k\b|thousand\b|hazaar\b|hazar\b|lakh\b|lac\b|l\b)?',
    caseSensitive: false,
  );

  /// Splits "paid 500 for movie, and what's left?" into clauses. Commas
  /// inside numbers ("1,200") are kept.
  static List<String> clauses(String text) {
    final protected = text.replaceAllMapped(RegExp(r'(\d),(\d)'), (m) => '${m[1]}\u0000${m[2]}');
    return protected
        .split(RegExp(r'(?:[;?!\n]|,|(?<!\b(?:rs|no|vs|mr|dr))\.(?!\d)|\b(?:and then|and also|and|also|then|aur|plus)\b)', caseSensitive: false))
        .map((s) => s.replaceAll('\u0000', ',').trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// First money amount in [s] ("1.5k" = 1500, "₹1,200" = 1200, "2 lakh").
  static double? amountIn(String s) {
    for (final m in _amountRx.allMatches(s)) {
      // Skip parts of dates and times ("12/12", "10:30", "2026-12-01").
      final before = m.start > 0 ? s[m.start - 1] : ' ';
      final after = m.end < s.length ? s[m.end] : ' ';
      if ('/:-'.contains(before) || '/:'.contains(after) || (after == '-' && m[2] == null)) continue;
      final rest = s.substring(m.end).toLowerCase();
      if (m[2] == null && RegExp(r'^\s*(?:(?:st|nd|rd|th)\b|%|am\b|pm\b|days?\b|weeks?\b|months?\b|times?\b)').hasMatch(rest)) continue;
      var v = double.tryParse(m[1]!.replaceAll(',', ''));
      if (v == null) continue;
      switch (m[2]?.toLowerCase()) {
        case 'k' || 'thousand' || 'hazaar' || 'hazar':
          v *= 1000;
        case 'lakh' || 'lac' || 'l':
          v *= 100000;
      }
      if (v > 0 && v <= kMaxAmount && v.isFinite) return v;
    }
    return null;
  }

  static bool _has(String s, String pattern) => RegExp(pattern, caseSensitive: false).hasMatch(s);

  static const _spendVerb =
      r'\b(spent|spend|spending|paid|pay|paying|bought|buy|gave|give|kharch\w*|diya|diye|dala|daala|liya|liye|lagaya|lage|lagi|cost|costs|ordered|order)\b';
  static const _question =
      r"(\?|\bhow much\b|\bhow many\b|\btotal\b|\bkitna\b|\bkitne\b|\bleft\b|\bremaining\b|\bbacha\b|\bbache\b|\bwhat'?s\b|\bwhat is\b|\bam i\b|\bdid i\b|\bshow\b|\btell me\b)";

  List<PennyIntent> parse(String text, {required DateTime today, List<String> categories = const []}) {
    final out = <PennyIntent>[];
    for (final c in clauses(text)) {
      final i = _clause(c, today, categories);
      if (i == null) continue;
      // "spent 30 on chai and coffee": the tail has no amount of its own.
      if (i is UnknownIntent) continue;
      if (i is SmallTalkIntent && out.isNotEmpty) continue;
      out.add(i);
    }
    if (out.isEmpty) {
      final whole = _clause(text, today, categories);
      out.add(whole ?? const UnknownIntent());
    }
    return out;
  }

  PennyIntent? _clause(String raw, DateTime today, List<String> categories) {
    final s = raw.toLowerCase().trim();
    if (s.isEmpty) return null;

    // Undo / delete the last expense.
    if (_has(s, r'^(undo|undo that|undo it)$|\b(delete|remove|cancel|hatao|hata do)\b.*\b(that|last|it|previous|pichla)\b|\bundo\b')) {
      return const DeleteLastIntent();
    }

    final amount = amountIn(s);

    // "change that to 40", "make it 45", "that was by card".
    if (_has(s, r'\b(change|make|edit|update|correct|fix)\b.*\b(that|it|last|previous)\b|^(no|actually)\b.*\b(it was|that was)\b|^(it|that) was\b')) {
      final mode = paymentModeWord(s);
      if (amount != null && !_has(s, r'\b(on|for|by|via)\b\s+[a-z]')) {
        return EditLastIntent(field: 'amount', value: '$amount');
      }
      if (mode != null) return EditLastIntent(field: 'payment_mode', value: mode);
      if (amount != null) return EditLastIntent(field: 'amount', value: '$amount');
      final d = dateWord(s);
      if (d != null) return EditLastIntent(field: 'date', value: d);
    }

    // Savings plan.
    if (_has(s, r'\b(save more|savings plan|saving plan|budget plan|make (this|it|me)? ?a plan|plan\b|reserve|target|goal|bachana|bachat|save up|help me save|want to save|wanna save|need to save)\b') ||
        (_has(s, r'\bsave\b') && amount != null)) {
      final pct = RegExp(r'(\d{1,2}(?:\.\d+)?)\s*%').firstMatch(s);
      return SavingsPlanIntent(
        targetAmount: pct == null ? amount : null,
        targetPercent: pct == null ? null : double.tryParse(pct[1]!),
        nextMonth: _has(s, r'\bnext month\b|\bagle mahine\b'),
      );
    }

    // Advice.
    if (_has(s, r'\b(reduce|cut|cutting|spend less|spending less|less money|lower|tips?|advice|advise|suggest\w*|kam kar\w*|kam karna|overspend\w*|where (does|did|is) (my )?money go|save money|saving money|how (can|do|should) i save|improve)\b')) {
      return AdviceIntent(focus: categoryIn(s, categories) ?? bucketIn(s));
    }

    final question = _has(s, _question);
    final spendVerb = _has(s, _spendVerb);

    // Add an expense: an amount plus something that says it was spent, or a
    // short "chai 30" / "30 chai" note.
    if (amount != null && !question) {
      final words = describe(raw).split(' ').where((w) => w.isNotEmpty).length;
      if (spendVerb || _has(s, r'\b(on|for|at|ka|ki|ke|pe|par)\b') || (words >= 1 && words <= 4)) {
        return AddExpenseIntent(
          amount: amount,
          description: describe(raw),
          paymentMode: paymentModeWord(s),
          date: dateWord(s) ?? 'today',
        );
      }
    }

    // Questions about the numbers.
    final periodKey = periodIn(s, today);
    if (question || periodKey != null || _has(s, r'\b(budget|spent|spending|expenses?|kharcha|limit|average|biggest|top|compare|status|summary)\b')) {
      if (amount != null && spendVerb && !question) return null;
      final bucket = bucketIn(s);
      final category = categoryIn(s, categories);
      final metric = switch (s) {
        _ when _has(s, r'\b(compare\w*|vs\.?|versus|than last|than previous|more than last|less than last)\b') => QueryMetric.comparePrevious,
        _ when _has(s, r'\bweekly\b.*\blimit\b|\bweek(ly)? limit\b|\blimit\b') => QueryMetric.weeklyLimitStatus,
        _ when _has(s, r'\b(average|avg|per day|daily|a day)\b') => QueryMetric.averageDaily,
        _ when _has(s, r'\b(biggest|largest|highest|most expensive|costliest|sabse bada)\b') => QueryMetric.biggestExpense,
        _ when _has(s, r'\b(top|most on|where.*(money|spend)|which categor\w*|breakdown)\b') => QueryMetric.topCategories,
        _ when _has(s, r'\b(how many|count|number of|kitni baar)\b') => QueryMetric.count,
        _ when _has(s, r'\b(over budget|on track|within budget|under budget|budget status|status)\b') => QueryMetric.bucketStatus,
        _ when _has(s, r'\b(left|remaining|remain|bacha|bache|bachi|available|can i (still )?spend)\b') =>
          bucket != null ? QueryMetric.bucketStatus : QueryMetric.leftToSpend,
        _ when category != null => QueryMetric.categoryTotal,
        _ when bucket != null => QueryMetric.bucketStatus,
        _ => QueryMetric.totalSpent,
      };
      return QueryIntent(metric: metric, period: periodKey ?? 'this_month', category: category, bucket: bucket);
    }

    if (_has(s, r'^(hi|hello|hey|hii+|namaste|yo|thanks|thank you|thx|good (morning|evening|night)|ok|okay|cool)\b')) {
      return const SmallTalkIntent();
    }
    return const UnknownIntent();
  }

  // ------------------------------------------------------------ pieces

  /// "UPI", "Credit Card", "Debit Card", "Cash", "Bank Transfer" or null.
  static String? paymentModeWord(String s) {
    s = s.toLowerCase();
    if (_has(s, r'\b(upi|gpay|g pay|google ?pay|phone ?pe|paytm|bhim|qr|scan\w*)\b')) return 'UPI';
    if (_has(s, r'\b(credit card|credit|cc|amex)\b')) return 'Credit Card';
    if (_has(s, r'\b(debit card|debit)\b')) return 'Debit Card';
    if (_has(s, r'\bcard\b')) return 'Credit Card';
    if (_has(s, r'\b(cash|nakad|nagad)\b')) return 'Cash';
    if (_has(s, r'\b(bank transfer|neft|imps|rtgs|net ?banking|transfer)\b')) return 'Bank Transfer';
    return null;
  }

  static const _weekdays = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

  /// `today`, `yesterday`, a weekday, or `YYYY-MM-DD`; null if none was said.
  static String? dateWord(String s) {
    s = s.toLowerCase();
    if (_has(s, r'\b(day before yesterday|parso|parson)\b')) return 'day_before_yesterday';
    if (_has(s, r'\b(yesterday|yday|kal|last night)\b')) return 'yesterday';
    if (_has(s, r'\b(today|aaj|tonight|this morning|abhi)\b')) return 'today';
    for (final d in _weekdays) {
      if (_has(s, '\\b(last |on )?${d.substring(0, 3)}(${d.substring(3)})?\\b')) return d;
    }
    final iso = RegExp(r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b').firstMatch(s);
    if (iso != null) return '${iso[1]}-${iso[2]!.padLeft(2, '0')}-${iso[3]!.padLeft(2, '0')}';
    final dm = RegExp(
      r'\b(\d{1,2})(?:st|nd|rd|th)?\s*(?:of\s+)?(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b',
    ).firstMatch(s);
    if (dm != null) return 'dm:${dm[1]}-${dm[2]}';
    return null;
  }

  /// Resolves a date word ([dateWord] output, or a model's value) to a day.
  /// Future dates become today.
  static DateTime resolveDate(String? word, DateTime today) {
    final t = DateTime(today.year, today.month, today.day);
    final w = (word ?? 'today').toLowerCase().trim();
    DateTime d;
    switch (w) {
      case 'today':
        d = t;
      case 'yesterday':
        d = t.subtract(const Duration(days: 1));
      case 'day_before_yesterday':
        d = t.subtract(const Duration(days: 2));
      default:
        final wd = _weekdays.indexOf(w);
        if (wd >= 0) {
          d = t.subtract(Duration(days: (t.weekday - 1 - wd) % 7));
          break;
        }
        final dm = RegExp(r'^dm:(\d{1,2})-([a-z]{3})').firstMatch(w);
        if (dm != null) {
          const mons = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
          final m = mons.indexOf(dm[2]!) + 1;
          final day = int.parse(dm[1]!);
          var c = DateTime(t.year, m, day);
          if (c.isAfter(t)) c = DateTime(t.year - 1, m, day);
          d = c.month == m ? c : t;
          break;
        }
        d = DateTime.tryParse(w) ?? t;
    }
    d = DateTime(d.year, d.month, d.day);
    if (d.isAfter(t)) return t;
    if (t.difference(d).inDays > 3650) return t;
    return d;
  }

  static const _monthNames = {
    'january': 1, 'jan': 1, 'february': 2, 'feb': 2, 'march': 3, 'mar': 3, 'april': 4, 'apr': 4, //
    'may': 5, 'june': 6, 'jun': 6, 'july': 7, 'jul': 7, 'august': 8, 'aug': 8, 'september': 9, 'sep': 9,
    'sept': 9, 'october': 10, 'oct': 10, 'november': 11, 'nov': 11, 'december': 12, 'dec': 12,
  };

  /// A period key for [PeriodRange.resolve], or null if none was said.
  static String? periodIn(String s, DateTime today) {
    s = s.toLowerCase();
    if (_has(s, r'\b(today|aaj)\b')) return 'today';
    if (_has(s, r'\b(yesterday|kal)\b')) return 'yesterday';
    if (_has(s, r'\b(last|previous|pichle|pichla) (week|hafte|hafta)\b')) return 'last_week';
    if (_has(s, r'\b(this|is) (week|hafte|hafta)\b|\bweekly\b')) return 'this_week';
    if (_has(s, r'\b(last|previous|pichle|pichla) (month|mahine|mahina)\b')) return 'last_month';
    if (_has(s, r'\b(this|is) (year|saal)\b')) return 'this_year';
    if (_has(s, r'\b(this|is|current) (month|mahine|mahina)\b|\bmonthly\b|\bso far\b')) return 'this_month';
    final m = RegExp(r'\b(?:in|for|during|of)\s+(january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec)\b(?:\s+(\d{4}))?')
        .firstMatch(s);
    if (m != null) {
      final mon = _monthNames[m[1]!]!;
      var year = m[2] != null ? int.parse(m[2]!) : today.year;
      if (m[2] == null && mon > today.month) year--;
      return 'month:$year-$mon';
    }
    return null;
  }

  /// `need`, `want`, `saving` or null.
  static String? bucketIn(String s) {
    s = s.toLowerCase();
    if (_has(s, r'\b(needs?|essentials?|zaroorat)\b')) return 'need';
    if (_has(s, r'\b(wants?|fun|lifestyle|shauk)\b')) return 'want';
    if (_has(s, r'\b(savings?|saved|invest\w*|bachat)\b')) return 'saving';
    return null;
  }

  /// Keyword → category-name hint (matched against the user's own names).
  static const keywordHints = <(String, String)>[
    (r'rent|bill|electric\w*|grocer\w*|zepto|blinkit|bigbasket|instamart|fuel|petrol|diesel|emi|wifi|internet|recharge|water|gas|milk|doodh|sabzi|vegetables?|medicine|pharmacy|doctor|uber|ola|rapido|metro|bus|auto|cab', 'infrastructure'),
    (r'gym|course|books?|udemy|coursera|class(es)?|tuition|fees?|workshop|certification', 'growth'),
    (r'gifts?|donat\w*|family|friends?|charity|birthday|wedding|shagun', 'relationship'),
    (r'movies?|film|chai|tea|coffee|swiggy|zomato|brunch|lunch|dinner|breakfast|trip|travel|shopping|clothes|restaurant|cafe|party|drinks?|beer|netflix|spotify|prime|hotstar|game|snacks?|pizza|burger|food|outing|concert', 'enjoyment'),
    (r'sip|fd|mutual ?funds?|invest\w*|ppf|stocks?|shares?|nps|rd|gold|savings?', 'future'),
  ];

  /// The user's category name mentioned (or implied) in [s], or null.
  static String? categoryIn(String s, List<String> categories) {
    s = s.toLowerCase();
    for (final c in categories) {
      if (c.length >= 3 && s.contains(c.toLowerCase())) return c;
    }
    for (final c in categories) {
      final words = c.toLowerCase().split(RegExp(r'[^a-z]+')).where((w) => w.length >= 5);
      if (words.any((w) => RegExp('\\b$w\\b').hasMatch(s))) return c;
    }
    for (final (rx, hint) in keywordHints) {
      if (RegExp('\\b($rx)\\b').hasMatch(s)) {
        for (final c in categories) {
          if (c.toLowerCase().contains(hint)) return c;
        }
      }
    }
    return null;
  }

  static final _stop = RegExp(
    r"\b(i|i've|ive|i'm|im|me|my|we|have|has|had|just|today|yesterday|day before yesterday|tonight|this morning|last night|aaj|kal|parso|"
    r'spent|spend|spending|paid|pay|paying|bought|buy|gave|give|got|cost|costs|ordered|order|on|for|at|by|via|using|with|in|of|to|from|the|a|an|'
    r'some|worth|rs|inr|rupees?|rupaye|rupay|bucks|k|thousand|lakh|hazaar|hazar|upi|gpay|google pay|phonepe|phone pe|paytm|cash|card|credit|debit|'
    r'credit card|debit card|bank transfer|neft|imps|ka|ki|ke|pe|par|mein|me|ko|se|ne|dala|daala|diya|diye|liya|liye|lagaya|kharcha|kharch|kiya|kiye|'
    r'karke|hai|hain|tha|thi|the|was|were|is|am|are|and|also|monday|tuesday|wednesday|thursday|friday|saturday|sunday|mon|tue|tues|wed|thu|thurs|fri|sat|sun|last)\b',
    caseSensitive: false,
  );

  /// The "what was it" part of an expense sentence: "spent 30 rupees on
  /// chai" → "chai".
  static String describe(String text) {
    var s = text.replaceAll(RegExp(r'[₹]'), ' ');
    s = s.replaceAll(RegExp(r'\d+(?:[.,]\d+)*\s*(?:k\b|lakh\b|thousand\b|%)?', caseSensitive: false), ' ');
    s = s.replaceAll(RegExp(r'\b\d{1,2}(st|nd|rd|th)\b'), ' ');
    s = s.replaceAll(RegExp(r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\b', caseSensitive: false), ' ');
    s = s.replaceAll(_stop, ' ');
    s = s.replaceAll(RegExp(r"[^\p{L}\p{N}&'\- ]", unicode: true), ' ');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.length > 60) s = s.substring(0, 60).trim();
    if (s.isEmpty) return '';
    return s[0].toUpperCase() + s.substring(1);
  }
}
