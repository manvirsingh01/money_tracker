import 'dart:convert';

import '../logic/validation.dart';

/// What the user asked Ask Penny to do. The language model (or the rule
/// parser) only produces these; every number shown to the user is worked
/// out afterwards by plain Dart code.
sealed class PennyIntent {
  const PennyIntent();

  /// Reads the model's JSON (`{"intents":[...]}`). Anything malformed is
  /// skipped, so a bad answer gives an empty list and the rule parser runs.
  static List<PennyIntent> parseList(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return const [];
    Object? data;
    try {
      data = jsonDecode(raw.substring(start, end + 1));
    } on FormatException {
      return const [];
    }
    final list = data is Map ? data['intents'] : null;
    if (list is! List) return const [];
    final out = <PennyIntent>[];
    for (final item in list.take(6)) {
      if (item is Map) {
        final i = fromJson(item.cast<String, Object?>());
        if (i != null) out.add(i);
      }
    }
    return out;
  }

  static PennyIntent? fromJson(Map<String, Object?> j) {
    String? str(String k, [int max = 120]) {
      final v = j[k];
      if (v is! String) return null;
      final s = v.trim();
      if (s.isEmpty || s.toLowerCase() == 'null') return null;
      return s.length > max ? s.substring(0, max) : s;
    }

    double? num_(String k) {
      final v = j[k];
      final d = v is num ? v.toDouble() : (v is String ? double.tryParse(v.replaceAll(',', '')) : null);
      return d != null && d.isFinite && d > 0 && d <= kMaxAmount ? d : null;
    }

    switch (j['type']) {
      case 'add_expense':
        final amount = num_('amount');
        if (amount == null) return null;
        return AddExpenseIntent(
          amount: amount,
          description: str('description') ?? '',
          category: str('category'),
          paymentMode: str('payment_mode'),
          date: str('date', 40),
        );
      case 'query':
        return QueryIntent(
          metric: QueryMetric.parse(str('metric')),
          period: str('period', 40) ?? 'this_month',
          category: str('category'),
          bucket: str('bucket', 20),
        );
      case 'advice':
        return AdviceIntent(focus: str('focus'));
      case 'savings_plan':
        final pct = num_('target_percent');
        return SavingsPlanIntent(
          targetAmount: num_('target_amount'),
          targetPercent: pct != null && pct <= 100 ? pct : null,
          nextMonth: str('period') == 'next_month',
        );
      case 'edit_last':
        final f = str('field', 20);
        final v = str('value') ?? (j['value'] is num ? '${j['value']}' : null);
        if (f == null || v == null) return null;
        return EditLastIntent(field: f, value: v);
      case 'delete_last':
        return const DeleteLastIntent();
      case 'smalltalk':
        return const SmallTalkIntent();
    }
    return null;
  }
}

class AddExpenseIntent extends PennyIntent {
  const AddExpenseIntent({required this.amount, required this.description, this.category, this.paymentMode, this.date});
  final double amount;
  final String description;
  final String? category;
  final String? paymentMode;

  /// `today`, `yesterday`, a weekday name or `YYYY-MM-DD`.
  final String? date;

  @override
  String toString() => 'add_expense($amount, $description, $category, $paymentMode, $date)';
}

enum QueryMetric {
  totalSpent,
  leftToSpend,
  bucketStatus,
  categoryTotal,
  topCategories,
  weeklyLimitStatus,
  averageDaily,
  comparePrevious,
  biggestExpense,
  count;

  static QueryMetric parse(String? s) => switch (s) {
        'left_to_spend' => leftToSpend,
        'bucket_status' => bucketStatus,
        'category_total' => categoryTotal,
        'top_categories' => topCategories,
        'weekly_limit_status' => weeklyLimitStatus,
        'average_daily' => averageDaily,
        'compare_previous' => comparePrevious,
        'biggest_expense' => biggestExpense,
        'count' => count,
        _ => totalSpent,
      };
}

class QueryIntent extends PennyIntent {
  const QueryIntent({required this.metric, this.period = 'this_month', this.category, this.bucket});
  final QueryMetric metric;
  final String period;
  final String? category;

  /// `need`, `want` or `saving` (plural forms are accepted too).
  final String? bucket;

  QueryIntent withPeriod(String p) => QueryIntent(metric: metric, period: p, category: category, bucket: bucket);

  @override
  String toString() => 'query(${metric.name}, $period, $category, $bucket)';
}

class AdviceIntent extends PennyIntent {
  const AdviceIntent({this.focus});
  final String? focus;
  @override
  String toString() => 'advice($focus)';
}

class SavingsPlanIntent extends PennyIntent {
  const SavingsPlanIntent({this.targetAmount, this.targetPercent, this.nextMonth = false});
  final double? targetAmount;
  final double? targetPercent;
  final bool nextMonth;
  @override
  String toString() => 'savings_plan($targetAmount, $targetPercent, next=$nextMonth)';
}

class EditLastIntent extends PennyIntent {
  const EditLastIntent({required this.field, required this.value});

  /// `amount`, `description`, `category`, `payment_mode` or `date`.
  final String field;
  final String value;
  @override
  String toString() => 'edit_last($field=$value)';
}

class DeleteLastIntent extends PennyIntent {
  const DeleteLastIntent();
  @override
  String toString() => 'delete_last';
}

class SmallTalkIntent extends PennyIntent {
  const SmallTalkIntent();
  @override
  String toString() => 'smalltalk';
}

/// Nothing usable was understood.
class UnknownIntent extends PennyIntent {
  const UnknownIntent();
  @override
  String toString() => 'unknown';
}

// ------------------------------------------------------------------ periods

/// A date range: [start] inclusive, [end] exclusive.
class PeriodRange {
  const PeriodRange(this.key, this.start, this.end, this.label);
  final String key;
  final DateTime start;
  final DateTime end;
  final String label;

  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);
  int get days => end.difference(start).inDays;
  bool get isWholeMonth => start.day == 1 && end == DateTime(start.year, start.month + 1);

  /// The range of the same length just before this one.
  PeriodRange previous() {
    if (isWholeMonth) return month(DateTime(start.year, start.month - 1), key: '$key:prev');
    if (key == 'this_year') {
      return PeriodRange('last_year', DateTime(start.year - 1), DateTime(start.year), '${start.year - 1}');
    }
    final len = end.difference(start);
    return PeriodRange('$key:prev', start.subtract(len), start, 'the period before');
  }

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', //
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  static PeriodRange month(DateTime m, {String? key}) {
    final s = DateTime(m.year, m.month);
    return PeriodRange(key ?? 'month:${s.year}-${s.month}', s, DateTime(s.year, s.month + 1), '${_months[s.month - 1]} ${s.year}');
  }

  /// Resolves `this_month`, `last_week`, `custom:2026-12-01..2026-12-15`,
  /// `month:2026-11` and the like against [today]. Unknown keys give this month.
  static PeriodRange resolve(String key, DateTime today) {
    final t = DateTime(today.year, today.month, today.day);
    final monday = t.subtract(Duration(days: t.weekday - 1));
    switch (key) {
      case 'today':
        return PeriodRange(key, t, t.add(const Duration(days: 1)), 'today');
      case 'yesterday':
        return PeriodRange(key, t.subtract(const Duration(days: 1)), t, 'yesterday');
      case 'this_week':
        return PeriodRange(key, monday, monday.add(const Duration(days: 7)), 'this week');
      case 'last_week':
        return PeriodRange(key, monday.subtract(const Duration(days: 7)), monday, 'last week');
      case 'last_month':
        return month(DateTime(t.year, t.month - 1), key: key);
      case 'this_year':
        return PeriodRange(key, DateTime(t.year), DateTime(t.year + 1), '${t.year}');
    }
    final m = RegExp(r'^month:(\d{4})-(\d{1,2})$').firstMatch(key);
    if (m != null) {
      final mm = int.parse(m[2]!);
      if (mm >= 1 && mm <= 12) return month(DateTime(int.parse(m[1]!), mm));
    }
    final c = RegExp(r'^custom:(\d{4}-\d{2}-\d{2})\.\.(\d{4}-\d{2}-\d{2})$').firstMatch(key);
    if (c != null) {
      final a = DateTime.tryParse(c[1]!);
      final b = DateTime.tryParse(c[2]!);
      if (a != null && b != null && !b.isBefore(a) && b.difference(a).inDays <= 3660) {
        return PeriodRange(key, a, b.add(const Duration(days: 1)), '${a.day}/${a.month} to ${b.day}/${b.month}');
      }
    }
    return month(t, key: 'this_month');
  }
}
