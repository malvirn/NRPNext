import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../database/local_database.dart';
import 'outbox_item.dart';

/// Offline changes are stored locally. Server sync is intentionally disabled until
/// each supported entity has an authorised domain mutation RPC.
class SyncService {
  SyncService({SupabaseClient? client, LocalDatabase? localDatabase})
      : _client = client ?? Supabase.instance.client,
        _local = localDatabase ?? LocalDatabase.instance;

  final SupabaseClient _client;
  final LocalDatabase _local;

  Future<bool> hasNetwork() async =>
      (await Connectivity().checkConnectivity())
          .any((result) => result != ConnectivityResult.none);

  Future<void> queueChange({
    required String organisationId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
    int? baseVersion,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Sign in before queuing changes.');
    }

    final now = DateTime.now().toUtc().toIso8601String();
    await _local.database.insert('local_outbox', {
      'id': const Uuid().v4(),
      'user_id': user.id,
      'organisation_id': organisationId,
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'base_version': baseVersion,
      'payload': jsonEncode(payload),
      'status': 'pending',
      'created_at': now,
    });
  }

  Future<List<OutboxItem>> pendingItems() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Sign in before loading pending changes.');
    }

    final rows = await _local.database.query(
      'local_outbox',
      where: 'user_id = ? AND status = ?',
      whereArgs: [user.id, 'pending'],
      orderBy: 'created_at ASC',
    );

    return rows
        .map(
          (row) => OutboxItem(
            id: row['id'] as String,
            userId: row['user_id'] as String,
            organisationId: row['organisation_id'] as String,
            entityType: row['entity_type'] as String,
            entityId: row['entity_id'] as String,
            operation: row['operation'] as String,
            payload: row['payload'] as String,
            createdAt: row['created_at'] as String,
            baseVersion: row['base_version'] as int?,
          ),
        )
        .toList();
  }

  Future<void> syncPendingItems() async {
    if (!await hasNetwork()) return;
    if (_client.auth.currentUser == null) {
      throw StateError('Sign in before synchronising.');
    }
    throw UnsupportedError(
      'Offline sync is not available yet. Your pending changes remain saved on this device.',
    );
  }
}
