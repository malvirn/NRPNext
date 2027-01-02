import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shared visual language for every BizFlo screen.
abstract final class BizFloColors {
  // Centric Auto Parts palette, adapted for BizFlo's light and dark themes.
  static const lightAccent = Color(0xFF7A5230);
  static const darkAccent = Color(0xFF5FE0A0);
  static const ink = Color(0xFF0E1116);
  static const muted = Color(0xFF5A606B);
  static const canvas = Color(0xFFF6F4EF);
  static const border = Color(0x240E1116);
  static const surface = Colors.white;
  static const darkCanvas = Color(0xFF0A0A0A);
  static const darkSurface = Color(0xFF141414);
  static const darkSurfaceRaised = Color(0xFF1C1C1C);
  static const darkInk = Color(0xFFF5F5F5);
  static const darkMuted = Color(0xFFA3A3A3);
  static const darkBorder = Color(0x24FFFFFF);
  static const success = Color(0xFF2F7350);
  static const darkSuccess = Color(0xFF5FE0A0);
  static const danger = Color(0xFFA6382F);
  static const darkDanger = Color(0xFFF07A72);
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
    final primary = isDark ? BizFloColors.darkAccent : BizFloColors.lightAccent;
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.tonalSpot,
      primary: primary,
      onPrimary: isDark ? const Color(0xFF06281A) : Colors.white,
      secondary: primary,
      surface: isDark ? BizFloColors.darkSurface : BizFloColors.surface,
      error: isDark ? BizFloColors.darkDanger : BizFloColors.danger,
    );
    final text = isDark ? BizFloColors.darkInk : BizFloColors.ink;
    final muted = isDark ? BizFloColors.darkMuted : BizFloColors.muted;
    final border = isDark ? BizFloColors.darkBorder : BizFloColors.border;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: isDark ? BizFloColors.darkCanvas : BizFloColors.canvas,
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
        backgroundColor: isDark ? BizFloColors.darkSurface : Colors.white,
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
        fillColor: isDark ? const Color(0xFF1A1A1A) : Colors.white,
        labelStyle: TextStyle(color: muted, fontSize: 13),
        hintStyle: TextStyle(color: muted, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
        floatingLabelStyle: TextStyle(color: primary, fontWeight: FontWeight.w600),
        prefixIconColor: muted,
        suffixIconColor: muted,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: primary, width: 2)),
        errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: BizFloColors.danger)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: BizFloColors.danger, width: 1.5)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          backgroundColor: primary,
          foregroundColor: scheme.onPrimary,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          backgroundColor: primary,
          foregroundColor: scheme.onPrimary,
          elevation: 1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          foregroundColor: primary,
          side: BorderSide(color: primary.withValues(alpha: .7)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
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
        headingRowColor: WidgetStatePropertyAll(isDark ? BizFloColors.darkSurfaceRaised : const Color(0xFFF2F0EB)),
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
        backgroundColor: isDark ? BizFloColors.darkSurfaceRaised : const Color(0xFF1F1F1F),
        contentTextStyle: const TextStyle(fontFamily: 'Inter', color: Colors.white, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: primary.withValues(alpha: .16)),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: const Color(0xFF1F1F1F), borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontFamily: 'Inter', color: Colors.white, fontSize: 12),
      ),
    );
  }
}
