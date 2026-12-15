/// Input validation shared by every number field (security audit #1, #11).
library;

/// Largest amount the app accepts anywhere (₹100 billion): far above any real
/// salary or expense, small enough that sums and charts stay finite.
const double kMaxAmount = 1e11;

/// Parses a user-typed number. Returns null unless it is a plain, finite,
/// non-negative decimal no larger than [max]. Rejects `NaN`, `Infinity`,
/// exponents (`1e9`), signs and anything with letters, which `double.tryParse`
/// would otherwise accept.
double? parseNumberInput(String? text, {double max = kMaxAmount}) {
  final t = (text ?? '').trim().replaceAll(',', '');
  if (!RegExp(r'^\d{1,13}(\.\d{0,2})?$').hasMatch(t)) return null;
  final v = double.tryParse(t);
  if (v == null || !v.isFinite || v < 0 || v > max) return null;
  return v;
}

/// Makes any number safe to keep in the model: non-finite or out-of-range
/// values fall back to [fallback]. Used when loading stored data, so a value
/// written by an older build or edited on disk can't break the app.
double finiteOr(Object? v, double fallback, {double min = 0, double max = kMaxAmount}) {
  final d = v is num ? v.toDouble() : null;
  if (d == null || !d.isFinite || d < min || d > max) return fallback;
  return d;
}
