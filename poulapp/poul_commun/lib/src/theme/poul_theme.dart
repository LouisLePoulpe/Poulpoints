import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _package = 'poul_commun';

/// Colours of the family. Blue and yellow belong to it; every other colour
/// says what a thing is about.
@immutable
class PoulColors extends ThemeExtension<PoulColors> {
  const PoulColors._({
    required this.brightness,
    required this.background,
    required this.ink,
    required this.muted,
    required this.line,
    required this.header,
    required this.headerInk,
    required this.edge,
    required this.nav,
    required this.bar,
    required this.rowMuted,
    required this.positive,
    required this.negative,
  });

  static const navy = Color(0xFF0B2559);
  static const blue = Color(0xFF54B9FF);
  static const yellow = Color(0xFFFFD04A);
  static const sky = Color(0xFFBFE4FF);

  static const light = PoulColors._(
    brightness: Brightness.light,
    background: Color(0xFFFFFFFF),
    ink: navy,
    muted: Color(0xFF4C5F87),
    line: Color(0xFFD9E3F2),
    header: sky,
    headerInk: navy,
    edge: navy,
    nav: Color(0xFFFFFFFF),
    bar: Color(0xFFE4ECF7),
    rowMuted: Color(0xFF3B4C73),
    positive: Color(0xFF2E6B12),
    negative: Color(0xFFB3261E),
  );

  static const dark = PoulColors._(
    brightness: Brightness.dark,
    background: Color(0xFF101935),
    ink: Color(0xFFF2F7FF),
    muted: Color(0xFFB4C3E3),
    line: Color(0xFF2C3A63),
    header: Color(0xFF0A2F6B),
    headerInk: Color(0xFFFFFFFF),
    edge: blue,
    nav: Color(0xFF0B1330),
    bar: Color(0xFF2C3A63),
    rowMuted: Color(0xFFD3DEF6),
    positive: Color(0xFF9BE07A),
    negative: Color(0xFFFF9D94),
  );

  static PoulColors of(BuildContext context) =>
      Theme.of(context).extension<PoulColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  final Brightness brightness;
  final Color background, ink, muted, line, header, headerInk, edge, nav, bar;

  /// Second line of a tinted row: darker than [muted], to stay readable.
  final Color rowMuted;
  final Color positive, negative;

  /// Background of a row or a card about [subject].
  Color tint(Color subject) => Color.lerp(
    subject,
    background,
    brightness == Brightness.light ? .82 : .62,
  )!;

  @override
  PoulColors copyWith() => this;
  @override
  PoulColors lerp(PoulColors? other, double t) => t < .5 ? this : other ?? this;
}

/// Colours for subjects, the same in every app.
abstract final class PoulSubjects {
  static const coral = Color(0xFFEE5A40);
  static const orange = Color(0xFFE9793A);
  static const green = Color(0xFF5B9A2B);
  static const turquoise = Color(0xFF0E9F90);
  static const lilac = Color(0xFF7A56E0);
  static const pink = Color(0xFFDB4A92);
  static const brown = Color(0xFF96694A);
  static const slate = Color(0xFF5B6B8C);

  static const all = [
    coral,
    orange,
    green,
    turquoise,
    lilac,
    pink,
    brown,
    slate,
  ];

  static const work = lilac, home = turquoise, health = coral;
  static const personal = pink, meals = green, transport = slate;

  /// Always the same colour for the same [name], in every app.
  static Color of(String name) => switch (name.trim().toLowerCase()) {
    'travail' || 'boulot' || 'bureau' => work,
    'maison' => home,
    'santé' => health,
    'personnel' || 'perso' => personal,
    'repas' || 'courses' => meals,
    'transport' || 'trajets' => transport,
    final other =>
      all[other.runes.fold(7, (h, c) => (h * 31 + c) & 0xFFFFFF) % all.length],
  };
}

abstract final class PoulText {
  /// Titles: round and cheerful.
  static TextStyle title(
    double size, {
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) => TextStyle(
    fontFamily: 'Fredoka',
    package: _package,
    fontSize: size,
    height: 1.15,
    fontWeight: weight,
    color: color,
    letterSpacing: 0,
  );

  static TextStyle body(
    double size, {
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) => TextStyle(
    fontFamily: 'Nunito',
    package: _package,
    fontSize: size,
    height: 1.3,
    fontWeight: weight,
    color: color,
    letterSpacing: 0,
  );
}

/// The line under the headers, the same in every app.
Border headerLine(Color edge) => Border(
  bottom: BorderSide(color: edge, width: headerLineWidth),
);
const headerLineWidth = 2.5;

ThemeData poulTheme(Brightness brightness) {
  final light = brightness == Brightness.light;
  final c = light ? PoulColors.light : PoulColors.dark;
  const navy = PoulColors.navy, yellow = PoulColors.yellow;
  Color shade(double k) => Color.lerp(
    c.background,
    light ? const Color(0xFFBCD3F0) : const Color(0xFF5870B8),
    k,
  )!;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: light ? navy : const Color(0xFF9AD4FF),
    onPrimary: light ? Colors.white : navy,
    primaryContainer: c.header,
    onPrimaryContainer: c.headerInk,
    secondary: light ? const Color(0xFF1B669F) : const Color(0xFF9AD4FF),
    onSecondary: light ? Colors.white : navy,
    secondaryContainer: yellow,
    onSecondaryContainer: navy,
    tertiary: light ? const Color(0xFF0A7A6E) : const Color(0xFF6FDACB),
    onTertiary: light ? Colors.white : navy,
    tertiaryContainer: c.tint(PoulSubjects.turquoise),
    onTertiaryContainer: c.ink,
    error: c.negative,
    onError: light ? Colors.white : navy,
    errorContainer: c.tint(PoulSubjects.coral),
    onErrorContainer: c.ink,
    surface: c.background,
    onSurface: c.ink,
    onSurfaceVariant: c.muted,
    surfaceDim: shade(.35),
    surfaceBright: c.background,
    surfaceContainerLowest: c.background,
    surfaceContainerLow: shade(.10),
    surfaceContainer: shade(.16),
    surfaceContainerHigh: shade(.24),
    surfaceContainerHighest: c.bar,
    outline: light ? const Color(0xFF6F80A6) : const Color(0xFF8395C4),
    outlineVariant: c.line,
    inverseSurface: light ? navy : const Color(0xFFE6EEFC),
    onInverseSurface: light ? Colors.white : navy,
    inversePrimary: light ? PoulColors.sky : navy,
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: Colors.transparent,
  );
  final t = PoulText.title, b = PoulText.body;
  final text = TextTheme(
    displayLarge: t(52),
    displayMedium: t(44),
    displaySmall: t(36, weight: FontWeight.w700),
    headlineLarge: t(32, weight: FontWeight.w700),
    headlineMedium: t(28, weight: FontWeight.w700),
    headlineSmall: t(24),
    titleLarge: t(22),
    titleMedium: t(18, weight: FontWeight.w500),
    titleSmall: b(15, weight: FontWeight.w700),
    bodyLarge: b(16),
    bodyMedium: b(15),
    bodySmall: b(13.5),
    labelLarge: b(15, weight: FontWeight.w700),
    labelMedium: b(13, weight: FontWeight.w700),
    labelSmall: b(12, weight: FontWeight.w700),
  ).apply(bodyColor: c.ink, displayColor: c.ink);
  final buttonText = b(16, weight: FontWeight.w800);
  final strong = BorderSide(color: light ? navy : c.muted, width: 2);
  WidgetStateProperty<T> when<T>(WidgetState state, T yes, T no) =>
      WidgetStateProperty.resolveWith((s) => s.contains(state) ? yes : no);
  const pill = StadiumBorder();
  const buttonPadding = EdgeInsets.symmetric(horizontal: 22, vertical: 10);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    extensions: [c],
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    fontFamily: 'packages/$_package/Nunito',
    textTheme: text,
    dividerTheme: DividerThemeData(color: c.line, thickness: 1.5, space: 1.5),
    appBarTheme: AppBarTheme(
      backgroundColor: c.header,
      foregroundColor: c.headerInk,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 60,
      titleTextStyle: t(23, color: c.headerInk),
      iconTheme: IconThemeData(color: c.headerInk),
      actionsIconTheme: IconThemeData(color: c.headerInk),
      shape: headerLine(c.edge),
      systemOverlayStyle:
          (light ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light)
              .copyWith(statusBarColor: Colors.transparent),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 74,
      backgroundColor: c.nav,
      elevation: 0,
      indicatorColor: yellow,
      indicatorShape: const StadiumBorder(
        side: BorderSide(color: navy, width: 2),
      ),
      // Every destination keeps its label: icons alone are ambiguous.
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStatePropertyAll(
        b(13, weight: FontWeight.w700, color: c.ink),
      ),
      iconTheme: when(
        WidgetState.selected,
        const IconThemeData(color: navy),
        IconThemeData(color: c.ink),
      ),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.nav,
      indicatorColor: yellow,
      indicatorShape: const StadiumBorder(
        side: BorderSide(color: navy, width: 2),
      ),
      selectedIconTheme: const IconThemeData(color: navy),
      unselectedIconTheme: IconThemeData(color: c.ink),
      selectedLabelTextStyle: b(13, weight: FontWeight.w800, color: c.ink),
      unselectedLabelTextStyle: b(13, weight: FontWeight.w700, color: c.ink),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: navy,
      unselectedLabelColor: c.headerInk,
      labelStyle: b(15, weight: FontWeight.w800),
      unselectedLabelStyle: b(15, weight: FontWeight.w700),
      indicatorSize: TabBarIndicatorSize.tab,
      dividerColor: Colors.transparent,
      indicator: const ShapeDecoration(
        color: yellow,
        shape: StadiumBorder(side: BorderSide(color: navy, width: 2)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: yellow,
      foregroundColor: navy,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      disabledElevation: 0,
      iconSize: 30,
      sizeConstraints: const BoxConstraints.tightFor(width: 62, height: 62),
      shape: const StadiumBorder(side: BorderSide(color: navy, width: 3)),
      extendedTextStyle: buttonText,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
        padding: const WidgetStatePropertyAll(buttonPadding),
        textStyle: WidgetStatePropertyAll(buttonText),
        shape: const WidgetStatePropertyAll(pill),
        backgroundColor: when(WidgetState.disabled, c.bar, yellow),
        foregroundColor: when(WidgetState.disabled, c.muted, navy),
        side: when(
          WidgetState.disabled,
          BorderSide(color: c.line, width: 2.5),
          const BorderSide(color: navy, width: 2.5),
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        elevation: const WidgetStatePropertyAll(0),
        minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
        textStyle: WidgetStatePropertyAll(buttonText),
        shape: const WidgetStatePropertyAll(pill),
        side: WidgetStatePropertyAll(strong),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(64, 48)),
        padding: const WidgetStatePropertyAll(buttonPadding),
        textStyle: WidgetStatePropertyAll(buttonText),
        shape: const WidgetStatePropertyAll(pill),
        foregroundColor: when(WidgetState.disabled, c.muted, c.ink),
        side: when(
          WidgetState.disabled,
          BorderSide(color: c.line, width: 2),
          strong,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        textStyle: WidgetStatePropertyAll(buttonText),
        shape: const WidgetStatePropertyAll(pill),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        textStyle: WidgetStatePropertyAll(b(15, weight: FontWeight.w700)),
        backgroundColor: when(WidgetState.selected, yellow, c.background),
        foregroundColor: when(WidgetState.selected, navy, c.ink),
        iconColor: when(WidgetState.selected, navy, c.ink),
        side: WidgetStatePropertyAll(strong),
        shape: const WidgetStatePropertyAll(pill),
        // Three choices must fit on a phone without cutting a word.
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 10),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.background,
      selectedColor: yellow,
      checkmarkColor: navy,
      labelStyle: b(14.5, weight: FontWeight.w700).copyWith(
        color: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? navy : c.ink,
        ),
      ),
      side: WidgetStateBorderSide.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? const BorderSide(color: navy, width: 2)
            : BorderSide(color: c.line, width: 2),
      ),
      shape: pill,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: const CircleBorder(),
      fillColor: when(WidgetState.selected, yellow, c.background),
      checkColor: const WidgetStatePropertyAll(navy),
      side: WidgetStateBorderSide.resolveWith(
        (s) => BorderSide(
          color: s.contains(WidgetState.disabled)
              ? c.line
              : s.contains(WidgetState.selected)
              ? navy
              : c.ink,
          width: 2.5,
        ),
      ),
    ),
    radioTheme: RadioThemeData(
      fillColor: when(WidgetState.disabled, c.line, c.ink),
    ),
    switchTheme: SwitchThemeData(
      trackColor: when(WidgetState.selected, yellow, c.bar),
      trackOutlineColor: when(WidgetState.selected, navy, scheme.outline),
      thumbColor: when(
        WidgetState.selected,
        navy,
        light ? Colors.white : c.muted,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: PoulColors.blue,
      inactiveTrackColor: c.bar,
      thumbColor: yellow,
      overlayColor: PoulColors.blue.withValues(alpha: .18),
      valueIndicatorColor: navy,
      valueIndicatorTextStyle: b(
        14,
        weight: FontWeight.w700,
        color: Colors.white,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: PoulColors.blue,
      linearTrackColor: c.bar,
      linearMinHeight: 12,
      borderRadius: BorderRadius.circular(12),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: c.background,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      labelStyle: b(16, weight: FontWeight.w600, color: c.muted),
      floatingLabelStyle: b(15, weight: FontWeight.w700, color: c.ink),
      hintStyle: b(16, weight: FontWeight.w600, color: c.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: strong,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: strong,
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: c.line, width: 2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: const BorderSide(color: PoulColors.blue, width: 3),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: c.negative, width: 2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(22),
        borderSide: BorderSide(color: c.negative, width: 3),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: c.background,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: c.line, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.ink,
      titleTextStyle: b(16.5, weight: FontWeight.w700, color: c.ink),
      subtitleTextStyle: b(14, weight: FontWeight.w600, color: c.muted),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.background,
      elevation: 0,
      titleTextStyle: t(22, color: c.ink),
      contentTextStyle: b(16, color: c.ink),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: c.edge, width: 2.5),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.background,
      modalBackgroundColor: c.background,
      elevation: 0,
      dragHandleColor: c.muted,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        side: BorderSide(color: c.edge, width: 2.5),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.background,
      elevation: 3,
      textStyle: b(16, weight: FontWeight.w700, color: c.ink),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.line, width: 2),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: light ? navy : const Color(0xFFE6EEFC),
      contentTextStyle: b(
        15,
        weight: FontWeight.w700,
        color: light ? Colors.white : navy,
      ),
      actionTextColor: light ? yellow : navy,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    bannerTheme: MaterialBannerThemeData(
      backgroundColor: c.tint(PoulColors.yellow),
      contentTextStyle: b(15, color: c.ink),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: ShapeDecoration(
        color: navy,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: PoulColors.blue),
        ),
      ),
      textStyle: b(13, weight: FontWeight.w700, color: Colors.white),
    ),
  );
}
