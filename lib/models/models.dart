import '../logic/validation.dart';
import 'savings_plan.dart';

export 'savings_plan.dart';

// Core data models. They mirror the columns of the original Excel template:
//  * Setup tab               -> YearPlan, SpendCategory, PaymentMode, AppSettings
//  * Daily Expense Tracker   -> Expense

/// The 50/30/20 bucket a category belongs to (Setup!B11:B19).
enum SpendType {
  need('Need'),
  want('Want'),
  saving('Saving');

  const SpendType(this.label);
  final String label;

  static SpendType parse(String? s) => SpendType.values.firstWhere(
        (t) => t.label.toLowerCase() == (s ?? '').toLowerCase() || t.name == s,
        orElse: () => SpendType.need,
      );
}

class SpendCategory {
  const SpendCategory({
    required this.id,
    required this.name,
    required this.type,
    required this.color,
    required this.icon,
    this.order = 0,
  });

  final String id;
  final String name;
  final SpendType type;

  /// ARGB colour value.
  final int color;

  /// Key into [AppIcons.all].
  final String icon;
  final int order;

  SpendCategory copyWith({String? name, SpendType? type, int? color, String? icon, int? order}) => SpendCategory(
        id: id,
        name: name ?? this.name,
        type: type ?? this.type,
        color: color ?? this.color,
        icon: icon ?? this.icon,
        order: order ?? this.order,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'type': type.label, 'color': color, 'icon': icon, 'order': order};

  factory SpendCategory.fromJson(Map<String, dynamic> j) => SpendCategory(
        id: _id(j) ?? (throw const BadRecord('category without id')),
        name: _str(j['name']),
        type: SpendType.parse(j['type'] is String ? j['type'] as String : null),
        color: _int(j['color'], 0xFF6750A4),
        icon: _str(j['icon'], 'category'),
        order: _int(j['order'], 0),
      );
}

class PaymentMode {
  const PaymentMode({required this.id, required this.name, required this.color, required this.icon, this.order = 0});

  final String id;
  final String name;
  final int color;
  final String icon;
  final int order;

  PaymentMode copyWith({String? name, int? color, String? icon, int? order}) => PaymentMode(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        icon: icon ?? this.icon,
        order: order ?? this.order,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'color': color, 'icon': icon, 'order': order};

  factory PaymentMode.fromJson(Map<String, dynamic> j) => PaymentMode(
        id: _id(j) ?? (throw const BadRecord('payment mode without id')),
        name: _str(j['name']),
        color: _int(j['color'], 0xFF006A6A),
        icon: _str(j['icon'], 'category'),
        order: _int(j['order'], 0),
      );
}

/// One row of the Daily Expense Tracker tab.
class Expense {
  const Expense({
    required this.id,
    required this.date,
    required this.description,
    required this.categoryId,
    required this.amount,
    required this.paymentModeId,
    required this.type,
    this.notes = '',
    this.createdAt,
    this.sourceRef,
  });

  final String id;
  final DateTime date; // date only (time is 00:00)
  final String description;
  final String categoryId;
  final double amount;
  final String paymentModeId;
  final SpendType type;
  final String notes;
  final DateTime? createdAt;

  /// Where an imported expense came from, e.g. `sms:<UPI ref>` or
  /// `stmt:<ref>`. Used to skip duplicates when importing again.
  final String? sourceRef;

  Expense copyWith({
    DateTime? date,
    String? description,
    String? categoryId,
    double? amount,
    String? paymentModeId,
    SpendType? type,
    String? notes,
  }) =>
      Expense(
        id: id,
        date: date ?? this.date,
        description: description ?? this.description,
        categoryId: categoryId ?? this.categoryId,
        amount: amount ?? this.amount,
        paymentModeId: paymentModeId ?? this.paymentModeId,
        type: type ?? this.type,
        notes: notes ?? this.notes,
        createdAt: createdAt,
        sourceRef: sourceRef,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': dateKey(date),
        'description': description,
        'categoryId': categoryId,
        'amount': amount,
        'paymentModeId': paymentModeId,
        'type': type.label,
        'notes': notes,
        'createdAt': (createdAt ?? DateTime.now()).toIso8601String(),
        if (sourceRef != null) 'sourceRef': sourceRef,
      };

  factory Expense.fromJson(Map<String, dynamic> j) {
    final date = DateTime.tryParse(_str(j['date']));
    if (date == null) throw const BadRecord('expense without a valid date');
    return Expense(
      id: _id(j) ?? (throw const BadRecord('expense without id')),
      date: dateOnly(date),
      description: _str(j['description']),
      categoryId: _str(j['categoryId']),
      amount: finiteOr(j['amount'], 0),
      paymentModeId: _str(j['paymentModeId']),
      type: SpendType.parse(j['type'] is String ? j['type'] as String : null),
      notes: _str(j['notes']),
      createdAt: DateTime.tryParse(_str(j['createdAt'])),
      sourceRef: j['sourceRef'] is String ? j['sourceRef'] as String : null,
    );
  }
}

/// A row of Setup!A2:E6. Salary is the monthly take-home for that year.
/// When [salary] is null the value is projected from the previous year using
/// [AppSettings.growthRate] (the template uses +10% a year: B3 = B2*1.1).
class YearPlan {
  const YearPlan({required this.year, this.salary});

  final int year;
  final double? salary;

  Map<String, dynamic> toJson() => {'year': year, 'salary': salary};

  factory YearPlan.fromJson(Map<String, dynamic> j) {
    final year = _int(j['year'], -1);
    if (year < 1900 || year > 2200) throw const BadRecord('year plan without a valid year');
    final s = j['salary'];
    return YearPlan(year: year, salary: s == null ? null : finiteOr(s, 0));
  }
}

/// Resolved budget for a year, after projection and the 50/30/20 split.
class YearBudget {
  const YearBudget({required this.year, required this.salary, required this.projected, required this.split});

  final int year;
  final double salary;
  final bool projected;
  final BudgetSplit split;

  // Setup!C2 = FLOOR(B2*0.5,1), D2 = FLOOR(B2*0.3,1), E2 = CEILING(B2*0.2,1)
  double get needs => (salary * split.needs / 100).floorToDouble();
  double get wants => (salary * split.wants / 100).floorToDouble();
  double get savings => (salary * split.savings / 100).ceilToDouble();

  double budgetFor(SpendType t) => switch (t) {
        SpendType.need => needs,
        SpendType.want => wants,
        SpendType.saving => savings,
      };
}

class BudgetSplit {
  const BudgetSplit({this.needs = 50, this.wants = 30, this.savings = 20});
  final double needs;
  final double wants;
  final double savings;

  Map<String, dynamic> toJson() => {'needs': needs, 'wants': wants, 'savings': savings};
  factory BudgetSplit.fromJson(Map<String, dynamic>? j) => j == null
      ? const BudgetSplit()
      : BudgetSplit(
          needs: finiteOr(j['needs'], 50, max: 100),
          wants: finiteOr(j['wants'], 30, max: 100),
          savings: finiteOr(j['savings'], 20, max: 100),
        );

  bool get isValid =>
      [needs, wants, savings].every((v) => v.isFinite && v >= 0 && v <= 100) && (needs + wants + savings - 100).abs() < .5;
}

class AppSettings {
  const AppSettings({
    this.weeklyLimit = 10000,
    this.currencySymbol = '₹',
    this.growthRate = 10,
    this.split = const BudgetSplit(),
    this.themeMode = 'system',
    this.seedColor = 0xFF6750A4,
    this.designStyle = 'auto',
    this.onboarded = false,
    this.plan,
    this.aiModel = true,
  });

  /// Setup!A21 "Weekly limit".
  final double weeklyLimit;
  final String currencySymbol;

  /// Yearly salary growth in percent (template: 10).
  final double growthRate;
  final BudgetSplit split;

  /// 'system' | 'light' | 'dark'
  final String themeMode;
  final int seedColor;

  /// 'auto' (Material Expressive on Android, Cupertino on iOS) | 'material' | 'cupertino'
  final String designStyle;

  /// True once the first-run setup (salary, split, tour) has been completed.
  final bool onboarded;

  /// The savings plan applied from Ask Penny, if any.
  final SavingsPlan? plan;

  /// Let Ask Penny use the phone's built-in AI model when it has one
  /// (Gemini Nano). Off = the instant rule-based mode only.
  final bool aiModel;

  AppSettings copyWith({
    double? weeklyLimit,
    String? currencySymbol,
    double? growthRate,
    BudgetSplit? split,
    String? themeMode,
    int? seedColor,
    String? designStyle,
    bool? onboarded,
    SavingsPlan? plan,
    bool clearPlan = false,
    bool? aiModel,
  }) =>
      AppSettings(
        weeklyLimit: weeklyLimit ?? this.weeklyLimit,
        currencySymbol: currencySymbol ?? this.currencySymbol,
        growthRate: growthRate ?? this.growthRate,
        split: split ?? this.split,
        themeMode: themeMode ?? this.themeMode,
        seedColor: seedColor ?? this.seedColor,
        designStyle: designStyle ?? this.designStyle,
        onboarded: onboarded ?? this.onboarded,
        plan: clearPlan ? null : (plan ?? this.plan),
        aiModel: aiModel ?? this.aiModel,
      );

  Map<String, dynamic> toJson() => {
        'weeklyLimit': weeklyLimit,
        'currencySymbol': currencySymbol,
        'growthRate': growthRate,
        'split': split.toJson(),
        'themeMode': themeMode,
        'seedColor': seedColor,
        'designStyle': designStyle,
        'onboarded': onboarded,
        'plan': plan?.toJson(), // always written: Firestore merges nested maps
        'aiModel': aiModel,
      };

  factory AppSettings.fromJson(Map<String, dynamic>? j) => j == null
      ? const AppSettings()
      : AppSettings(
          weeklyLimit: finiteOr(j['weeklyLimit'], 10000),
          currencySymbol: const {'₹', '\$', '€', '£', '¥'}.contains(j['currencySymbol']) ? j['currencySymbol'] as String : '₹',
          growthRate: finiteOr(j['growthRate'], 10, max: 100),
          split: j['split'] is Map ? BudgetSplit.fromJson((j['split'] as Map).cast<String, dynamic>()) : const BudgetSplit(),
          themeMode: const {'system', 'light', 'dark'}.contains(j['themeMode']) ? j['themeMode'] as String : 'system',
          seedColor: _int(j['seedColor'], 0xFF6750A4),
          designStyle: _str(j['designStyle'], 'auto'),
          onboarded: j['onboarded'] is bool ? j['onboarded'] as bool : false,
          plan: SavingsPlan.fromJson(j['plan']),
          aiModel: j['aiModel'] is bool ? j['aiModel'] as bool : true,
        );

  /// False for values the app can't store or chart (security audit #1, #2).
  bool get isValid =>
      weeklyLimit.isFinite &&
      weeklyLimit >= 0 &&
      weeklyLimit <= kMaxAmount &&
      growthRate.isFinite &&
      growthRate >= 0 &&
      growthRate <= 100 &&
      split.isValid &&
      (plan == null || plan!.isValid);
}

// ------------------------------------------------- safe JSON readers
// Stored data can come from older builds, a half-written file or a cloud
// document; these never throw (security audit #3).
String _str(Object? v, [String fallback = '']) => v is String ? v : fallback;
int _int(Object? v, int fallback) => v is num && v.isFinite ? v.toInt() : fallback;
String? _id(Map<String, dynamic> j) {
  final v = j['id'];
  return v is String && v.isNotEmpty ? v : null;
}

/// Thrown by `fromJson` for a record that can't be used at all (no id, no
/// date). Repositories skip such records instead of failing the whole list.
class BadRecord implements Exception {
  const BadRecord(this.reason);
  final String reason;
  @override
  String toString() => 'BadRecord: $reason';
}

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
