import '../logic/validation.dart';

/// A savings plan made by Ask Penny and applied by the user. Every figure is
/// computed by `logic/savings_planner.dart`, never by a language model.
class SavingsPlan {
  const SavingsPlan({
    required this.id,
    required this.start,
    required this.end,
    required this.target,
    required this.achievable,
    required this.caps,
    required this.dailyAllowance,
    required this.newWeeklyLimit,
    required this.previousWeeklyLimit,
    required this.actions,
    this.reserveNow = 0,
  });

  final String id;

  /// First day of the plan (inclusive) and the day after it ends (exclusive).
  final DateTime start, end;

  /// What the user wanted to put aside, and what the plan can really reach.
  final double target, achievable;
  final List<CategoryCap> caps;
  final double dailyAllowance;
  final double newWeeklyLimit;

  /// The weekly limit before the plan, restored when the plan ends.
  final double previousWeeklyLimit;
  final List<String> actions;

  /// Amount to move to savings straight away.
  final double reserveNow;

  bool get shortOfTarget => achievable + 0.5 < target;
  bool activeOn(DateTime d) => !d.isBefore(start) && d.isBefore(end);

  SavingsPlan copyWith({double? previousWeeklyLimit}) => SavingsPlan(
        id: id,
        start: start,
        end: end,
        target: target,
        achievable: achievable,
        caps: caps,
        dailyAllowance: dailyAllowance,
        newWeeklyLimit: newWeeklyLimit,
        previousWeeklyLimit: previousWeeklyLimit ?? this.previousWeeklyLimit,
        actions: actions,
        reserveNow: reserveNow,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'start': start.toIso8601String().substring(0, 10),
        'end': end.toIso8601String().substring(0, 10),
        'target': target,
        'achievable': achievable,
        'caps': [for (final c in caps) c.toJson()],
        'dailyAllowance': dailyAllowance,
        'newWeeklyLimit': newWeeklyLimit,
        'previousWeeklyLimit': previousWeeklyLimit,
        'actions': actions,
        'reserveNow': reserveNow,
      };

  /// Never throws: a damaged plan reads as null (no plan).
  static SavingsPlan? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final j = raw.cast<String, Object?>();
    final start = DateTime.tryParse(j['start'] is String ? j['start'] as String : '');
    final end = DateTime.tryParse(j['end'] is String ? j['end'] as String : '');
    final id = j['id'];
    if (start == null || end == null || !end.isAfter(start) || id is! String || id.isEmpty) return null;
    final caps = <CategoryCap>[];
    if (j['caps'] is List) {
      for (final c in (j['caps'] as List).take(50)) {
        final cap = CategoryCap.fromJson(c);
        if (cap != null) caps.add(cap);
      }
    }
    return SavingsPlan(
      id: id.length > 64 ? id.substring(0, 64) : id,
      start: start,
      end: end,
      target: finiteOr(j['target'], 0),
      achievable: finiteOr(j['achievable'], 0),
      caps: caps,
      dailyAllowance: finiteOr(j['dailyAllowance'], 0),
      newWeeklyLimit: finiteOr(j['newWeeklyLimit'], 0),
      previousWeeklyLimit: finiteOr(j['previousWeeklyLimit'], 10000),
      actions: [
        if (j['actions'] is List)
          for (final a in (j['actions'] as List).take(8))
            if (a is String) a.length > 200 ? a.substring(0, 200) : a,
      ],
      reserveNow: finiteOr(j['reserveNow'], 0),
    );
  }

  bool get isValid =>
      [target, achievable, dailyAllowance, newWeeklyLimit, previousWeeklyLimit, reserveNow]
          .every((v) => v.isFinite && v >= 0 && v <= kMaxAmount) &&
      caps.every((c) => c.isValid);
}

class CategoryCap {
  const CategoryCap({required this.categoryId, required this.forecast, required this.cap});
  final String categoryId;

  /// Expected spend for the whole period at the usual pace.
  final double forecast;

  /// The new limit for the period.
  final double cap;

  double get cut => (forecast - cap).clamp(0, double.infinity).toDouble();

  Map<String, dynamic> toJson() => {'categoryId': categoryId, 'forecast': forecast, 'cap': cap};

  static CategoryCap? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['categoryId'];
    if (id is! String || id.isEmpty) return null;
    return CategoryCap(categoryId: id, forecast: finiteOr(raw['forecast'], 0), cap: finiteOr(raw['cap'], 0));
  }

  bool get isValid => forecast.isFinite && cap.isFinite && forecast >= 0 && cap >= 0 && cap <= kMaxAmount && forecast <= kMaxAmount;
}
