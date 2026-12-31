import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/core/theme/bizflo_theme.dart';

void main() {
  test('BizFlo light theme uses the royal blue design tokens', () {
    final theme = BizFloTheme.light;
    expect(theme.colorScheme.primary, BizFloColors.royalBlue);
    expect(theme.scaffoldBackgroundColor, BizFloColors.canvas);
    expect(theme.brightness, Brightness.light);
    expect(theme.textTheme.bodyMedium?.fontFamily, 'Inter');
  });

  test('BizFlo dark theme keeps the same brand accent', () {
    final theme = BizFloTheme.dark;
    expect(theme.colorScheme.primary, BizFloColors.lightBlue);
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, isNot(BizFloColors.canvas));
  });
}
