import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  const AppConfig({required this.supabaseUrl, required this.supabaseAnonKey});
  final String supabaseUrl;
  final String supabaseAnonKey;
  factory AppConfig.fromEnvironment() {
    const buildUrl = String.fromEnvironment('SUPABASE_URL');
    const buildKey = String.fromEnvironment('SUPABASE_ANON_KEY');
    final url = buildUrl.trim().isNotEmpty
        ? buildUrl.trim()
        : (dotenv.env['SUPABASE_URL']?.trim() ?? '');
    final key = buildKey.trim().isNotEmpty
        ? buildKey.trim()
        : (dotenv.env['SUPABASE_ANON_KEY']?.trim() ?? '');
    if (url.isEmpty || key.isEmpty || key.startsWith('PASTE_')) {
      throw StateError('Configure SUPABASE_URL and SUPABASE_ANON_KEY in the .env file.');
    }
    return AppConfig(supabaseUrl: url, supabaseAnonKey: key);
  }
}
