import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shared visual language for every BizFlo screen.
abstract final class BizFloColors {
  static const royalBlue = Color(0xFF000000);
  static const lightBlue = Color(0xFFFFFFFF);
  static const ink = Color(0xFF000000);
  static const muted = Color(0xFF5F5F5F);
  static const canvas = Color(0xFFF2F2F2);
  static const border = Color(0xFFE0E0E0);
  static const surface = Colors.white;
  static const success = Color(0xFF16845B);
  static const danger = Color(0xFFB42318);
}

abstract final class BizFloSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 48.0;
}

abstract final class BizFloTheme {
  static final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(ThemeMode.system);

  static Future<void> restoreMode() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString('bizflo.theme_mode');
      mode.value = ThemeMode.values.firstWhere(
        (value) => value.name == saved,
        orElse: () => ThemeMode.system,
      );
    } catch (_) {
      mode.value = ThemeMode.system;
    }
  }

  static void setMode(ThemeMode value) {
    mode.value = value;
    unawaited(_persistMode(value));
  }

  static Future<void> _persistMode(ThemeMode value) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('bizflo.theme_mode', value.name);
    } catch (_) {
      // The selected mode remains active for this session if storage is unavailable.
    }
  }

  static ThemeData get light => _build(Brightness.light);
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final primary = isDark ? BizFloColors.lightBlue : BizFloColors.royalBlue;
    final secondary = isDark ? const Color(0xFF8A8A8A) : BizFloColors.lightBlue;
    final scheme = ColorScheme.fromSeed(
      seedColor: BizFloColors.royalBlue,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
      primary: primary,
      onPrimary: isDark ? Colors.black : Colors.white,
      secondary: secondary,
      surface: isDark ? const Color(0xFF121212) : BizFloColors.surface,
      error: BizFloColors.danger,
    );
    final text = isDark ? const Color(0xFFFFFFFF) : BizFloColors.ink;
    final muted = isDark ? const Color(0xFFB0B0B0) : BizFloColors.muted;
    final border = isDark ? const Color(0xFF333333) : BizFloColors.border;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: isDark ? const Color(0xFF000000) : BizFloColors.canvas,
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      textTheme: Typography.material2021().black.apply(
        bodyColor: text,
        displayColor: text,
        fontFamily: 'Inter',
      ).copyWith(
        headlineLarge: TextStyle(fontFamily: 'Inter', fontSize: 30, height: 1.2, fontWeight: FontWeight.w700, color: text, letterSpacing: -0.7),
        headlineMedium: TextStyle(fontFamily: 'Inter', fontSize: 25, height: 1.25, fontWeight: FontWeight.w700, color: text, letterSpacing: -0.4),
        headlineSmall: TextStyle(fontFamily: 'Inter', fontSize: 21, height: 1.3, fontWeight: FontWeight.w600, color: text),
        titleLarge: TextStyle(fontFamily: 'Inter', fontSize: 18, height: 1.35, fontWeight: FontWeight.w600, color: text),
        titleMedium: TextStyle(fontFamily: 'Inter', fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: text),
        bodyLarge: TextStyle(fontFamily: 'Inter', fontSize: 15, height: 1.5, color: text),
        bodyMedium: TextStyle(fontFamily: 'Inter', fontSize: 14, height: 1.45, color: text),
        bodySmall: TextStyle(fontFamily: 'Inter', fontSize: 12, height: 1.4, color: muted),
        labelLarge: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: isDark ? const Color(0xFF121212) : Colors.white,
        foregroundColor: text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontFamily: 'Inter', fontSize: 17, fontWeight: FontWeight.w600, color: text),
        iconTheme: IconThemeData(color: muted),
      ),
      cardTheme: CardThemeData(
        color: scheme.surface.withValues(alpha: isDark ? .96 : .86),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? const Color(0xFF1E1E1E) : const Color(0xFFFAFAFA),
        labelStyle: TextStyle(color: muted, fontSize: 13),
        hintStyle: TextStyle(color: muted, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: primary, width: 1.5)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: BizFloColors.danger)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: const BorderSide(color: BizFloColors.danger, width: 1.5)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 20, vertical: 13)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
          backgroundColor: WidgetStatePropertyAll(primary),
          foregroundColor: WidgetStatePropertyAll(isDark ? Colors.black : Colors.white),
          overlayColor: WidgetStatePropertyAll(scheme.onPrimary.withValues(alpha: .12)),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          foregroundColor: primary,
          side: BorderSide(color: primary.withValues(alpha: .7)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: muted, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF2F2F2)),
        headingTextStyle: TextStyle(fontFamily: 'Inter', color: muted, fontSize: 12, fontWeight: FontWeight.w600),
        dataTextStyle: TextStyle(fontFamily: 'Inter', color: text, fontSize: 13),
        dividerThickness: 1,
        horizontalMargin: 16,
        columnSpacing: 24,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface.withValues(alpha: .92),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        titleTextStyle: TextStyle(fontFamily: 'Inter', color: text, fontSize: 19, fontWeight: FontWeight.w700),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2A2A2A) : const Color(0xFF1F1F1F),
        contentTextStyle: const TextStyle(fontFamily: 'Inter', color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: secondary),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: const Color(0xFF1F1F1F), borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontFamily: 'Inter', color: Colors.white, fontSize: 12),
      ),
    );
  }
}
