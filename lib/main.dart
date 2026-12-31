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
  final appLinks = AppLinks();
  await dotenv.load(fileName: '.env');
  final encodedFont = await rootBundle.loadString('assets/fonts/inter_variable.ttf.base64');
  final fontBytes = base64Decode(encodedFont);
  final fontLoader = FontLoader('Inter')
    ..addFont(Future<ByteData>.value(ByteData.sublistView(fontBytes)));
  await fontLoader.load();
  final config = AppConfig.fromEnvironment();
  await Supabase.initialize(url: config.supabaseUrl, anonKey: config.supabaseAnonKey);
  appLinks.uriLinkStream.listen(_handleAuthLink);
  try {
    final initialLink = await appLinks.getInitialLink();
    if (initialLink != null) await _handleAuthLink(initialLink);
  } catch (error) {
    debugPrint('Could not read the initial BizFlo auth callback: $error');
  }
  await LocalDatabase.instance.initialize();
  runApp(const BizFloApp());
}
