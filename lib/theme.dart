import 'package:flutter/material.dart';

/// Fantasy Analyzer palettes: deep navy "arena" dark mode and a clean cool-grey light mode,
/// with the basketball orange of the app icon as the one accent. Screens use [ColorScheme]
/// roles and [StatColors], never raw colors. primary/tertiary are also the radar's two
/// series (orange vs blue) and stay distinguishable in both modes.

const _light = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFFD9480F),
  onPrimary: Colors.white,
  primaryContainer: Color(0xFFFFEADB),
  onPrimaryContainer: Color(0xFF7A2E0A),
  secondary: Color(0xFF4B5567),
  onSecondary: Colors.white,
  secondaryContainer: Color(0xFFE8ECF3),
  onSecondaryContainer: Color(0xFF111827),
  tertiary: Color(0xFF2563EB),
  onTertiary: Colors.white,
  tertiaryContainer: Color(0xFFDCE7FF),
  onTertiaryContainer: Color(0xFF1E3A8A),
  error: Color(0xFFDC2626),
  onError: Colors.white,
  errorContainer: Color(0xFFFEE2E2),
  onErrorContainer: Color(0xFF7F1D1D),
  surface: Color(0xFFF3F5F9),
  onSurface: Color(0xFF0E1420),
  onSurfaceVariant: Color(0xFF5A6476),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: Colors.white,
  surfaceContainer: Color(0xFFEDF0F5),
  surfaceContainerHigh: Color(0xFFE6EAF1),
  surfaceContainerHighest: Color(0xFFDEE3EB),
  outline: Color(0xFFA3ACBB),
  outlineVariant: Color(0xFFE3E7EE),
  inverseSurface: Color(0xFF0E1420),
  onInverseSurface: Color(0xFFF3F5F9),
  inversePrimary: Color(0xFFFF9A52),
);

const _dark = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFFFF7A1A),
  onPrimary: Color(0xFF1A0A00),
  // Translucent orange instead of a muddy brown fill: a warm tint over the navy cards.
  primaryContainer: Color(0x33FF7A1A),
  onPrimaryContainer: Color(0xFFFFB27A),
  secondary: Color(0xFF9AA6BA),
  onSecondary: Color(0xFF070B14),
  secondaryContainer: Color(0xFF1B2436),
  onSecondaryContainer: Color(0xFFE6EBF3),
  tertiary: Color(0xFF4EA8F5),
  onTertiary: Color(0xFF061423),
  tertiaryContainer: Color(0x334EA8F5),
  onTertiaryContainer: Color(0xFFB9DCFB),
  error: Color(0xFFFF5470),
  onError: Color(0xFF1F0008),
  errorContainer: Color(0x33FF5470),
  onErrorContainer: Color(0xFFFFC2CD),
  surface: Color(0xFF070B14),
  onSurface: Color(0xFFE9EDF4),
  onSurfaceVariant: Color(0xFF97A2B6),
  surfaceContainerLowest: Color(0xFF0F1522),
  surfaceContainerLow: Color(0xFF0F1522),
  surfaceContainer: Color(0xFF151D2C),
  surfaceContainerHigh: Color(0xFF1B2436),
  surfaceContainerHighest: Color(0xFF232E42),
  outline: Color(0xFF4A5670),
  outlineVariant: Color(0xFF1C2536),
  inverseSurface: Color(0xFFE9EDF4),
  onInverseSurface: Color(0xFF070B14),
  inversePrimary: Color(0xFFC2410C),
);

/// Win / loss / warning colors that Material's roles don't cover. Always paired
/// with an icon or text, never color alone.
@immutable
class StatColors extends ThemeExtension<StatColors> {
  final Color win;
  final Color loss;
  final Color warn;
  final Color warnContainer;
  final Color onWarnContainer;

  const StatColors({
    required this.win,
    required this.loss,
    required this.warn,
    required this.warnContainer,
    required this.onWarnContainer,
  });

  static const light = StatColors(
    win: Color(0xFF15803D),
    loss: Color(0xFFDC2626),
    warn: Color(0xFFB45309),
    warnContainer: Color(0xFFFEF3C7),
    onWarnContainer: Color(0xFF78350F),
  );

  static const dark = StatColors(
    win: Color(0xFF34D399),
    loss: Color(0xFFFF5470),
    warn: Color(0xFFFBBF24),
    warnContainer: Color(0x33FBBF24),
    onWarnContainer: Color(0xFFFDE68A),
  );

  @override
  StatColors copyWith() => this;

  @override
  StatColors lerp(StatColors? other, double t) => t < 0.5 || other == null ? this : other;
}

extension StatColorsX on BuildContext {
  StatColors get stat => Theme.of(this).extension<StatColors>()!;

  /// Green for positive z, red for negative.
  Color zColor(double z) => z >= 0 ? stat.win : stat.loss;
}

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.light ? _light : _dark;
  final base = ThemeData(colorScheme: c, useMaterial3: true);
  final rounded12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  const stadium = StadiumBorder();

  // Tight, modern tracking (Material's defaults are wide), heavier display weights, and
  // tabular figures everywhere so stats line up in columns.
  TextStyle? tab(TextStyle? s, {double? ls, FontWeight? w}) =>
      s?.copyWith(fontFeatures: const [FontFeature.tabularFigures()], letterSpacing: ls ?? 0, fontWeight: w ?? s.fontWeight);
  // ThemeData's own text theme has colors but no sizes (those are merged in later), so
  // start from Material's 2021 geometry: app-bar titles copied from it need a real size.
  final t = Typography.englishLike2021.merge(base.textTheme);
  final text = t.copyWith(
    displayLarge: tab(t.displayLarge, ls: -1.2, w: FontWeight.w800),
    displayMedium: tab(t.displayMedium, ls: -1.0, w: FontWeight.w800),
    displaySmall: tab(t.displaySmall, ls: -0.8, w: FontWeight.w800),
    headlineLarge: tab(t.headlineLarge, ls: -0.6, w: FontWeight.w800),
    headlineMedium: tab(t.headlineMedium, ls: -0.5, w: FontWeight.w800),
    headlineSmall: tab(t.headlineSmall, ls: -0.4, w: FontWeight.w800),
    titleLarge: tab(t.titleLarge, ls: -0.3, w: FontWeight.w700),
    titleMedium: tab(t.titleMedium, ls: -0.1, w: FontWeight.w600),
    titleSmall: tab(t.titleSmall, w: FontWeight.w600),
    bodyLarge: tab(t.bodyLarge),
    bodyMedium: tab(t.bodyMedium),
    bodySmall: tab(t.bodySmall?.copyWith(color: c.onSurfaceVariant)),
    labelLarge: tab(t.labelLarge, w: FontWeight.w600),
    labelMedium: tab(t.labelMedium, ls: 0.1, w: FontWeight.w500),
    labelSmall: tab(t.labelSmall, ls: 0.2, w: FontWeight.w500),
  );
  final filledInput = InputDecorationTheme(
    filled: true,
    fillColor: c.surfaceContainer,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: c.primary, width: 1.5),
    ),
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: text.labelMedium?.copyWith(color: c.onSurfaceVariant),
    floatingLabelStyle: text.labelMedium?.copyWith(color: c.onSurfaceVariant),
  );

  return base.copyWith(
    scaffoldBackgroundColor: c.surface,
    textTheme: text,
    extensions: [brightness == Brightness.light ? StatColors.light : StatColors.dark],
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: c.surface,
      foregroundColor: c.onSurface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 64,
      titleSpacing: 20,
      titleTextStyle: text.headlineSmall?.copyWith(color: c.onSurface),
      actionsIconTheme: IconThemeData(color: c.onSurfaceVariant, size: 22),
    ),
    cardTheme: CardThemeData(
      color: c.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: c.outlineVariant),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      indicatorColor: Colors.transparent,
      height: 60,
      labelPadding: const EdgeInsets.only(top: 2),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(size: 24, color: s.contains(WidgetState.selected) ? c.primary : c.onSurfaceVariant),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => text.labelSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: s.contains(WidgetState.selected) ? c.primary : c.onSurfaceVariant,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      iconColor: c.onSurfaceVariant,
      subtitleTextStyle: text.bodySmall,
    ),
    inputDecorationTheme: filledInput,
    dropdownMenuTheme: DropdownMenuThemeData(
      inputDecorationTheme: filledInput,
      textStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceContainerHigh),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48), shape: stadium, textStyle: text.labelLarge),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: stadium,
        side: BorderSide(color: c.outlineVariant, width: 1.5),
        textStyle: text.labelLarge,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), shape: rounded12, textStyle: text.labelLarge),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.primary,
      foregroundColor: c.onPrimary,
      elevation: 2,
      highlightElevation: 4,
      shape: const StadiumBorder(),
      extendedTextStyle: text.labelLarge,
    ),
    chipTheme: ChipThemeData(
      shape: const StadiumBorder(),
      side: BorderSide.none,
      backgroundColor: c.surfaceContainer,
      selectedColor: c.primaryContainer,
      checkmarkColor: c.primary,
      labelStyle: text.labelLarge,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    ),
    dividerTheme: DividerThemeData(color: c.outlineVariant, space: 1, thickness: 1),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surfaceContainerLowest,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.onPrimary : c.onSurfaceVariant),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.primary : c.surfaceContainerHighest),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.primary,
      linearTrackColor: c.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(99),
    ),
    // iOS-style segmented control: neutral track, the selected segment lifts and turns orange.
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(44, 40)),
        visualDensity: VisualDensity.compact,
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        side: WidgetStatePropertyAll(BorderSide(color: c.outlineVariant)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.primaryContainer : c.surfaceContainerLowest,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? c.primary : c.onSurfaceVariant,
        ),
        textStyle: WidgetStatePropertyAll(text.labelLarge),
      ),
    ),
  );
}
