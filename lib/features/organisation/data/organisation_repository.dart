import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/local_database.dart';

String createOrganisationSlug(String name) {
  final baseSlug = name.trim().toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+
  OrganisationRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;
  final LocalDatabase _local = LocalDatabase.instance;

  Future<List<Map<String, dynamic>>> myOrganisations() async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in before loading organisations.');

    try {
      final rows = await _client
          .from('organization_members')
          .select('organization_id, organizations(id, name, base_currency)')
          .eq('user_id', user.id)
          .eq('status', 'active');
      final organisations = rows.cast<Map<String, dynamic>>();
      final db = _local.database;
      final now = DateTime.now().toUtc().toIso8601String();
      final batch = db.batch();
      for (final row in organisations) {
        final organisation = row['organizations'];
        if (organisation is! Map) continue;
        batch.insert(
          'cached_organisations',
          {
            'id': organisation['id'],
            'user_id': user.id,
            'name': organisation['name'],
            'currency_code': organisation['base_currency'],
            'last_synced_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
      return organisations;
    } catch (_) {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.any((result) => result != ConnectivityResult.none)) rethrow;
      final cached = await _local.database.query(
        'cached_organisations',
        where: 'user_id = ?',
        whereArgs: [user.id],
        orderBy: 'name COLLATE NOCASE ASC',
      );
      if (cached.isEmpty) rethrow;
      return cached.map((row) => {
        'organization_id': row['id'],
        'organizations': {
          'id': row['id'],
          'name': row['name'],
          'base_currency': row['currency_code'],
        },
        'offline_cached': true,
      }).toList();
    }
  }

  Future<void> createOrganisation({
    required String name,
    required String baseCurrency,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in before creating an organisation.');
    final slug = createOrganisationSlug(name);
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

    try {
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
      await _local.database.insert(
        'cached_permissions',
        {
          'organisation_id': organisationId,
          'user_id': user.id,
          'permissions_json': jsonEncode(codes.toList()),
          'last_synced_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return codes;
    } catch (_) {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.any((result) => result != ConnectivityResult.none)) rethrow;
      final rows = await _local.database.query(
        'cached_permissions',
        where: 'organisation_id = ? AND user_id = ?',
        whereArgs: [organisationId, user.id],
        limit: 1,
      );
      if (rows.isEmpty) rethrow;
      final decoded = jsonDecode(rows.first['permissions_json'] as String);
      return (decoded as List).whereType<String>().toSet();
    }
  }
}
), '');
    final slug = '${baseSlug.substring(0, baseSlug.length > 140 ? 140 : baseSlug.length)}-${const Uuid().v4().substring(0, 8)}';
    if (slug.length < 2) {
      throw ArgumentError('Enter a valid organisation name.');
    }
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

    try {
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
      await _local.database.insert(
        'cached_permissions',
        {
          'organisation_id': organisationId,
          'user_id': user.id,
          'permissions_json': jsonEncode(codes.toList()),
          'last_synced_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return codes;
    } catch (_) {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.any((result) => result != ConnectivityResult.none)) rethrow;
      final rows = await _local.database.query(
        'cached_permissions',
        where: 'organisation_id = ? AND user_id = ?',
        whereArgs: [organisationId, user.id],
        limit: 1,
      );
      if (rows.isEmpty) rethrow;
      final decoded = jsonDecode(rows.first['permissions_json'] as String);
      return (decoded as List).whereType<String>().toSet();
    }
  }
}
), '');
  if (baseSlug.length < 2) {
    throw ArgumentError('Enter a valid organisation name.');
  }
  return '$baseSlug-${const Uuid().v4().substring(0, 8)}';
}

class OrganisationRepository {
  OrganisationRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;
  final LocalDatabase _local = LocalDatabase.instance;

  Future<List<Map<String, dynamic>>> myOrganisations() async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in before loading organisations.');

    try {
      final rows = await _client
          .from('organization_members')
          .select('organization_id, organizations(id, name, base_currency)')
          .eq('user_id', user.id)
          .eq('status', 'active');
      final organisations = rows.cast<Map<String, dynamic>>();
      final db = _local.database;
      final now = DateTime.now().toUtc().toIso8601String();
      final batch = db.batch();
      for (final row in organisations) {
        final organisation = row['organizations'];
        if (organisation is! Map) continue;
        batch.insert(
          'cached_organisations',
          {
            'id': organisation['id'],
            'user_id': user.id,
            'name': organisation['name'],
            'currency_code': organisation['base_currency'],
            'last_synced_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
      return organisations;
    } catch (_) {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.any((result) => result != ConnectivityResult.none)) rethrow;
      final cached = await _local.database.query(
        'cached_organisations',
        where: 'user_id = ?',
        whereArgs: [user.id],
        orderBy: 'name COLLATE NOCASE ASC',
      );
      if (cached.isEmpty) rethrow;
      return cached.map((row) => {
        'organization_id': row['id'],
        'organizations': {
          'id': row['id'],
          'name': row['name'],
          'base_currency': row['currency_code'],
        },
        'offline_cached': true,
      }).toList();
    }
  }

  Future<void> createOrganisation({
    required String name,
    required String baseCurrency,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Sign in before creating an organisation.');
    final baseSlug = name.trim().toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (baseSlug.length < 2) {
      throw ArgumentError('Enter a valid organisation name.');
    }
    final slug = '$baseSlug-${const Uuid().v4().substring(0, 8)}';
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

    try {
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
      await _local.database.insert(
        'cached_permissions',
        {
          'organisation_id': organisationId,
          'user_id': user.id,
          'permissions_json': jsonEncode(codes.toList()),
          'last_synced_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return codes;
    } catch (_) {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.any((result) => result != ConnectivityResult.none)) rethrow;
      final rows = await _local.database.query(
        'cached_permissions',
        where: 'organisation_id = ? AND user_id = ?',
        whereArgs: [organisationId, user.id],
        limit: 1,
      );
      if (rows.isEmpty) rethrow;
      final decoded = jsonDecode(rows.first['permissions_json'] as String);
      return (decoded as List).whereType<String>().toSet();
    }
  }
}
), '');
    final slug = '${baseSlug.substring(0, baseSlug.length > 140 ? 140 : baseSlug.length)}-${const Uuid().v4().substring(0, 8)}';
    if (slug.length < 2) {
      throw ArgumentError('Enter a valid organisation name.');
    }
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

    try {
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
      await _local.database.insert(
        'cached_permissions',
        {
          'organisation_id': organisationId,
          'user_id': user.id,
          'permissions_json': jsonEncode(codes.toList()),
          'last_synced_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return codes;
    } catch (_) {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.any((result) => result != ConnectivityResult.none)) rethrow;
      final rows = await _local.database.query(
        'cached_permissions',
        where: 'organisation_id = ? AND user_id = ?',
        whereArgs: [organisationId, user.id],
        limit: 1,
      );
      if (rows.isEmpty) rethrow;
      final decoded = jsonDecode(rows.first['permissions_json'] as String);
      return (decoded as List).whereType<String>().toSet();
    }
  }
}
