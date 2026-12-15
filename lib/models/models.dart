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
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        type: SpendType.parse(j['type'] as String?),
        color: (j['color'] as num?)?.toInt() ?? 0xFF6750A4,
        icon: j['icon'] is String ? j['icon'] as String : 'category',
        order: (j['order'] as num?)?.toInt() ?? 0,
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
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        color: (j['color'] as num?)?.toInt() ?? 0xFF006A6A,
        icon: j['icon'] is String ? j['icon'] as String : 'category',
        order: (j['order'] as num?)?.toInt() ?? 0,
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

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
        id: j['id'] as String,
        date: DateTime.parse(j['date'] as String),
        description: j['description'] as String? ?? '',
        categoryId: j['categoryId'] as String? ?? '',
        amount: (j['amount'] as num?)?.toDouble() ?? 0,
        paymentModeId: j['paymentModeId'] as String? ?? '',
        type: SpendType.parse(j['type'] as String?),
        notes: j['notes'] as String? ?? '',
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        sourceRef: j['sourceRef'] as String?,
      );
}

/// A row of Setup!A2:E6. Salary is the monthly take-home for that year.
/// When [salary] is null the value is projected from the previous year using
/// [AppSettings.growthRate] (the template uses +10% a year: B3 = B2*1.1).
class YearPlan {
  const YearPlan({required this.year, this.salary});

  final int year;
  final double? salary;

  Map<String, dynamic> toJson() => {'year': year, 'salary': salary};

  factory YearPlan.fromJson(Map<String, dynamic> j) =>
      YearPlan(year: (j['year'] as num).toInt(), salary: (j['salary'] as num?)?.toDouble());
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
          needs: (j['needs'] as num?)?.toDouble() ?? 50,
          wants: (j['wants'] as num?)?.toDouble() ?? 30,
          savings: (j['savings'] as num?)?.toDouble() ?? 20,
        );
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

  AppSettings copyWith({
    double? weeklyLimit,
    String? currencySymbol,
    double? growthRate,
    BudgetSplit? split,
    String? themeMode,
    int? seedColor,
    String? designStyle,
    bool? onboarded,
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
      };

  factory AppSettings.fromJson(Map<String, dynamic>? j) => j == null
      ? const AppSettings()
      : AppSettings(
          weeklyLimit: (j['weeklyLimit'] as num?)?.toDouble() ?? 10000,
          currencySymbol: j['currencySymbol'] as String? ?? '₹',
          growthRate: (j['growthRate'] as num?)?.toDouble() ?? 10,
          split: BudgetSplit.fromJson((j['split'] as Map?)?.cast<String, dynamic>()),
          themeMode: j['themeMode'] as String? ?? 'system',
          seedColor: (j['seedColor'] as num?)?.toInt() ?? 0xFF6750A4,
          designStyle: j['designStyle'] as String? ?? 'auto',
          onboarded: j['onboarded'] as bool? ?? false,
        );
}

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
