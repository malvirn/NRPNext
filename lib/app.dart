import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/bizflo_theme.dart';
import 'core/widgets/bizflo_mark.dart';
import 'features/auth/presentation/login_page.dart';
import 'features/auth/presentation/force_password_change_page.dart';
import 'features/organisation/presentation/organisation_page.dart';

class BizFloApp extends StatelessWidget {
  const BizFloApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: BizFloTheme.mode,
        builder: (context, mode, _) => MaterialApp(
        title: 'BizFlo ERP',
        debugShowCheckedModeBanner: false,
        theme: BizFloTheme.light,
        darkTheme: BizFloTheme.dark,
        themeMode: mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            boldText: MediaQuery.boldTextOf(context),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
        home: home ?? const AuthGate(),
      ),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
            return const _BizFloSplashScreen();
          }
          final user = snapshot.hasData
              ? snapshot.data!.session?.user
              : Supabase.instance.client.auth.currentUser;
          if (user == null) return const LoginPage();
          if (user.appMetadata['must_change_password'] == true) {
            return const ForcePasswordChangePage();
          }
          return const OrganisationPage();
        },
      );
}

class _BizFloSplashScreen extends StatelessWidget {
  const _BizFloSplashScreen();

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: reduceMotion ? 1 : 0.88, end: 1),
              duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
              builder: (context, scale, child) => Transform.scale(
                scale: scale,
                child: child,
              ),
              child: const BizFloMark(size: 64),
            ),
            const SizedBox(height: 18),
            Text('BizFlo ERP', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text('Your business, in one place', style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 24),
            const SizedBox(width: 120, child: LinearProgressIndicator(minHeight: 3)),
          ],
        ),
      ),
    );
  }
}
