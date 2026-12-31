import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:zimbrain_erp/app.dart';
import 'package:zimbrain_erp/features/auth/presentation/forgot_password_page.dart';
import 'package:zimbrain_erp/features/auth/presentation/login_page.dart';
import 'package:zimbrain_erp/features/auth/presentation/register_page.dart';
import 'package:zimbrain_erp/features/auth/presentation/verify_email_page.dart';
import 'package:zimbrain_erp/features/dashboard/presentation/dashboard_page.dart';

void main() {
  const widths = <double>[320, 360, 768, 1024, 1440];

  Future<void> expectNoLayoutException(
    WidgetTester tester,
    double width,
    Widget page, {
    double height = 820,
  }) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(Size(width, height));
    await tester.pumpWidget(BizFloApp(home: page));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'Layout failed at $width x $height');
  }

  group('BizFlo responsive authentication layouts', () {
    for (final width in widths) {
      testWidgets('login fits at width $width', (tester) async {
        await expectNoLayoutException(tester, width, const LoginPage());
      });

      testWidgets('registration fits at width $width', (tester) async {
        await expectNoLayoutException(tester, width, const RegisterPage());
      });
    }


    for (final width in widths) {
      testWidgets('dashboard adapts at width $width', (tester) async {
        await expectNoLayoutException(
          tester,
          width,
          DashboardPage(
            organisation: const {
              'id': 'test-organisation',
              'name': 'BizFlo Demo',
              'base_currency': 'USD',
            },
            permissions: const <String>{},
            onSwitchOrganisation: (_) {},
          ),
        );
      });
    }

    testWidgets('login remains scrollable with keyboard-sized viewport', (tester) async {
      await expectNoLayoutException(
        tester,
        320,
        const LoginPage(),
        height: 480,
      );
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });

    testWidgets('verification and password recovery fit on narrow phones', (tester) async {
      await expectNoLayoutException(tester, 320, const VerifyEmailPage(email: 'person@example.com'));
      await expectNoLayoutException(tester, 360, const ForgotPasswordPage());
    });
  });
}
