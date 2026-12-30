import 'package:supabase_flutter/supabase_flutter.dart';

class OrganisationRepository {
  OrganisationRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> myOrganisations() async {
    final rows = await _client
        .from('organization_members')
        .select('organization_id, organizations(id, name, base_currency)')
        .eq('user_id', _client.auth.currentUser!.id)
        .eq('status', 'active');

    return rows.cast<Map<String, dynamic>>();
  }
}
