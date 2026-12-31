import 'package:supabase_flutter/supabase_flutter.dart';

class ChartOfAccountsRepository {
  ChartOfAccountsRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> loadAccounts(String organisationId) async {
    final rows = await _client
        .from('accounts')
        .select('*, account_groups!inner(id, code, name, account_type, normal_balance)')
        .eq('organization_id', organisationId)
        .order('code');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> loadGroups(String organisationId) async {
    final rows = await _client
        .from('account_groups')
        .select('id, code, name, account_type, normal_balance')
        .eq('organization_id', organisationId)
        .order('code');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> createAccount({
    required String organisationId,
    required String groupId,
    required String code,
    required String name,
    String? parentId,
    String? description,
    required bool allowManualEntries,
  }) async {
    final group = await _client
        .from('account_groups')
        .select('account_type, normal_balance')
        .eq('id', groupId)
        .eq('organization_id', organisationId)
        .single();

    await _client.from('accounts').insert({
      'organization_id': organisationId,
      'account_group_id': groupId,
      'parent_id': parentId,
      'code': code.trim(),
      'name': name.trim(),
      'account_type': group['account_type'],
      'normal_balance': group['normal_balance'],
      'description': _clean(description),
      'allow_manual_entries': allowManualEntries,
    });
  }

  Future<void> updateAccount({
    required String accountId,
    required String organisationId,
    required String groupId,
    required String code,
    required String name,
    String? parentId,
    String? description,
    required bool allowManualEntries,
    required bool isActive,
  }) async {
    final group = await _client
        .from('account_groups')
        .select('account_type, normal_balance')
        .eq('id', groupId)
        .eq('organization_id', organisationId)
        .single();

    await _client.from('accounts').update({
      'account_group_id': groupId,
      'parent_id': parentId,
      'code': code.trim(),
      'name': name.trim(),
      'account_type': group['account_type'],
      'normal_balance': group['normal_balance'],
      'description': _clean(description),
      'allow_manual_entries': allowManualEntries,
      'is_active': isActive,
    }).eq('id', accountId).eq('organization_id', organisationId);
  }

  static String? _clean(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text;
  }
}
