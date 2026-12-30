import 'package:flutter/material.dart';

import 'features/auth/presentation/login_page.dart';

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
        home: home ?? const LoginPage(),
      );
}
