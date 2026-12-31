import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  const AppConfig({required this.supabaseUrl, required this.supabaseAnonKey, required this.authWebUrl});
  final String supabaseUrl;
  final String supabaseAnonKey;
  final String authWebUrl;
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
    const authBuildUrl = String.fromEnvironment('BIZFLO_AUTH_URL');
    final authWebUrl = authBuildUrl.trim().isNotEmpty
        ? authBuildUrl.trim().replaceAll(RegExp(r'/
  }
}
), '')
        : (dotenv.env['BIZFLO_AUTH_URL']?.trim().replaceAll(RegExp(r'/
  }
}
), '') ?? 'https://bizflo-auth.pages.dev');
    return AppConfig(supabaseUrl: url, supabaseAnonKey: key, authWebUrl: authWebUrl);
  }
}
