import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/features/dashboard/presentation/dashboard_page.dart';

void main() {
  const organisation = <String, dynamic>{
    'id': 'test-org',
    'name': 'Test Workspace',
    'base_currency': 'USD',
  };

  testWidgets('dashboard shows only modules allowed by assigned permissions',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DashboardPage(
          organisation: organisation,
          permissions: const {'inventory.read', 'sales.read'},
          onSwitchOrganisation: (_) {},
        ),
      ),
    );

    expect(find.text('Good to see you'), findsOneWidget);
    expect(find.text('Inventory'), findsWidgets);
    expect(find.text('Sales'), findsWidgets);
    expect(find.text('Accounting'), findsNothing);
    expect(find.text('Payroll'), findsNothing);
  });

  testWidgets('dashboard adapts to a compact window', (tester) async {
    tester.view.physicalSize = const Size(480, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: DashboardPage(
          organisation: organisation,
          permissions: const {'inventory.read'},
          onSwitchOrganisation: (_) {},
        ),
      ),
    );

    expect(find.text('ZimBrain ERP'), findsOneWidget);
    expect(find.byType(Drawer), findsNothing);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('Inventory'), findsWidgets);
  });
}
