import 'dart:math' as math;

import '../../logic/analytics.dart';
import '../../models/models.dart';
import '../intent.dart';
import '../rule_engine.dart';

/// One bar of an answer card.
class AnswerBar {
  const AnswerBar(this.label, this.value, this.color);
  final String label;
  final double value;
  final int? color;
}

/// The worked-out answer to a question. [facts] are the only figures a
/// language model may use to word the reply; [text] is the app's own reply.
class QueryResult {
  const QueryResult({
    required this.facts,
    required this.text,
    required this.headline,
    required this.caption,
    this.progress,
    this.bars = const [],
    this.over = false,
  });

  final Map<String, String> facts;
  final String text;
  final String headline;
  final String caption;

  /// 0..1+ share of a budget or limit, for the ring/bar.
  final double? progress;
  final List<AnswerBar> bars;
  final bool over;
}

class QueryTool {
  QueryTool({
    required this.expenses,
    required this.categories,
    required this.plans,
    required this.settings,
    required this.today,
    required this.money,
  });

  final List<Expense> expenses;
  final List<SpendCategory> categories;
  final List<YearPlan> plans;
  final AppSettings settings;
  final DateTime today;
  final String Function(num) money;

  DateTime get _t => DateTime(today.year, today.month, today.day);

  SpendCategory? _category(String? name) {
    if (name == null) return null;
    final l = name.toLowerCase();
    return categories.where((c) => c.name.toLowerCase() == l).firstOrNull ??
        categories.where((c) => c.name.toLowerCase().contains(l) || l.contains(c.name.toLowerCase())).firstOrNull ??
        () {
          final n = RuleEngine.categoryIn(name, [for (final c in categories) c.name]);
          return n == null ? null : categories.where((c) => c.name == n).firstOrNull;
        }();
  }

  static SpendType? _bucket(String? b) => switch (b?.toLowerCase()) {
        'need' || 'needs' => SpendType.need,
        'want' || 'wants' => SpendType.want,
        'saving' || 'savings' => SpendType.saving,
        _ => null,
      };

  String _in(PeriodRange p) => switch (p.key) {
        'today' || 'yesterday' || 'this_week' || 'last_week' => p.label,
        _ => 'in ${p.label}',
      };

  QueryResult run(QueryIntent q) {
    final p = PeriodRange.resolve(q.period, _t);
    final cat = _category(q.category);
    final bucket = _bucket(q.bucket);
    final inRange = expenses.where((e) => p.contains(e.date)).toList();
    switch (q.metric) {
      case QueryMetric.leftToSpend:
        return _left(p);
      case QueryMetric.bucketStatus:
        return _buckets(p, bucket);
      case QueryMetric.categoryTotal:
        return cat == null ? _total(p, inRange) : _categoryTotal(p, inRange, cat);
      case QueryMetric.topCategories:
        return _top(p, inRange);
      case QueryMetric.weeklyLimitStatus:
        return _weekly(q.period == 'last_week' ? PeriodRange.resolve('last_week', _t) : PeriodRange.resolve('this_week', _t));
      case QueryMetric.averageDaily:
        return _average(p, inRange, cat);
      case QueryMetric.comparePrevious:
        return _compare(p, cat);
      case QueryMetric.biggestExpense:
        return _biggest(p, inRange, cat);
      case QueryMetric.count:
        return _count(p, inRange, cat);
      case QueryMetric.totalSpent:
        if (cat != null) return _categoryTotal(p, inRange, cat);
        if (bucket != null) return _buckets(p, bucket);
        return _total(p, inRange);
    }
  }

  QueryResult _empty(PeriodRange p) => QueryResult(
        facts: {'period': p.label, 'expenses': '0'},
        text: 'No expenses logged ${_in(p)} yet.',
        headline: money(0),
        caption: 'spent ${_in(p)}',
      );

  QueryResult _total(PeriodRange p, List<Expense> inRange) {
    if (p.isWholeMonth) {
      final s = summarizeMonth(month: p.start, expenses: expenses, categories: categories, plans: plans, settings: settings);
      final salary = s.budget.salary;
      final current = p.contains(_t);
      final daysLeft = current ? p.end.difference(_t).inDays : 0;
      final pct = salary > 0 ? (s.total / salary * 100).round() : null;
      final facts = {
        'period': p.label,
        'spent': money(s.total),
        if (salary > 0) 'budget': money(salary),
        if (salary > 0) 'left': money(s.amountLeft),
        'percent_used': ?pct?.toString(),
        if (current) 'days_left': '$daysLeft',
      };
      final text = s.total == 0
          ? 'Nothing logged ${_in(p)} yet.'
          : salary > 0
              ? "You've spent ${money(s.total)} ${_in(p)}, $pct% of your ${money(salary)} budget. "
                  '${s.amountLeft >= 0 ? '${money(s.amountLeft)} left' : '${money(-s.amountLeft)} over'}'
                  '${current ? ' with $daysLeft ${daysLeft == 1 ? 'day' : 'days'} to go.' : '.'}'
              : "You've spent ${money(s.total)} ${_in(p)}.";
      return QueryResult(
        facts: facts,
        text: text,
        headline: money(s.total),
        caption: salary > 0 ? 'of ${money(salary)} · ${p.label}' : p.label,
        progress: salary > 0 ? s.total / salary : null,
        over: s.amountLeft < 0,
      );
    }
    if (inRange.isEmpty) return _empty(p);
    final total = inRange.fold(0.0, (a, e) => a + e.amount);
    return QueryResult(
      facts: {'period': p.label, 'spent': money(total), 'expenses': '${inRange.length}'},
      text: "You've spent ${money(total)} ${_in(p)} across ${inRange.length} ${inRange.length == 1 ? 'expense' : 'expenses'}.",
      headline: money(total),
      caption: 'spent ${_in(p)}',
    );
  }

  QueryResult _left(PeriodRange p) {
    final month = p.isWholeMonth ? p : PeriodRange.month(_t);
    final s = summarizeMonth(month: month.start, expenses: expenses, categories: categories, plans: plans, settings: settings);
    final salary = s.budget.salary;
    if (salary <= 0) {
      return QueryResult(
        facts: {'period': month.label, 'spent': money(s.total)},
        text: "You haven't set a salary for ${month.start.year}, so I can't tell what's left. You've spent ${money(s.total)} ${_in(month)}.",
        headline: money(s.total),
        caption: 'spent ${_in(month)}',
      );
    }
    final current = month.contains(_t);
    final daysLeft = current ? month.end.difference(_t).inDays : 0;
    final left = s.amountLeft;
    final perDay = daysLeft > 0 && left > 0 ? (left / daysLeft).floorToDouble() : 0.0;
    return QueryResult(
      facts: {
        'period': month.label,
        'left': money(left),
        'budget': money(salary),
        'spent': money(s.total),
        if (current) 'days_left': '$daysLeft',
        if (perDay > 0) 'per_day': money(perDay),
      },
      text: left >= 0
          ? 'You have ${money(left)} left of ${money(salary)} for ${month.label}'
              '${perDay > 0 ? ', about ${money(perDay)} a day for the $daysLeft ${daysLeft == 1 ? 'day' : 'days'} left.' : '.'}'
          : "You're ${money(-left)} over your ${money(salary)} budget for ${month.label}. Try to pause wants until next month.",
      headline: money(left),
      caption: left >= 0 ? 'left to spend · ${month.label}' : 'over budget · ${month.label}',
      progress: s.total / salary,
      over: left < 0,
    );
  }

  QueryResult _buckets(PeriodRange p, SpendType? bucket) {
    final month = p.isWholeMonth ? p : PeriodRange.month(_t);
    final s = summarizeMonth(month: month.start, expenses: expenses, categories: categories, plans: plans, settings: settings);
    String line(TypeLine l) {
      final name = '${l.type.label}s';
      if (l.type == SpendType.saving) {
        return '$name: ${money(l.actual)} put aside of the ${money(l.budget)} target';
      }
      return l.actual <= l.budget
          ? '$name: ${money(l.actual)} of ${money(l.budget)}, ${money(l.difference)} left'
          : '$name: ${money(l.actual)} of ${money(l.budget)}, ${money(-l.difference)} over';
    }

    if (bucket != null) {
      final l = s.byType.firstWhere((x) => x.type == bucket);
      return QueryResult(
        facts: {'period': month.label, 'bucket': '${l.type.label}s', 'actual': money(l.actual), 'budget': money(l.budget), if (l.type != SpendType.saving) (l.actual <= l.budget ? 'left' : 'over'): money(l.difference.abs())},
        text: '${line(l)} for ${month.label}.',
        headline: money(l.actual),
        caption: 'of ${money(l.budget)} · ${l.type.label}s · ${month.label}',
        progress: l.budget > 0 ? l.actual / l.budget : null,
        over: l.type != SpendType.saving && l.actual > l.budget,
      );
    }
    final over = s.byType.where((l) => l.type != SpendType.saving && l.actual > l.budget).toList();
    return QueryResult(
      facts: {
        'period': month.label,
        for (final l in s.byType) '${l.type.label}s': '${money(l.actual)} of ${money(l.budget)}',
      },
      text: '${over.isEmpty ? "You're within budget for ${month.label}." : "You're over on ${over.map((l) => '${l.type.label.toLowerCase()}s').join(' and ')} for ${month.label}."} '
          '${s.byType.map(line).join('. ')}.',
      headline: over.isEmpty ? 'On track' : 'Over on ${over.length == 1 ? '${over.first.type.label.toLowerCase()}s' : 'two buckets'}',
      caption: month.label,
      bars: [for (final l in s.byType) AnswerBar('${l.type.label}s', l.budget > 0 ? l.actual / l.budget : 0, null)],
      over: over.isNotEmpty,
    );
  }

  QueryResult _categoryTotal(PeriodRange p, List<Expense> inRange, SpendCategory c) {
    final items = inRange.where((e) => e.categoryId == c.id).toList();
    final total = items.fold(0.0, (a, e) => a + e.amount);
    return QueryResult(
      facts: {'period': p.label, 'category': c.name, 'spent': money(total), 'expenses': '${items.length}'},
      text: items.isEmpty
          ? 'Nothing logged under ${c.name} ${_in(p)}.'
          : "You've spent ${money(total)} on ${c.name} ${_in(p)} (${items.length} ${items.length == 1 ? 'expense' : 'expenses'}).",
      headline: money(total),
      caption: '${c.name} · ${p.label}',
    );
  }

  QueryResult _top(PeriodRange p, List<Expense> inRange) {
    if (inRange.isEmpty) return _empty(p);
    final by = <String, double>{};
    for (final e in inRange) {
      by[e.categoryId] = (by[e.categoryId] ?? 0) + e.amount;
    }
    final top = (by.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(3).toList();
    final total = inRange.fold(0.0, (a, e) => a + e.amount);
    String name(String id) => categories.where((c) => c.id == id).firstOrNull?.name ?? 'Other';
    return QueryResult(
      facts: {'period': p.label, 'total': money(total), for (final e in top) name(e.key): money(e.value)},
      text: 'Your top ${top.length == 1 ? 'category' : 'categories'} ${_in(p)}: '
          '${top.map((e) => '${name(e.key)} ${money(e.value)}').join(', ')}.',
      headline: name(top.first.key),
      caption: '${money(top.first.value)} of ${money(total)} · ${p.label}',
      bars: [
        for (final e in top)
          AnswerBar(name(e.key), total > 0 ? e.value / total : 0, categories.where((c) => c.id == e.key).firstOrNull?.color),
      ],
    );
  }

  QueryResult _weekly(PeriodRange p) {
    final limit = settings.weeklyLimit;
    final spend = expenses.where((e) => p.contains(e.date)).fold(0.0, (a, e) => a + e.amount);
    final left = limit - spend;
    return QueryResult(
      facts: {'period': p.label, 'spent': money(spend), 'weekly_limit': money(limit), (left >= 0 ? 'left' : 'over'): money(left.abs())},
      text: limit <= 0
          ? "You've spent ${money(spend)} ${p.label}. There's no weekly limit set."
          : "${p.key == 'this_week' ? "This week you've" : 'Last week you'} spent ${money(spend)} of your ${money(limit)} weekly limit"
              '${left >= 0 ? ', ${money(left)} ${p.key == 'this_week' ? 'left' : 'to spare'}.' : ', ${money(-left)} over.'}',
      headline: money(spend),
      caption: 'of ${money(limit)} weekly limit · ${p.label}',
      progress: limit > 0 ? spend / limit : null,
      over: limit > 0 && left < 0,
    );
  }

  int _elapsedDays(PeriodRange p) {
    final end = p.end.isAfter(_t) ? _t.add(const Duration(days: 1)) : p.end;
    return math.max(1, end.difference(p.start).inDays);
  }

  QueryResult _average(PeriodRange p, List<Expense> inRange, SpendCategory? c) {
    final items = c == null ? inRange : inRange.where((e) => e.categoryId == c.id).toList();
    if (items.isEmpty) return _empty(p);
    final total = items.fold(0.0, (a, e) => a + e.amount);
    final days = _elapsedDays(p);
    final avg = (total / days).roundToDouble();
    return QueryResult(
      facts: {'period': p.label, 'average_per_day': money(avg), 'total': money(total), 'days': '$days', 'category': ?c?.name},
      text: "You've averaged ${money(avg)} a day${c == null ? '' : ' on ${c.name}'} ${_in(p)} (${money(total)} over $days ${days == 1 ? 'day' : 'days'}).",
      headline: money(avg),
      caption: 'a day · ${p.label}',
    );
  }

  QueryResult _compare(PeriodRange p, SpendCategory? c) {
    final prev = p.previous();
    final days = _elapsedDays(p);
    bool keep(Expense e) => c == null || e.categoryId == c.id;
    final nowTotal = expenses.where((e) => p.contains(e.date) && keep(e)).fold(0.0, (a, e) => a + e.amount);
    final prevEnd = prev.start.add(Duration(days: days));
    final prevTotal = expenses
        .where((e) => !e.date.isBefore(prev.start) && e.date.isBefore(prevEnd.isAfter(prev.end) ? prev.end : prevEnd) && keep(e))
        .fold(0.0, (a, e) => a + e.amount);
    final partial = p.contains(_t) && days < p.days;
    final diff = nowTotal - prevTotal;
    final pct = prevTotal > 0 ? (diff.abs() / prevTotal * 100).round() : null;
    final prevName = p.isWholeMonth ? prev.label : (p.key == 'this_week' ? 'last week' : 'the period before');
    final what = c == null ? '' : ' on ${c.name}';
    return QueryResult(
      facts: {
        'this_period': '${p.label}: ${money(nowTotal)}',
        'previous_period': '$prevName${partial ? ' (same number of days)' : ''}: ${money(prevTotal)}',
        if (pct != null) 'change': '${diff >= 0 ? 'up' : 'down'} $pct%',
      },
      text: prevTotal == 0
          ? "You've spent ${money(nowTotal)}$what ${_in(p)}. There's nothing to compare with in $prevName."
          : "You've spent ${money(nowTotal)}$what ${_in(p)}${partial ? ' so far' : ''}, "
              '${diff >= 0 ? 'up' : 'down'} $pct% from ${money(prevTotal)} ${partial ? 'at the same point of' : 'in'} $prevName.',
      headline: pct == null ? money(nowTotal) : '${diff >= 0 ? '▲' : '▼'} $pct%',
      caption: 'vs $prevName',
      bars: [
        AnswerBar(prevName, prevTotal, null),
        AnswerBar(p.label, nowTotal, null),
      ],
      over: diff > 0,
    );
  }

  QueryResult _biggest(PeriodRange p, List<Expense> inRange, SpendCategory? c) {
    final items = c == null ? inRange : inRange.where((e) => e.categoryId == c.id).toList();
    if (items.isEmpty) return _empty(p);
    final e = items.reduce((a, b) => b.amount > a.amount ? b : a);
    final cat = categories.where((x) => x.id == e.categoryId).firstOrNull?.name ?? '';
    final day = '${e.date.day} ${PeriodRange.month(e.date).label.split(' ').first.substring(0, 3)}';
    return QueryResult(
      facts: {'period': p.label, 'amount': money(e.amount), 'description': e.description, 'category': cat, 'date': day},
      text: 'Your biggest expense ${_in(p)} was ${money(e.amount)} for ${e.description} on $day${cat.isEmpty ? '' : ' ($cat)'}.',
      headline: money(e.amount),
      caption: '${e.description} · $day',
    );
  }

  QueryResult _count(PeriodRange p, List<Expense> inRange, SpendCategory? c) {
    final items = c == null ? inRange : inRange.where((e) => e.categoryId == c.id).toList();
    return QueryResult(
      facts: {'period': p.label, 'expenses': '${items.length}', 'category': ?c?.name},
      text: 'You logged ${items.length} ${items.length == 1 ? 'expense' : 'expenses'}${c == null ? '' : ' under ${c.name}'} ${_in(p)}.',
      headline: '${items.length}',
      caption: '${items.length == 1 ? 'expense' : 'expenses'} · ${p.label}',
    );
  }
}
