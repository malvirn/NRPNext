import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/bizflo_theme.dart';
import 'features/auth/presentation/login_page.dart';
import 'features/organisation/presentation/organisation_page.dart';

class BizFloApp extends StatelessWidget {
  const BizFloApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'BizFlo ERP',
        debugShowCheckedModeBanner: false,
        theme: BizFloTheme.light,
        darkTheme: BizFloTheme.dark,
        themeMode: ThemeMode.system,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            boldText: MediaQuery.boldTextOf(context),
          ),
          child: child ?? const SizedBox.shrink(),
        ),
        home: home ?? const AuthGate(),
      );
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
        stream: Supabase.instance.client.auth.onAuthStateChange,
        builder: (context, snapshot) {
          final user = snapshot.data?.session?.user ??
              Supabase.instance.client.auth.currentUser;
          return user == null
              ? const LoginPage()
              : const OrganisationPage();
        },
      );
}
