import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class LocalDatabase {
  LocalDatabase._();
  static final LocalDatabase instance = LocalDatabase._();

  Database? _database;

  Database get database {
    final db = _database;
    if (db == null) throw StateError('Local database is not initialized.');
    return db;
  }

  Future<void> initialize() async {
    if (_database != null) return;
    if (!kIsWeb && (Platform.isLinux || Platform.isWindows)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    final path = p.join(directory.path, 'zimbrain_local.db');
    _database = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, version) async => _createBaseTables(db),
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createOfflineTables(db);
          if (oldVersion < 3) {
            await db.execute('ALTER TABLE cached_organisations ADD COLUMN user_id TEXT');
            await db.execute('ALTER TABLE cached_permissions ADD COLUMN user_id TEXT');
            await db.execute('ALTER TABLE local_records ADD COLUMN user_id TEXT');
          }
        },
      ),
    );
  }

  Future<void> _createBaseTables(DatabaseExecutor db) async {
    await db.execute(
      "CREATE TABLE local_outbox (id TEXT PRIMARY KEY, organisation_id TEXT NOT NULL, entity_type TEXT NOT NULL, entity_id TEXT NOT NULL, operation TEXT NOT NULL, base_version INTEGER, payload TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending', attempts INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, last_error TEXT)",
    );
    await db.execute(
      'CREATE INDEX idx_local_outbox_status ON local_outbox(status, created_at)',
    );
    await db.execute(
      'CREATE TABLE local_metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at TEXT NOT NULL)',
    );
    await _createOfflineTables(db);
  }

  Future<void> _createOfflineTables(DatabaseExecutor db) async {
    await db.execute(
      'CREATE TABLE IF NOT EXISTS cached_organisations (id TEXT PRIMARY KEY, user_id TEXT, name TEXT NOT NULL, currency_code TEXT, last_synced_at TEXT)',
    );
    await db.execute(
      'CREATE TABLE IF NOT EXISTS cached_permissions (organisation_id TEXT NOT NULL, user_id TEXT, permissions_json TEXT NOT NULL, last_synced_at TEXT NOT NULL, PRIMARY KEY (organisation_id, user_id))',
    );
    await db.execute(
      "CREATE TABLE IF NOT EXISTS local_records (organisation_id TEXT NOT NULL, user_id TEXT, entity_type TEXT NOT NULL, entity_id TEXT NOT NULL, payload TEXT NOT NULL, sync_status TEXT NOT NULL DEFAULT 'pending', updated_at TEXT NOT NULL, PRIMARY KEY (organisation_id, entity_type, entity_id))",
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_local_records_type ON local_records(organisation_id, entity_type, updated_at)',
    );
  }
}
