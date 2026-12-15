import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoThemeData, CupertinoTextThemeData, CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';

/// True when the app should look and feel like iOS.
bool isCupertino(BuildContext context) {
  final p = Theme.of(context).platform;
  return p == TargetPlatform.iOS || p == TargetPlatform.macOS;
}

Color typeColor(SpendType t, ColorScheme cs) => switch (t) {
      SpendType.need => const Color(0xFF4F6BED),
      SpendType.want => const Color(0xFFE8862A),
      SpendType.saving => const Color(0xFF1B9C6B),
    };

Color scoreColor(double score) =>
    score >= 8 ? const Color(0xFF1B9C6B) : (score >= 7 ? const Color(0xFFE8A92A) : const Color(0xFFD64545));

/// Builds the app theme.
///
/// * Android: Material 3 **Expressive** - opts every component that supports
///   it into `StyleVariant.material3Expressive`, uses the 2025 expressive type
///   scale, large squircle-ish shapes and bold tonal surfaces.
/// * iOS: same colour system, but Cupertino-flavoured: SF type, flatter
///   surfaces, iOS page transitions and a matching CupertinoThemeData so any
///   Cupertino widgets (switches, pickers, action sheets) blend in.
ThemeData buildTheme({required Brightness brightness, required Color seed, required TargetPlatform platform}) {
  final ios = platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  final cs = ColorScheme.fromSeed(
    seedColor: seed,
    brightness: brightness,
    dynamicSchemeVariant: ios ? DynamicSchemeVariant.tonalSpot : DynamicSchemeVariant.expressive,
  );
  const expressive = StyleVariant.material3Expressive;
  final radius = ios ? 14.0 : 28.0;

  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    platform: platform,
    typography: ios ? Typography.material2021(platform: platform, colorScheme: cs) : Typography.material2025(platform: platform, colorScheme: cs),
    scaffoldBackgroundColor: ios ? (brightness == Brightness.light ? const Color(0xFFF2F2F7) : Colors.black) : cs.surface,
    filledButtonTheme: const FilledButtonThemeData(variant: expressive),
    outlinedButtonTheme: const OutlinedButtonThemeData(variant: expressive),
    textButtonTheme: const TextButtonThemeData(variant: expressive),
    elevatedButtonTheme: const ElevatedButtonThemeData(variant: expressive),
    iconButtonTheme: const IconButtonThemeData(variant: expressive),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      variant: expressive,
      shape: ios ? const StadiumBorder() : RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: ios ? (brightness == Brightness.light ? Colors.white : const Color(0xFF1C1C1E)) : cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
      clipBehavior: Clip.antiAlias,
    ),
    chipTheme: ChipThemeData(shape: StadiumBorder(side: BorderSide(color: cs.outlineVariant))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ios ? cs.surfaceContainerHighest.withValues(alpha: .5) : cs.surfaceContainerHighest,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(ios ? 10 : 16), borderSide: BorderSide.none),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(ios ? 12 : 32))),
    ),
    navigationBarTheme: NavigationBarThemeData(
      indicatorShape: const StadiumBorder(),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      backgroundColor: cs.surfaceContainer,
      height: 76,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ios ? 12 : 16)),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    }),
    cupertinoOverrideTheme: CupertinoThemeData(
      brightness: brightness,
      primaryColor: cs.primary,
      textTheme: const CupertinoTextThemeData(),
    ),
  );
}
