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

  testWidgets('Accounting home and glass footer are visible without a top app bar', (tester) async {
    await pumpDashboard(tester);
    expect(find.byTooltip('Choose workspace'), findsOneWidget);
    expect(find.text('Get your books ready'), findsOneWidget);
    expect(find.text('Chart of Accounts'), findsWidgets);
    expect(find.text('Sales Invoice'), findsWidgets);
    expect(find.text('Purchase Invoice'), findsWidgets);
    expect(find.text('Journal Entry'), findsWidgets);
    expect(find.byTooltip('Home'), findsWidgets);
    expect(find.byTooltip('Contact'), findsOneWidget);
    expect(find.byTooltip('Notifications'), findsOneWidget);
    expect(find.byTooltip('Theme'), findsOneWidget);
    expect(find.byTooltip('Search'), findsOneWidget);
    expect(find.text('Contact'), findsNothing);
    expect(find.text('Notifications'), findsNothing);
    expect(find.text('Theme'), findsNothing);
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('Coming soon'), findsNothing);
  });

  testWidgets('unfinished workspace destinations are not exposed as coming soon pages', (tester) async {
    await pumpDashboard(tester);
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('Stock'), findsNothing);
    expect(find.text('Human Resources'), findsNothing);
    expect(find.text('Payroll'), findsNothing);
  });

  testWidgets('compact layout exposes the workspace navigation drawer', (tester) async {
    await pumpDashboard(tester, size: const Size(480, 900));
    expect(find.byTooltip('Open navigation'), findsOneWidget);
    await tester.tap(find.byTooltip('Open navigation'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    await tester.tap(find.byTooltip('Choose workspace'));
    await tester.pumpAndSettle();
    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Sales'), findsOneWidget);
    expect(find.text('Purchases'), findsOneWidget);
    expect(find.text('Stock'), findsOneWidget);
    expect(find.text('Accounting'), findsWidgets);
    expect(find.text('Budgeting'), findsOneWidget);
    expect(find.text('Setup'), findsOneWidget);
  });
}
