import 'package:supabase_flutter/supabase_flutter.dart';

class OrganisationRepository {
  OrganisationRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> myOrganisations() async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in before loading organisations.');
    final rows = await _client
        .from('organization_members')
        .select('organization_id, organizations(id, name, base_currency)')
        .eq('user_id', user.id)
        .eq('status', 'active');
    return rows.cast<Map<String, dynamic>>();
  }

  Future<void> createOrganisation({
    required String name,
    required String baseCurrency,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in before creating an organisation.');
    final slug = name
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in before loading permissions.');

    final membership = await _client
        .from('organization_members')
        .select('id')
        .eq('organization_id', organisationId)
        .eq('user_id', user.id)
        .eq('status', 'active')
        .maybeSingle();

    if (membership == null) {
      throw StateError('You are not an active member of this organisation.');
    }

    final assignments = await _client
        .from('member_roles')
        .select('roles(role_permissions(permissions(code)))')
        .eq('organization_id', organisationId)
        .eq('member_id', membership['id']);

    final codes = <String>{};
    for (final assignment in assignments) {
      final role = assignment['roles'];
      if (role is! Map) continue;
      final rolePermissions = role['role_permissions'];
      if (rolePermissions is! List) continue;
      for (final rolePermission in rolePermissions) {
        if (rolePermission is! Map) continue;
        final permission = rolePermission['permissions'];
        if (permission is Map && permission['code'] is String) {
          codes.add(permission['code'] as String);
        }
      }
    }
    return codes;
  }
}
), '');
    if (slug.length < 2) throw ArgumentError('Enter a valid organisation name.');
    await _client.from('organizations').insert({
      'name': name.trim(),
      'slug': slug,
      'country_code': 'ZW',
      'base_currency': baseCurrency.trim().toUpperCase(),
      'created_by': user.id,
    });
  }

  Future<Set<String>> permissionsForOrganisation(String organisationId) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in before loading permissions.');

    final membership = await _client
        .from('organization_members')
        .select('id')
        .eq('organization_id', organisationId)
        .eq('user_id', user.id)
        .eq('status', 'active')
        .maybeSingle();

    if (membership == null) {
      throw StateError('You are not an active member of this organisation.');
    }

    final assignments = await _client
        .from('member_roles')
        .select('roles(role_permissions(permissions(code)))')
        .eq('organization_id', organisationId)
        .eq('member_id', membership['id']);

    final codes = <String>{};
    for (final assignment in assignments) {
      final role = assignment['roles'];
      if (role is! Map) continue;
      final rolePermissions = role['role_permissions'];
      if (rolePermissions is! List) continue;
      for (final rolePermission in rolePermissions) {
        if (rolePermission is! Map) continue;
        final permission = rolePermission['permissions'];
        if (permission is Map && permission['code'] is String) {
          codes.add(permission['code'] as String);
        }
      }
    }
    return codes;
  }
}
