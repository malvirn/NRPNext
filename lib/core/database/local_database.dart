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
    final path = p.join(directory.path, 'bizflo_local.db');
    _database = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, version) => _createBaseTables(db),
        onUpgrade: (db, oldVersion, newVersion) async {
          await _createOfflineTables(db);
          await _ensureColumn(db, 'cached_organisations', 'user_id', 'TEXT');
          await _ensureColumn(db, 'cached_permissions', 'user_id', 'TEXT');
          await _ensureColumn(db, 'local_outbox', 'user_id', 'TEXT');
          await _ensureColumn(db, 'local_records', 'user_id', 'TEXT');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS cached_organisations_v4 (
              id TEXT NOT NULL, user_id TEXT NOT NULL, name TEXT NOT NULL,
              currency_code TEXT, last_synced_at TEXT, PRIMARY KEY(id,user_id)
            )
          ''');
          await db.execute('''
            INSERT OR REPLACE INTO cached_organisations_v4
              (id,user_id,name,currency_code,last_synced_at)
            SELECT id,user_id,name,currency_code,last_synced_at
            FROM cached_organisations WHERE user_id IS NOT NULL
          ''');
          await db.execute('DROP TABLE cached_organisations');
          await db.execute('ALTER TABLE cached_organisations_v4 RENAME TO cached_organisations');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS cached_permissions_v4 (
              organisation_id TEXT NOT NULL, user_id TEXT NOT NULL,
              permissions_json TEXT NOT NULL, last_synced_at TEXT NOT NULL,
              PRIMARY KEY(organisation_id,user_id)
            )
          ''');
          await db.execute('''
            INSERT OR REPLACE INTO cached_permissions_v4
              (organisation_id,user_id,permissions_json,last_synced_at)
            SELECT organisation_id,user_id,permissions_json,last_synced_at
            FROM cached_permissions WHERE user_id IS NOT NULL
          ''');
          await db.execute('DROP TABLE cached_permissions');
          await db.execute('ALTER TABLE cached_permissions_v4 RENAME TO cached_permissions');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS local_records_v4 (
              organisation_id TEXT NOT NULL,
              user_id TEXT NOT NULL,
              entity_type TEXT NOT NULL,
              entity_id TEXT NOT NULL,
              payload TEXT NOT NULL,
              sync_status TEXT NOT NULL DEFAULT 'pending',
              updated_at TEXT NOT NULL,
              PRIMARY KEY (organisation_id, user_id, entity_type, entity_id)
            )
          ''');
          await db.execute('''
            INSERT OR REPLACE INTO local_records_v4
              (organisation_id,user_id,entity_type,entity_id,payload,sync_status,updated_at)
            SELECT r.organisation_id, COALESCE(r.user_id,c.user_id), r.entity_type,
                   r.entity_id,r.payload,r.sync_status,r.updated_at
            FROM local_records r
            LEFT JOIN cached_organisations c ON c.id=r.organisation_id
            WHERE COALESCE(r.user_id,c.user_id) IS NOT NULL
          ''');
          await db.execute('DROP TABLE local_records');
          await db.execute('ALTER TABLE local_records_v4 RENAME TO local_records');
          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_local_records_type
            ON local_records(organisation_id,user_id,entity_type,updated_at)
          ''');
          await db.execute('''
            CREATE INDEX IF NOT EXISTS idx_local_outbox_user_status
            ON local_outbox(user_id,status,created_at)
          ''');
        },
      ),
    );
  }

  Future<void> _ensureColumn(
    DatabaseExecutor db,
    String table,
    String column,
    String type,
  ) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (columns.any((row) => row['name'] == column)) return;
    await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
  }

  Future<void> _createBaseTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE local_outbox (
        id TEXT PRIMARY KEY,
        user_id TEXT,
        organisation_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        base_version INTEGER,
        payload TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        attempts INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        last_error TEXT
      )
    ''');
    await db.execute('CREATE INDEX idx_local_outbox_status ON local_outbox(status,created_at)');
    await db.execute('''
      CREATE TABLE local_metadata (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE cached_organisations (
        id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        currency_code TEXT,
        last_synced_at TEXT,
        PRIMARY KEY(id,user_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE cached_permissions (
        organisation_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        permissions_json TEXT NOT NULL,
        last_synced_at TEXT NOT NULL,
        PRIMARY KEY(organisation_id,user_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE local_records (
        organisation_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        payload TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        updated_at TEXT NOT NULL,
        PRIMARY KEY(organisation_id,user_id,entity_type,entity_id)
      )
    ''');
    await db.execute('CREATE INDEX idx_local_records_type ON local_records(organisation_id,user_id,entity_type,updated_at)');
    await db.execute('CREATE INDEX idx_local_outbox_user_status ON local_outbox(user_id,status,created_at)');
  }

  Future<void> _createOfflineTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cached_organisations (
        id TEXT PRIMARY KEY, user_id TEXT, name TEXT NOT NULL,
        currency_code TEXT, last_synced_at TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cached_permissions (
        organisation_id TEXT NOT NULL, user_id TEXT,
        permissions_json TEXT NOT NULL, last_synced_at TEXT NOT NULL,
        PRIMARY KEY(organisation_id,user_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_records (
        organisation_id TEXT NOT NULL, user_id TEXT, entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL, payload TEXT NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending', updated_at TEXT NOT NULL,
        PRIMARY KEY(organisation_id,entity_type,entity_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_outbox (
        id TEXT PRIMARY KEY, user_id TEXT, organisation_id TEXT NOT NULL,
        entity_type TEXT NOT NULL, entity_id TEXT NOT NULL, operation TEXT NOT NULL,
        base_version INTEGER, payload TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending', attempts INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL, last_error TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_metadata (
        key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at TEXT NOT NULL
      )
    ''');
  }
}
