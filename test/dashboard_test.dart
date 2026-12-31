import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/features/dashboard/presentation/dashboard_page.dart';

void main() {
  const organisation = <String, dynamic>{
    'id': 'test-org',
    'name': 'Test Workspace',
    'base_currency': 'USD',
  };

  testWidgets('Accounting home reproduces the ERPNext workspace structure',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: DashboardPage(
          organisation: organisation,
          permissions: const {},
          onSwitchOrganisation: (_) {},
        ),
      ),
    );

    expect(find.text('Accounting'), findsOneWidget);
    expect(find.text('Get your books ready'), findsOneWidget);
    expect(find.text('Review your chart of accounts'), findsOneWidget);
    expect(find.text('Review your taxes'), findsOneWidget);
    expect(find.text('Add the bank account you use'), findsOneWidget);
    expect(find.text('Profit and Loss'), findsOneWidget);
    expect(find.text('Chart of Accounts'), findsWidgets);
    expect(find.text('Sales Invoice'), findsWidgets);
    expect(find.text('Purchase Invoice'), findsWidgets);
    expect(find.text('Journal Entry'), findsWidgets);
  });

  testWidgets('compact layout exposes the workspace navigation drawer',
      (tester) async {
    tester.view.physicalSize = const Size(480, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: DashboardPage(
          organisation: organisation,
          permissions: const {},
          onSwitchOrganisation: (_) {},
        ),
      ),
    );

    expect(find.byTooltip('Open navigation'), findsOneWidget);
    await tester.tap(find.byTooltip('Open navigation'));
    await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(Drawer),
        matching: find.text('Chart of Accounts'),
      ),
      findsOneWidget,
    );
  });
}
