import 'package:material_ui/material_ui.dart';

/// Colours from the PLAYGROUND web app, so the prototype feels like the club's.
class Pg {
  static const lime = Color(0xFFC8F04A);
  static const ink = Color(0xFF101935);
  static const orange = Color(0xFFFF8A4C);
  static const red = Color(0xFFD93B3B);
  static const redSoft = Color(0xFFFF6B6B);

  static const lightBg = Color(0xFFF2F4FA);
  static const lightSurface = Color(0xFFFFFFFF);
  static const lightSurface2 = Color(0xFFE6EAF5);
  static const lightLine = Color(0xFFD3D9EA);
  static const lightInk2 = Color(0xFF46507A);
  static const lightAccentText = Color(0xFF4B6B00);

  static const darkBg = Color(0xFF101935);
  static const darkSurface = Color(0xFF1B2650);
  static const darkSurface2 = Color(0xFF24305E);
  static const darkLine = Color(0xFF2A3668);
  static const darkInk2 = Color(0xFFAEB8D9);
}

/// Extra colours the Material scheme has no slot for.
class PgColors extends ThemeExtension<PgColors> {
  final Color surface2;
  final Color line;
  final Color ink2;
  final Color accentText;
  final Color danger;

  const PgColors({
    required this.surface2,
    required this.line,
    required this.ink2,
    required this.accentText,
    required this.danger,
  });

  static PgColors of(BuildContext c) => Theme.of(c).extension<PgColors>()!;

  @override
  PgColors copyWith() => this;

  @override
  PgColors lerp(ThemeExtension<PgColors>? other, double t) => this;
}

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final bg = dark ? Pg.darkBg : Pg.lightBg;
  final surface = dark ? Pg.darkSurface : Pg.lightSurface;
  final ink = dark ? Colors.white : Pg.ink;
  final line = dark ? Pg.darkLine : Pg.lightLine;
  final scheme = ColorScheme(
    brightness: b,
    primary: Pg.lime,
    onPrimary: Pg.ink,
    secondary: Pg.orange,
    onSecondary: Pg.ink,
    error: dark ? Pg.redSoft : Pg.red,
    onError: dark ? Pg.ink : Colors.white,
    surface: surface,
    onSurface: ink,
    surfaceContainerHighest: dark ? Pg.darkSurface2 : Pg.lightSurface2,
    outline: line,
  );
  final base = ThemeData(colorScheme: scheme, brightness: b, useMaterial3: true);
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(24));
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    extensions: [
      PgColors(
        surface2: dark ? Pg.darkSurface2 : Pg.lightSurface2,
        line: line,
        ink2: dark ? Pg.darkInk2 : Pg.lightInk2,
        accentText: dark ? Pg.lime : Pg.lightAccentText,
        danger: dark ? Pg.redSoft : Pg.red,
      ),
    ],
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: ink),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Pg.lime,
        foregroundColor: Pg.ink,
        disabledBackgroundColor: dark ? Pg.darkSurface2 : Pg.lightSurface2,
        minimumSize: const Size(48, 52),
        shape: shape,
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(48, 48),
        side: BorderSide(color: line, width: 1.5),
        shape: shape,
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ink,
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: ink,
      labelStyle: TextStyle(color: ink, fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(color: bg, fontWeight: FontWeight.w600),
      side: BorderSide(color: line, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      checkmarkColor: bg,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: bg,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: line, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: line, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Pg.orange, width: 2),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: dark ? Pg.lime : Pg.ink,
      thumbColor: dark ? Pg.lime : Pg.ink,
      inactiveTrackColor: line,
    ),
    switchTheme: SwitchThemeData(
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Pg.lime : line),
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Pg.ink : Colors.white),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    dividerTheme: DividerThemeData(color: line, space: 1),
  );
}
