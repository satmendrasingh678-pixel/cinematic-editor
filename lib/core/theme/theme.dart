import 'package:material_ui/material_ui.dart';

/// ---------------------------------------------------------------------------
/// Design tokens — "Cinematic Dark".
///
/// Rule for the rest of the app: no raw hex values, no raw font sizes and no
/// ad-hoc paddings outside this file. Everything is referenced from here so a
/// single edit re-skins the whole product.
///
/// Contrast (WCAG 2.2 AA, body text needs 4.5:1):
///   text   #F5F3EF on bg #0B0B0F  ≈ 17.8:1  ✔
///   muted  #9A97A3 on bg #0B0B0F  ≈  7.6:1  ✔
///   accent #E8B44A on bg #0B0B0F  ≈ 10.4:1  ✔
///   onAccent #171204 on accent    ≈ 10.1:1  ✔
/// ---------------------------------------------------------------------------
abstract final class AppColors {
  /// Canvas behind everything (the theatre).
  static const Color bg = Color(0xFF0B0B0F);

  /// Cards, sheets and anything that sits above the canvas.
  static const Color surface = Color(0xFF15151C);

  /// Second elevation: pressed rows, editor panels.
  static const Color surfaceRaised = Color(0xFF1D1D26);

  /// Primary text.
  static const Color text = Color(0xFFF5F3EF);

  /// Secondary text, captions, metadata.
  static const Color muted = Color(0xFF9A97A3);

  /// Film-gold accent: primary action, active state, premium badge.
  static const Color accent = Color(0xFFE8B44A);

  /// Text/icon painted on top of [accent].
  static const Color onAccent = Color(0xFF171204);

  /// 1px hairlines, timeline track outlines.
  static const Color border = Color(0xFF262632);

  /// Destructive actions and render failures.
  static const Color danger = Color(0xFFE2574C);

  /// Completed states (export finished, lesson watched).
  static const Color success = Color(0xFF62B87C);

  /// Gradient scrim over thumbnails so white text stays readable.
  static const List<Color> coverScrim = <Color>[
    Color(0x00000000),
    Color(0xE60B0B0F),
  ];
}

/// 4px base spacing scale (4, 8, 12, 16, 24, 32, 48).
abstract final class AppSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// Two radii only.
abstract final class AppRadius {
  static const double small = 8;
  static const double large = 20;

  static const BorderRadius smallAll = BorderRadius.all(Radius.circular(small));
  static const BorderRadius largeAll = BorderRadius.all(Radius.circular(large));
}

/// Two shadow levels only.
abstract final class AppShadow {
  static const List<BoxShadow> level1 = <BoxShadow>[
    BoxShadow(color: Color(0x66000000), blurRadius: 12, offset: Offset(0, 4)),
  ];

  static const List<BoxShadow> level2 = <BoxShadow>[
    BoxShadow(color: Color(0x99000000), blurRadius: 28, offset: Offset(0, 12)),
  ];
}

/// Type scale. Two families:
///   PlayfairDisplay — editorial headings (the "film poster" voice)
///   Inter           — every piece of UI text and all numbers
/// Weight is applied through the variable-font axis (`FontVariation`), so one
/// TTF asset covers the whole scale and the app bundle stays small.
abstract final class AppType {
  static const String displayFamily = 'PlayfairDisplay';
  static const String textFamily = 'Inter';

  static TextStyle _inter(
    double size,
    double weight,
    Color color, {
    double height = 1.5,
    double? letterSpacing,
    List<FontFeature>? features,
  }) {
    return TextStyle(
      fontFamily: textFamily,
      fontSize: size,
      height: height,
      color: color,
      letterSpacing: letterSpacing,
      fontVariations: <FontVariation>[FontVariation('wght', weight)],
      fontFeatures: features,
    );
  }

  static TextStyle _display(
    double size,
    double weight,
    Color color, {
    double height = 1.15,
    double letterSpacing = -0.5,
  }) {
    return TextStyle(
      fontFamily: displayFamily,
      fontSize: size,
      height: height,
      color: color,
      letterSpacing: letterSpacing,
      fontVariations: <FontVariation>[FontVariation('wght', weight)],
    );
  }

  // Display — screen titles, hero numbers.
  static final TextStyle display34 = _display(34, 700, AppColors.text);
  static final TextStyle display28 = _display(28, 700, AppColors.text);
  static final TextStyle display22 = _display(22, 600, AppColors.text);

  // Text — hierarchy.
  static final TextStyle title20 =
      _inter(20, 600, AppColors.text, height: 1.3, letterSpacing: -0.2);
  static final TextStyle title17 =
      _inter(17, 600, AppColors.text, height: 1.35, letterSpacing: -0.1);
  static final TextStyle body16 = _inter(16, 400, AppColors.text);
  static final TextStyle body14 = _inter(14, 400, AppColors.text);
  static final TextStyle body14Muted = _inter(14, 400, AppColors.muted);
  static final TextStyle label12 = _inter(12, 600, AppColors.muted,
      height: 1.2, letterSpacing: 1.2);

  /// Timeline timecodes, durations, sizes — always tabular so digits do not
  /// jump while a value changes.
  static final TextStyle numeric13 = _inter(
    13,
    500,
    AppColors.text,
    height: 1.2,
    features: const <FontFeature>[FontFeature.tabularFigures()],
  );

  /// The record timer: big enough to read at arm's length while speaking.
  static final TextStyle numeric28 = _inter(
    28,
    600,
    AppColors.text,
    height: 1.1,
    features: const <FontFeature>[FontFeature.tabularFigures()],
  );
  static final TextStyle numeric11Muted = _inter(
    11,
    500,
    AppColors.muted,
    height: 1.2,
    features: const <FontFeature>[FontFeature.tabularFigures()],
  );
}

/// Builds the single [ThemeData] the app uses.
ThemeData buildAppTheme() {
  const ColorScheme scheme = ColorScheme.dark(
    primary: AppColors.accent,
    onPrimary: AppColors.onAccent,
    secondary: AppColors.accent,
    onSecondary: AppColors.onAccent,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    surfaceContainerHighest: AppColors.surfaceRaised,
    outline: AppColors.border,
    error: AppColors.danger,
    onError: AppColors.text,
  );

  final ThemeData base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    splashFactory: InkSparkle.splashFactory,
  );

  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      displayLarge: AppType.display34,
      displayMedium: AppType.display28,
      displaySmall: AppType.display22,
      titleLarge: AppType.title20,
      titleMedium: AppType.title17,
      bodyLarge: AppType.body16,
      bodyMedium: AppType.body14,
      bodySmall: AppType.body14Muted,
      labelLarge: AppType.label12,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.bg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: AppType.title20,
      iconTheme: const IconThemeData(color: AppColors.text, size: 22),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: AppRadius.largeAll),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.onAccent,
        minimumSize: const Size(64, 52), // >= 44pt touch target; 64 is the M3 min width, infinity breaks buttons inside a Row
        textStyle: AppType.title17,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.smallAll),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.text,
        minimumSize: const Size(64, 52),
        textStyle: AppType.title17,
        side: const BorderSide(color: AppColors.border),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.smallAll),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.accent,
        minimumSize: const Size(44, 44),
        textStyle: AppType.body14,
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.surfaceRaised,
      selectedColor: AppColors.accent,
      side: const BorderSide(color: AppColors.border),
      labelStyle: AppType.body14,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.smallAll),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.border,
      thickness: 1,
      space: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surfaceRaised,
      contentTextStyle: AppType.body14,
      behavior: SnackBarBehavior.floating,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.smallAll),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.accent,
      linearTrackColor: AppColors.surfaceRaised,
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor: AppColors.surface,
      selectedItemColor: AppColors.accent,
      unselectedItemColor: AppColors.muted,
      selectedLabelStyle: AppType.numeric11Muted,
      unselectedLabelStyle: AppType.numeric11Muted,
      type: BottomNavigationBarType.fixed,
      elevation: 0,
    ),
  );
}
