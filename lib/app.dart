import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'features/auth/presentation/login_page.dart';
import 'features/organisation/presentation/organisation_page.dart';

class ZimBrainApp extends StatelessWidget {
  const ZimBrainApp({super.key, this.home});

  final Widget? home;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ZimBrain ERP',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFFB85C38),
          ),
          useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFFF7F6F2),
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
