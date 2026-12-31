import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/core/theme/bizflo_theme.dart';
import 'package:zimbrain_erp/features/organisation/presentation/user_management_page.dart';

void main() {
  for (final width in [320.0, 360.0, 768.0, 1024.0, 1440.0]) {
    testWidgets('user management access screen fits at ${width.toInt()}px', (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(Size(width, 820));
      await tester.pumpWidget(
        MaterialApp(
          theme: BizFloTheme.light,
          home: const UserManagementPage(
            organizationId: '00000000-0000-0000-0000-000000000001',
            organizationName: 'Test organisation',
            permissions: {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Access restricted'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
