import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zimbrain_erp/core/theme/bizflo_theme.dart';

void main() {
  test('BizFlo light theme uses the royal blue design tokens', () {
    final theme = BizFloTheme.light;
    expect(theme.colorScheme.primary, BizFloColors.royalBlue);
    expect(theme.scaffoldBackgroundColor, BizFloColors.canvas);
    expect(theme.brightness, Brightness.light);
    expect(theme.textTheme.bodyMedium?.fontFamily, 'Inter');
  });

  test('restores the saved theme preference', () async {
    SharedPreferences.setMockInitialValues({'bizflo.theme_mode': 'dark'});
    await BizFloTheme.restoreMode();
    expect(BizFloTheme.mode.value, ThemeMode.dark);
  });

  test('saves the selected theme preference', () async {
    SharedPreferences.setMockInitialValues({});
    BizFloTheme.setMode(ThemeMode.light);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString('bizflo.theme_mode'), 'light');
  });

  test('BizFlo dark theme keeps the same brand accent', () {
    final theme = BizFloTheme.dark;
    expect(theme.colorScheme.primary, BizFloColors.lightBlue);
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, isNot(BizFloColors.canvas));
  });
}
