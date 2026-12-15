import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';

/// Colour tokens from the "calm, one-glance money with Penny" design spec (§2).
@immutable
class MtColors extends ThemeExtension<MtColors> {
  const MtColors({
    required this.bg,
    required this.surface,
    required this.sheet,
    required this.navBg,
    required this.ink,
    required this.muted,
    required this.track,
    required this.accent,
    required this.accentSoft,
    required this.accentInk,
    required this.coral,
    required this.need,
    required this.want,
    required this.save,
    required this.idleBar,
    required this.disabled,
    required this.dark,
  });

  final Color bg, surface, sheet, navBg, ink, muted, track, accent, accentSoft, accentInk, coral, need, want, save, idleBar, disabled;
  final bool dark;

  static const light = MtColors(
    bg: Color(0xFFF3F4F8),
    surface: Color(0xFFFFFFFF),
    sheet: Color(0xFFF3F4F8),
    navBg: Color(0xFFFFFFFF),
    ink: Color(0xFF15161D),
    muted: Color(0xFF5B5F6E),
    track: Color(0xFFE3E5EC),
    accent: Color(0xFF4A3AFF),
    accentSoft: Color(0xFFE8E6FF),
    accentInk: Color(0xFF2A1FB8),
    coral: Color(0xFFD4373D),
    need: Color(0xFF4A3AFF),
    want: Color(0xFFF08A24),
    save: Color(0xFF12A27D),
    idleBar: Color(0xFFC9CCE0),
    disabled: Color(0xFFB9BCCB),
    dark: false,
  );

  static const darkTheme = MtColors(
    bg: Color(0xFF0E0F14),
    surface: Color(0xFF1B1D26),
    sheet: Color(0xFF14161D),
    navBg: Color(0xFF1B1D26),
    ink: Color(0xFFF2F3F7),
    muted: Color(0xFFA3A7B6),
    track: Color(0xFF2A2D38),
    accent: Color(0xFF7C70FF),
    accentSoft: Color(0xFF25224A),
    accentInk: Color(0xFFCFCAFF),
    coral: Color(0xFFFF6B6F),
    need: Color(0xFF7C70FF),
    want: Color(0xFFFF9F45),
    save: Color(0xFF2CC79D),
    idleBar: Color(0xFF3A3D4D),
    disabled: Color(0xFF3A3D4D),
    dark: true,
  );

  /// The bucket colour of a spend type.
  Color bucket(SpendType t) => switch (t) {
        SpendType.need => need,
        SpendType.want => want,
        SpendType.saving => save,
      };

  /// Bucket tint: 12% alpha in light mode, 20% in dark mode.
  Color tint(Color c) => c.withValues(alpha: dark ? .20 : .12);

  /// Confetti palette (§2).
  List<Color> get confetti => [accent, want, save, const Color(0xFFFF7A8A), const Color(0xFFFFC94A)];

  @override
  MtColors copyWith() => this;

  @override
  MtColors lerp(MtColors? o, double t) {
    if (o == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return MtColors(
      bg: l(bg, o.bg),
      surface: l(surface, o.surface),
      sheet: l(sheet, o.sheet),
      navBg: l(navBg, o.navBg),
      ink: l(ink, o.ink),
      muted: l(muted, o.muted),
      track: l(track, o.track),
      accent: l(accent, o.accent),
      accentSoft: l(accentSoft, o.accentSoft),
      accentInk: l(accentInk, o.accentInk),
      coral: l(coral, o.coral),
      need: l(need, o.need),
      want: l(want, o.want),
      save: l(save, o.save),
      idleBar: l(idleBar, o.idleBar),
      disabled: l(disabled, o.disabled),
      dark: t < .5 ? dark : o.dark,
    );
  }
}

extension MtContext on BuildContext {
  MtColors get mt => Theme.of(this).extension<MtColors>() ?? MtColors.light;
}

/// Motion curves (§7).
abstract final class MtMotion {
  static const rise = Cubic(.2, .9, .3, 1.2); // 550 ms
  static const pop = Cubic(.2, .9, .3, 1.3); // 500 ms
  static const sheet = Cubic(.2, .9, .25, 1.05); // 500 ms
  static const growX = Cubic(.2, .9, .3, 1.1); // 1000 ms
  static const growY = Cubic(.2, .9, .3, 1.2); // 800 ms
  static const press = Cubic(.3, 1.6, .5, 1); // 250 ms
  static const confetti = Cubic(.1, .7, .3, 1); // 1100 ms
}

/// Type scale (§3). Every style uses Plus Jakarta Sans; amounts use tabular figures.
abstract final class MtText {
  static const family = 'PlusJakartaSans';
  static const _tab = [FontFeature.tabularFigures()];

  static TextStyle _s(double size, FontWeight w, {double ls = 0, double? h, bool tab = false, Color? color}) => TextStyle(
        fontFamily: family,
        fontSize: size,
        fontWeight: w,
        letterSpacing: ls,
        height: h,
        color: color,
        fontFeatures: tab ? _tab : null,
      );

  static TextStyle hero([Color? c]) => _s(52, FontWeight.w800, ls: -2, h: 1.05, tab: true, color: c);
  static TextStyle sheetAmount([Color? c]) => _s(56, FontWeight.w800, ls: -2, tab: true, color: c);
  static TextStyle planSalary([Color? c]) => _s(44, FontWeight.w800, ls: -1.5, tab: true, color: c);
  static TextStyle welcome([Color? c]) => _s(40, FontWeight.w800, ls: -1.2, h: 1.1, color: c);
  static TextStyle headline([Color? c]) => _s(36, FontWeight.w800, ls: -1, tab: true, color: c);
  static TextStyle title([Color? c]) => _s(32, FontWeight.w800, ls: -1, color: c);
  static TextStyle keypad([Color? c]) => _s(22, FontWeight.w700, color: c);
  static TextStyle tileAmount([Color? c]) => _s(20, FontWeight.w800, tab: true, color: c);
  static TextStyle section([Color? c]) => _s(18, FontWeight.w800, color: c);
  static TextStyle bodyLarge([Color? c]) => _s(17, FontWeight.w400, h: 1.5, color: c);
  static TextStyle button([Color? c]) => _s(17, FontWeight.w700, color: c);
  static TextStyle label([Color? c]) => _s(15, FontWeight.w600, color: c);
  static TextStyle rowTitle([Color? c]) => _s(15, FontWeight.w700, color: c);
  static TextStyle amount([Color? c]) => _s(15, FontWeight.w700, tab: true, color: c);
  static TextStyle body([Color? c]) => _s(14, FontWeight.w600, h: 1.45, color: c);
  static TextStyle bodyBold([Color? c]) => _s(14, FontWeight.w700, color: c);
  static TextStyle small([Color? c]) => _s(14, FontWeight.w400, tab: true, color: c);
  static TextStyle chip([Color? c]) => _s(14, FontWeight.w700, color: c);
  static TextStyle subtitle([Color? c]) => _s(13, FontWeight.w400, color: c);
  static TextStyle initials([Color? c]) => _s(13, FontWeight.w800, color: c);
  static TextStyle axis([Color? c]) => _s(12, FontWeight.w400, color: c);
  static TextStyle barValue([Color? c]) => _s(11, FontWeight.w700, tab: true, color: c);
}

/// "₹22.8K" style short amounts used in bucket rows and charts.
String shortMoney(String symbol, num v) {
  if (!v.isFinite) return '${symbol}0'; // NaN.round() would throw (audit #11)
  final a = v.abs();
  final sign = v < 0 ? '-' : '';
  if (a >= 100000) {
    final l = a / 100000;
    return '$sign$symbol${l.toStringAsFixed(l >= 10 || l % 1 == 0 ? 0 : 1)}L';
  }
  if (a >= 1000) {
    final k = a / 1000;
    return '$sign$symbol${k.toStringAsFixed(k % 1 == 0 ? 0 : 1)}K';
  }
  return '$sign$symbol${a.round()}';
}

/// Two-letter initials for category avatars: "Home & bills" -> "HB", "Fun" -> "FN".
String initialsOf(String name) {
  final words = name.split(RegExp(r'[^A-Za-z0-9]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '?';
  if (words.length == 1) {
    final w = words.first.toUpperCase();
    if (w.length == 1) return w;
    // First letter + next consonant ("Fun" -> FN), else the second letter.
    final rest = w.substring(1).replaceAll(RegExp('[AEIOU]'), '');
    return w[0] + (rest.isNotEmpty ? rest[0] : w[1]);
  }
  return (words[0][0] + words[1][0]).toUpperCase();
}
