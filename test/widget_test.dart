import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/app.dart';

void main() {
  testWidgets('BizFlo application loads', (WidgetTester tester) async {
    await tester.pumpWidget(
      const BizFloApp(
        home: Scaffold(
          body: Text('BizFlo ERP'),
        ),
      ),
    );

    expect(find.text('ZimBrain ERP'), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
