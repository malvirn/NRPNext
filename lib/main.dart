import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/database/local_database.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  final encodedFont = await rootBundle.loadString('assets/fonts/inter_variable.ttf.base64');
  final fontBytes = base64Decode(encodedFont);
  final fontLoader = FontLoader('Inter')
    ..addFont(Future<ByteData>.value(ByteData.sublistView(fontBytes)));
  await fontLoader.load();
  final config = AppConfig.fromEnvironment();
  await Supabase.initialize(url: config.supabaseUrl, anonKey: config.supabaseAnonKey);
  await LocalDatabase.instance.initialize();
  runApp(const BizFloApp());
}
