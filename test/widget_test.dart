import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/app.dart';

void main() {
  testWidgets('ZimBrain ERP application loads', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ZimBrainApp(
        home: Scaffold(
          body: Text('ZimBrain ERP'),
        ),
      ),
    );

    expect(find.text('ZimBrain ERP'), findsOneWidget);
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
