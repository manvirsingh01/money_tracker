import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import 'design/tokens.dart';

export 'design/tokens.dart';

/// The redesign uses one brand look on both platforms (design spec §10), so
/// screens no longer switch to Cupertino widgets. Kept so older screens
/// compile unchanged; page transitions still follow the platform.
bool isCupertino(BuildContext context) => false;

/// Bucket colour (Needs indigo, Wants orange, Savings green) for the current brightness.
Color typeColor(SpendType t, ColorScheme cs) =>
    (cs.brightness == Brightness.dark ? MtColors.darkTheme : MtColors.light).bucket(t);

Color scoreColor(double score) =>
    score >= 8 ? MtColors.light.save : (score >= 7 ? MtColors.light.want : MtColors.light.coral);

/// Builds the Penny theme from the design tokens (§2–§4). Every Material
/// component is styled with them, so screens that still use stock widgets
/// (lists, dialogs, text fields) match the new screens.
ThemeData buildTheme({required Brightness brightness, required TargetPlatform platform}) {
  final t = brightness == Brightness.dark ? MtColors.darkTheme : MtColors.light;
  final cs = ColorScheme.fromSeed(seedColor: t.accent, brightness: brightness).copyWith(
    primary: t.accent,
    onPrimary: Colors.white,
    primaryContainer: t.accentSoft,
    onPrimaryContainer: t.accentInk,
    secondary: t.accent,
    onSecondary: Colors.white,
    secondaryContainer: t.accentSoft,
    onSecondaryContainer: t.accentInk,
    tertiary: t.want,
    onTertiary: Colors.white,
    tertiaryContainer: t.tint(t.want),
    onTertiaryContainer: t.ink,
    error: t.coral,
    onError: Colors.white,
    surface: t.bg,
    onSurface: t.ink,
    onSurfaceVariant: t.muted,
    surfaceContainerLowest: t.surface,
    surfaceContainerLow: t.surface,
    surfaceContainer: t.surface,
    surfaceContainerHigh: t.surface,
    surfaceContainerHighest: t.track,
    surfaceTint: Colors.transparent,
    outline: t.muted,
    outlineVariant: t.track,
    inverseSurface: t.ink,
    onInverseSurface: t.bg,
    shadow: Colors.transparent,
  );
  const font = MtText.family;
  final base = ThemeData(useMaterial3: true, brightness: brightness, fontFamily: font);
  final text = base.textTheme.apply(fontFamily: font, bodyColor: t.ink, displayColor: t.ink);
  const pill = StadiumBorder();

  return base.copyWith(
    colorScheme: cs,
    platform: platform,
    textTheme: text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1),
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    ),
    extensions: [t],
    scaffoldBackgroundColor: t.bg,
    canvasColor: t.bg,
    shadowColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    dividerTheme: DividerThemeData(color: t.track, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: t.bg,
      foregroundColor: t.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: MtText.section(t.ink),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: t.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      titleTextStyle: MtText.rowTitle(t.ink),
      subtitleTextStyle: MtText.subtitle(t.muted),
      iconColor: t.muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: t.sheet,
      modalBackgroundColor: t.sheet,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: t.track,
      dragHandleSize: const Size(40, 5),
      modalBarrierColor: const Color(0x7308080E), // rgba(8,8,14,.45)
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      barrierColor: const Color(0x7308080E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      titleTextStyle: MtText.section(t.ink),
      contentTextStyle: MtText.small(t.muted).copyWith(height: 1.45),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: t.disabled,
        disabledForegroundColor: Colors.white,
        minimumSize: const Size(64, 52),
        shape: pill,
        elevation: 0,
        textStyle: MtText.button(),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.ink,
        side: BorderSide(color: t.track, width: 2),
        minimumSize: const Size(64, 52),
        shape: pill,
        textStyle: MtText.button(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: t.accent, shape: pill, textStyle: MtText.bodyBold()),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: t.ink)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: t.accent,
      foregroundColor: Colors.white,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      shape: pill,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: t.accentSoft,
      labelStyle: MtText.chip(t.ink),
      side: BorderSide(color: t.track, width: 2),
      shape: pill,
      checkmarkColor: t.accentInk,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surface,
      labelStyle: MtText.label(t.muted),
      hintStyle: MtText.label(t.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: t.accent, width: 2)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? t.accent : t.track),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? t.accent : Colors.transparent),
      side: BorderSide(color: t.muted, width: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    radioTheme: RadioThemeData(fillColor: WidgetStatePropertyAll(t.accent)),
    sliderTheme: SliderThemeData(activeTrackColor: t.accent, inactiveTrackColor: t.track, thumbColor: t.accent),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: t.accent, linearTrackColor: t.track, circularTrackColor: t.track),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: t.surface,
        selectedBackgroundColor: t.ink,
        selectedForegroundColor: t.bg,
        foregroundColor: t.muted,
        side: BorderSide.none,
        textStyle: MtText.chip(),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: t.ink,
      contentTextStyle: MtText.rowTitle(t.bg),
      actionTextColor: t.accentSoft,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: t.ink, borderRadius: BorderRadius.circular(12)),
      textStyle: MtText.subtitle(t.bg),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: t.track)),
    ),
    datePickerTheme: DatePickerThemeData(
      backgroundColor: t.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    }),
  );
}
