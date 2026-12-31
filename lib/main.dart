import 'dart:convert';
import 'dart:typed_data';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/database/local_database.dart';
import 'core/theme/bizflo_theme.dart';

Future<void> _handleAuthLink(Uri uri) async {
  if (uri.scheme != 'bizflo' || uri.host != 'auth' || uri.path != '/callback') return;
  final refreshToken = uri.queryParameters['refresh_token'];
  if (refreshToken == null || refreshToken.isEmpty) return;
  if (Supabase.instance.client.auth.currentSession?.refreshToken == refreshToken) return;
  try {
    await Supabase.instance.client.auth.setSession(refreshToken);
  } catch (error) {
    debugPrint('BizFlo auth callback could not restore the session: $error');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BizFloBootstrap());
}

class BizFloBootstrap extends StatefulWidget {
  const BizFloBootstrap({super.key});

  @override
  State<BizFloBootstrap> createState() => _BizFloBootstrapState();
}

class _BizFloBootstrapState extends State<BizFloBootstrap> {
  late final Future<void> _startup = _initialise().timeout(const Duration(seconds: 45));

  Future<void> _initialise() async {
    try {
      final appLinks = AppLinks();
      await dotenv.load(fileName: '.env');

      final encodedFont = await rootBundle.loadString('assets/fonts/inter_variable.ttf.base64');
      final normalizedFont = encodedFont.replaceAll(RegExp(r'\s'), '');
      final fontBytes = base64Decode(normalizedFont);
      final fontLoader = FontLoader('Inter')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(fontBytes)));
      await fontLoader.load();

      await BizFloTheme.restoreMode();

      final config = AppConfig.fromEnvironment();
      await Supabase.initialize(url: config.supabaseUrl, anonKey: config.supabaseAnonKey);

      appLinks.uriLinkStream.listen(
        _handleAuthLink,
        onError: (Object error) => debugPrint('BizFlo auth link stream error: $error'),
      );

      try {
        final initialLink = await appLinks.getInitialLink();
        if (initialLink != null) await _handleAuthLink(initialLink);
      } catch (error) {
        debugPrint('Could not read the initial BizFlo auth callback: $error');
      }

      await LocalDatabase.instance.initialize();
    } catch (error, stackTrace) {
      debugPrint('BizFlo startup failed: $error\n$stackTrace');
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              backgroundColor: Color(0xFFF7F7F7),
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Starting BizFlo...'),
                  ],
                ),
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          return MaterialApp(
            title: 'BizFlo startup error',
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              backgroundColor: const Color(0xFFF7F7F7),
              body: SafeArea(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'BizFlo could not start',
                          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'The app stopped during startup. This error explains which step needs attention:',
                        ),
                        const SizedBox(height: 16),
                        SelectableText(
                          snapshot.error.toString(),
                          style: const TextStyle(color: Color(0xFFB3261E)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return const BizFloApp();
      },
    );
  }
}
