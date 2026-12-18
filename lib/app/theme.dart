import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 语义化色板：遵循 Apple macOS 系统外观（浅色为默认，可切换深色或跟随系统）。
///
/// 颜色角色：accent（Apple 系统蓝）、success（健康绿）、amber（警示橙）、
/// danger（系统红）、violet（辅助紫）。全部前景与三种主要表面对比度满足 WCAG AA（>= 4.5:1）。
class _AppPalette {
  const _AppPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.sidebar,
    required this.toolbar,
    required this.controlSurface,
    required this.controlShadow,
    required this.border,
    required this.borderSoft,
    required this.text,
    required this.muted,
    required this.faint,
    required this.accent,
    required this.accentDeep,
    required this.onAccent,
    required this.success,
    required this.blue,
    required this.amber,
    required this.danger,
    required this.violet,
    required this.logBackground,
    required this.warningSurface,
    required this.warningBorder,
  });

  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color sidebar;
  final Color toolbar;
  final Color controlSurface;
  final Color controlShadow;
  final Color border;
  final Color borderSoft;
  final Color text;
  final Color muted;
  final Color faint;
  final Color accent;
  final Color accentDeep;
  final Color onAccent;
  final Color success;
  final Color blue;
  final Color amber;
  final Color danger;
  final Color violet;
  final Color logBackground;
  final Color warningSurface;
  final Color warningBorder;
}

const _darkPalette = _AppPalette(
  brightness: Brightness.dark,
  background: Color(0xFF1E1E20),
  surface: Color(0xFF262629),
  surfaceRaised: Color(0xFF2F2F33),
  sidebar: Color(0xFF222225),
  toolbar: Color(0xFF252528),
  controlSurface: Color(0xFF36363A),
  controlShadow: Color(0x38000000),
  border: Color(0xFF3E3E44),
  borderSoft: Color(0xFF323237),
  text: Color(0xFFF5F5F7),
  muted: Color(0xFFB5B5BC),
  faint: Color(0xFFA2A2AA),
  accent: Color(0xFF54A3FF),
  accentDeep: Color(0xFF3489F0),
  onAccent: Color(0xFF081426),
  success: Color(0xFF4BD179),
  blue: Color(0xFF64B2FF),
  amber: Color(0xFFFFB340),
  danger: Color(0xFFFF7069),
  violet: Color(0xFFC99BFF),
  logBackground: Color(0xFF171719),
  warningSurface: Color(0xFF322614),
  warningBorder: Color(0xFF63481E),
);

const _lightPalette = _AppPalette(
  brightness: Brightness.light,
  background: Color(0xFFF5F5F7),
  surface: Color(0xFFFFFFFF),
  surfaceRaised: Color(0xFFEFEFF2),
  sidebar: Color(0xFFEBEBED),
  toolbar: Color(0xFFF7F7F9),
  controlSurface: Color(0xFFFFFFFF),
  controlShadow: Color(0x12000000),
  border: Color(0xFFD2D2D7),
  borderSoft: Color(0xFFE4E4E8),
  text: Color(0xFF1D1D1F),
  muted: Color(0xFF515154),
  faint: Color(0xFF5F5F64),
  accent: Color(0xFF005CC8),
  accentDeep: Color(0xFF0049A3),
  onAccent: Color(0xFFFFFFFF),
  success: Color(0xFF167230),
  blue: Color(0xFF005CC8),
  amber: Color(0xFF945000),
  danger: Color(0xFFC42626),
  violet: Color(0xFF6E3BC2),
  logBackground: Color(0xFFFAFAFC),
  warningSurface: Color(0xFFFFF5E5),
  warningBorder: Color(0xFFF0C78A),
);

abstract final class AppColors {
  static _AppPalette _palette = _darkPalette;

  static void apply(Brightness brightness) {
    _palette = brightness == Brightness.dark ? _darkPalette : _lightPalette;
  }

  static Brightness get brightness => _palette.brightness;
  static bool get isDark => _palette.brightness == Brightness.dark;
  static Color get background => _palette.background;
  static Color get surface => _palette.surface;
  static Color get surfaceRaised => _palette.surfaceRaised;
  static Color get sidebar => _palette.sidebar;
  static Color get toolbar => _palette.toolbar;
  static Color get controlSurface => _palette.controlSurface;
  static Color get controlShadow => _palette.controlShadow;
  static Color get border => _palette.border;
  static Color get borderSoft => _palette.borderSoft;
  static Color get text => _palette.text;
  static Color get muted => _palette.muted;
  static Color get faint => _palette.faint;
  static Color get accent => _palette.accent;
  static Color get accentDeep => _palette.accentDeep;
  static Color get onAccent => _palette.onAccent;
  static Color get success => _palette.success;
  static Color get blue => _palette.blue;
  static Color get amber => _palette.amber;
  static Color get danger => _palette.danger;
  static Color get violet => _palette.violet;
  static Color get logBackground => _palette.logBackground;
  static Color get warningSurface => _palette.warningSurface;
  static Color get warningBorder => _palette.warningBorder;
}

ThemeData buildAppTheme() {
  const uiFontFallback = [
    '.AppleSystemUIFont',
    'SF Pro Text',
    'PingFang SC',
    'Segoe UI',
    'Microsoft YaHei',
  ];

  final scheme = ColorScheme(
    brightness: AppColors.brightness,
    primary: AppColors.accent,
    onPrimary: AppColors.onAccent,
    secondary: AppColors.blue,
    onSecondary: AppColors.onAccent,
    surface: AppColors.surface,
    onSurface: AppColors.text,
    error: AppColors.danger,
    onError: AppColors.onAccent,
    outline: AppColors.border,
  );

  final fieldFill = AppColors.isDark
      ? const Color(0xFF1A1A1D)
      : const Color(0xFFFFFFFF);
  final inputBorder = OutlineInputBorder(
    borderRadius: const BorderRadius.all(Radius.circular(6.5)),
    borderSide: BorderSide(color: AppColors.border, width: 0.8),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: AppColors.brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: AppColors.text.withValues(alpha: 0.05),
    hoverColor: AppColors.text.withValues(alpha: 0.045),
    focusColor: AppColors.accent.withValues(alpha: 0.22),
    cupertinoOverrideTheme: CupertinoThemeData(
      brightness: AppColors.brightness,
      primaryColor: AppColors.accent,
      scaffoldBackgroundColor: AppColors.background,
      barBackgroundColor: AppColors.toolbar,
    ),
    textTheme: TextTheme(
      displaySmall: TextStyle(
        fontSize: 28,
        height: 1.15,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        letterSpacing: -0.5,
        fontFamilyFallback: uiFontFallback,
      ),
      headlineSmall: TextStyle(
        fontSize: 20,
        height: 1.25,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        letterSpacing: -0.25,
        fontFamilyFallback: uiFontFallback,
      ),
      titleMedium: TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        fontFamilyFallback: uiFontFallback,
      ),
      bodyLarge: TextStyle(
        fontSize: 13.5,
        height: 1.55,
        color: AppColors.text,
        fontFamilyFallback: uiFontFallback,
      ),
      bodyMedium: TextStyle(
        fontSize: 13,
        height: 1.5,
        color: AppColors.muted,
        fontFamilyFallback: uiFontFallback,
      ),
      bodySmall: TextStyle(
        fontSize: 11.5,
        height: 1.45,
        color: AppColors.faint,
        fontFamilyFallback: uiFontFallback,
      ),
      labelLarge: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        fontFamilyFallback: uiFontFallback,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: AppColors.borderSoft,
      thickness: 0.6,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: fieldFill,
      border: inputBorder,
      enabledBorder: inputBorder,
      disabledBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(6.5)),
        borderSide: BorderSide(color: AppColors.borderSoft, width: 0.8),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(6.5)),
        borderSide: BorderSide(color: AppColors.accent, width: 1.8),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(6.5)),
        borderSide: BorderSide(color: AppColors.danger, width: 0.9),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(6.5)),
        borderSide: BorderSide(color: AppColors.danger, width: 1.8),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      hintStyle: TextStyle(color: AppColors.faint, fontSize: 12.5),
      labelStyle: TextStyle(color: AppColors.muted, fontSize: 12.5),
      helperStyle: TextStyle(color: AppColors.faint, fontSize: 11),
      errorStyle: TextStyle(color: AppColors.danger, fontSize: 11),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.accent,
        foregroundColor: AppColors.onAccent,
        elevation: 0,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6.5)),
        textStyle: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          fontFamilyFallback: uiFontFallback,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: AppColors.controlSurface,
        foregroundColor: AppColors.text,
        elevation: 0,
        minimumSize: const Size(0, 32),
        side: BorderSide(color: AppColors.border, width: 0.8),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6.5)),
        textStyle: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          fontFamilyFallback: uiFontFallback,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.accent,
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          fontFamilyFallback: uiFontFallback,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(28, 28),
        padding: const EdgeInsets.all(5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 18,
      shadowColor: const Color(0x38000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.border, width: 0.8),
      ),
      titleTextStyle: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: AppColors.text,
        fontFamilyFallback: uiFontFallback,
      ),
      contentTextStyle: TextStyle(
        fontSize: 12.5,
        height: 1.55,
        color: AppColors.muted,
        fontFamilyFallback: uiFontFallback,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shadowColor: const Color(0x2E000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: AppColors.border, width: 0.8),
      ),
      textStyle: TextStyle(
        fontSize: 12.5,
        color: AppColors.text,
        fontFamilyFallback: uiFontFallback,
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(AppColors.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(10),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: AppColors.border, width: 0.8),
          ),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surface,
      contentTextStyle: TextStyle(
        color: AppColors.text,
        fontSize: 12,
        fontFamilyFallback: uiFontFallback,
      ),
      elevation: 8,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppColors.border, width: 0.8),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? Colors.white
            : AppColors.faint,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.accent
            : AppColors.border,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: AppColors.accent,
      inactiveTrackColor: AppColors.borderSoft,
      thumbColor: Colors.white,
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 7,
        elevation: 2,
      ),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: AppColors.accent,
      linearTrackColor: AppColors.borderSoft,
      circularTrackColor: AppColors.borderSoft,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.accent
            : Colors.transparent,
      ),
      checkColor: WidgetStateProperty.all(AppColors.onAccent),
      side: BorderSide(color: AppColors.border, width: 1.1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      visualDensity: VisualDensity.compact,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(
        AppColors.text.withValues(alpha: 0.22),
      ),
      radius: const Radius.circular(99),
      thickness: WidgetStateProperty.all(5),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 450),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: AppColors.controlShadow,
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      textStyle: TextStyle(
        color: AppColors.text,
        fontSize: 11.5,
        fontFamilyFallback: uiFontFallback,
      ),
    ),
  );
}
