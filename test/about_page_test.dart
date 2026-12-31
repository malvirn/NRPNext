import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimbrain_erp/core/widgets/about_page.dart';

void main() {
  testWidgets('About shows developer contacts on a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: AboutPage()));
    expect(find.text('Malvirn Gomo'), findsOneWidget);
    expect(find.text('malvirngomo8@gmail.com'), findsOneWidget);
    expect(find.text('+263711478580'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
