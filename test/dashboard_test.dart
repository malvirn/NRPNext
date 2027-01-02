import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/features/dashboard/presentation/dashboard_page.dart';

void main() {
  const organisation = <String, dynamic>{
    'id': 'test-org',
    'name': 'Test Workspace',
    'base_currency': 'USD',
  };

  Future<void> pumpDashboard(WidgetTester tester, {Size size = const Size(1440, 1000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: DashboardPage(
        organisation: organisation,
        permissions: const {},
        onSwitchOrganisation: (_) {},
      ),
    ));
  }

  testWidgets('labelled sidebar and footer are visible', (tester) async {
    await pumpDashboard(tester);
    for (final label in ['Overview', 'Workshop', 'Job Cards', 'Technicians', 'Sales', 'Purchases', 'Stock', 'Accounting', 'Budgeting', 'Setup', 'Vehicles', 'Quotations', 'Point of Sale', 'Receipts', 'Parts Catalogue', 'Balance Sheet', 'Sign out']) {
      expect(find.text(label), findsWidgets);
    }
    for (final tip in ['Home', 'Search', 'Notifications', 'Theme']) {
      expect(find.byTooltip(tip), findsOneWidget);
    }
    expect(find.byTooltip('Contact'), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Automotive workspace'), findsOneWidget);
    expect(find.text('Quick actions'), findsOneWidget);
  });

  testWidgets('compact layout opens the labelled drawer', (tester) async {
    await pumpDashboard(tester, size: const Size(480, 900));
    await tester.tap(find.byTooltip('Open navigation'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('Chart of Accounts'), findsWidgets);
  });
}
