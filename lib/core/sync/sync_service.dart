import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../database/local_database.dart';
import 'outbox_item.dart';

/// Coordinates sync bookkeeping. Business mutations must go through their
/// authorised domain RPCs; enqueue_sync_item alone never changes ERP data.
class SyncService {
  SyncService({
    SupabaseClient? client,
    LocalDatabase? localDatabase,
  })  : _client = client ?? Supabase.instance.client,
        _local = localDatabase ?? LocalDatabase.instance;

  final SupabaseClient _client;
  final LocalDatabase _local;

  Future<bool> hasNetwork() async {
    final results = await Connectivity().checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }

  Future<void> queueChange({
    required String organisationId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
    int? baseVersion,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final id = const Uuid().v4();

    await _local.database.insert('local_outbox', {
      'id': id,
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
    final rows = await _local.database.query(
      'local_outbox',
      where: 'status = ?',
      whereArgs: ['pending'],
      orderBy: 'created_at ASC',
    );
    return rows.map((row) => OutboxItem(
      id: row['id'] as String,
      organisationId: row['organisation_id'] as String,
      entityType: row['entity_type'] as String,
      entityId: row['entity_id'] as String,
      operation: row['operation'] as String,
      payload: row['payload'] as String,
      createdAt: row['created_at'] as String,
      baseVersion: row['base_version'] as int?,
    )).toList();
  }

  /// Initial protocol hook. Domain-specific dispatch is deliberately explicit:
  /// do not mark an item applied until its authorised business RPC succeeds.
  Future<void> syncPendingItems() async {
    if (!await hasNetwork()) return;
    if (_client.auth.currentUser == null) {
      throw StateError('Sign in before synchronising.');
    }
    // Next milestone: device registration, batch start, per-entity RPC
    // dispatch, mark_sync_item_result, conflict handling and batch finish.
  }
}
