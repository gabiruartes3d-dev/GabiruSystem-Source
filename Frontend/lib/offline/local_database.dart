import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DataMode { onlineSync, localOnly }

enum DataMergeStrategy { keepLocal, keepServer, duplicateLocal }

class DataImportPreview {
  const DataImportPreview({
    required this.total,
    required this.newRecords,
    required this.duplicates,
    required this.conflicts,
    required this.entities,
  });

  final int total;
  final int newRecords;
  final int duplicates;
  final int conflicts;
  final Map<String, int> entities;

  bool get isEmpty => total == 0;
}

class DataMigrationResult {
  const DataMigrationResult({
    required this.imported,
    required this.duplicates,
    required this.conflicts,
  });

  final int imported;
  final int duplicates;
  final int conflicts;
}

enum SyncPhase { idle, offline, syncing, conflict, error }

class SyncSnapshot {
  const SyncSnapshot({
    this.phase = SyncPhase.idle,
    this.pending = 0,
    this.conflicts = 0,
    this.lastSync,
    this.message,
  });

  final SyncPhase phase;
  final int pending;
  final int conflicts;
  final DateTime? lastSync;
  final String? message;

  SyncSnapshot copyWith({
    SyncPhase? phase,
    int? pending,
    int? conflicts,
    DateTime? lastSync,
    String? message,
    bool clearMessage = false,
  }) => SyncSnapshot(
    phase: phase ?? this.phase,
    pending: pending ?? this.pending,
    conflicts: conflicts ?? this.conflicts,
    lastSync: lastSync ?? this.lastSync,
    message: clearMessage ? null : message ?? this.message,
  );
}

class LocalDatabase {
  static const _keyName = 'gabiru_hive_encryption_key_v1';
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(migrateWithBackup: true),
  );

  late Box<String> _entities;
  late Box<String> _operations;
  late Box<String> _metadata;
  String _scope = 'anonymous';
  DataMode _mode = DataMode.onlineSync;

  String get namespace => '${_mode.name}|$_scope';

  Future<void> initialize() async {
    try {
      await Hive.initFlutter('gabiru_offline_v1');
    } catch (_) {
      // O runner de testes não registra path_provider. O caminho relativo é
      // usado somente nesse ambiente e mantém os testes determinísticos.
      Hive.init('gabiru_offline_test');
    }
    final key = await _encryptionKey();
    final cipher = HiveAesCipher(key);
    _entities = await Hive.openBox<String>(
      'entities_v1',
      encryptionCipher: cipher,
    );
    _operations = await Hive.openBox<String>(
      'sync_operations_v1',
      encryptionCipher: cipher,
    );
    _metadata = await Hive.openBox<String>(
      'metadata_v1',
      encryptionCipher: cipher,
    );
  }

  void configure({required String scope, required DataMode mode}) {
    _scope = scope.trim().isEmpty ? 'anonymous' : scope.trim();
    _mode = mode;
  }

  String _entityPrefix(String entity) => '$namespace|$entity|';
  String _entityKey(String entity, String id) => '${_entityPrefix(entity)}$id';
  String _operationPrefix() => '$namespace|';
  String _metaKey(String key) => '$namespace|$key';

  List<Map<String, dynamic>> list(String entity) {
    final prefix = _entityPrefix(entity);
    final result = <Map<String, dynamic>>[];
    for (final key in _entities.keys.whereType<String>()) {
      if (!key.startsWith(prefix)) continue;
      final decoded = _decodeMap(_entities.get(key));
      if (decoded != null && decoded['_deleted'] != true) result.add(decoded);
    }
    return result;
  }

  Map<String, dynamic>? get(String entity, String id) =>
      _decodeMap(_entities.get(_entityKey(entity, id)));

  Future<void> put(String entity, Map<String, dynamic> value) async {
    final id = value['id']?.toString();
    if (id == null || id.isEmpty) return;
    await _entities.put(_entityKey(entity, id), jsonEncode(value));
  }

  Future<void> replaceAll(
    String entity,
    Iterable<Map<String, dynamic>> values,
  ) async {
    final prefix = _entityPrefix(entity);
    final keys = _entities.keys
        .whereType<String>()
        .where((key) => key.startsWith(prefix))
        .toList();
    if (keys.isNotEmpty) await _entities.deleteAll(keys);
    final records = <String, String>{
      for (final value in values)
        if ((value['id']?.toString() ?? '').isNotEmpty)
          _entityKey(entity, value['id'].toString()): jsonEncode(value),
    };
    if (records.isNotEmpty) await _entities.putAll(records);
  }

  Future<void> remove(String entity, String id) =>
      _entities.delete(_entityKey(entity, id));

  Future<void> clearScope(String scope) async {
    final normalizedScope = scope.trim().isEmpty ? 'anonymous' : scope.trim();
    for (final mode in DataMode.values) {
      final prefix = '${mode.name}|$normalizedScope|';
      final entityKeys = _entities.keys
          .whereType<String>()
          .where((key) => key.startsWith(prefix))
          .toList();
      final operationKeys = _operations.keys
          .whereType<String>()
          .where((key) => key.startsWith(prefix))
          .toList();
      final metadataKeys = _metadata.keys
          .whereType<String>()
          .where((key) => key.startsWith(prefix))
          .toList();
      if (entityKeys.isNotEmpty) await _entities.deleteAll(entityKeys);
      if (operationKeys.isNotEmpty) {
        await _operations.deleteAll(operationKeys);
      }
      if (metadataKeys.isNotEmpty) await _metadata.deleteAll(metadataKeys);
    }
  }

  Future<void> enqueue(Map<String, dynamic> operation) async {
    final id = operation['operation_id']?.toString() ?? randomLocalId();
    operation['operation_id'] = id;
    await _operations.put('${_operationPrefix()}$id', jsonEncode(operation));
  }

  List<Map<String, dynamic>> operations() {
    final prefix = _operationPrefix();
    final result = <Map<String, dynamic>>[];
    for (final key in _operations.keys.whereType<String>()) {
      if (!key.startsWith(prefix)) continue;
      final decoded = _decodeMap(_operations.get(key));
      if (decoded != null) result.add(decoded);
    }
    result.sort(
      (a, b) => (a['created_at']?.toString() ?? '').compareTo(
        b['created_at']?.toString() ?? '',
      ),
    );
    return result;
  }

  Future<void> updateOperation(Map<String, dynamic> operation) =>
      _operations.put(
        '${_operationPrefix()}${operation['operation_id']}',
        jsonEncode(operation),
      );

  Future<void> removeOperation(String id) =>
      _operations.delete('${_operationPrefix()}$id');

  int get pendingCount =>
      operations().where((item) => item['status'] != 'conflict').length;
  int get conflictCount =>
      operations().where((item) => item['status'] == 'conflict').length;

  Future<void> setMetadata(String key, Object? value) =>
      _metadata.put(_metaKey(key), jsonEncode(value));

  dynamic metadata(String key) {
    final raw = _metadata.get(_metaKey(key));
    if (raw == null) return null;
    try {
      return jsonDecode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> exportNamespace() async {
    final entityPrefix = '$namespace|';
    return {
      'format': 'gabiru-local-backup',
      'version': 1,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'namespace': namespace,
      'entities': {
        for (final key in _entities.keys.whereType<String>())
          if (key.startsWith(entityPrefix))
            key.substring(entityPrefix.length): jsonDecode(_entities.get(key)!),
      },
      'metadata': {
        for (final key in _metadata.keys.whereType<String>())
          if (key.startsWith(entityPrefix))
            if (!key.endsWith('|automatic_backup'))
              key.substring(entityPrefix.length): jsonDecode(
                _metadata.get(key)!,
              ),
      },
    };
  }

  DataImportPreview previewImportNamespace(Map<String, dynamic> backup) {
    _validateBackup(backup);
    final entities = Map<String, dynamic>.from(
      backup['entities'] as Map? ?? {},
    );
    var newRecords = 0;
    var duplicates = 0;
    var conflicts = 0;
    final entityCounts = <String, int>{};
    for (final entry in entities.entries) {
      final separator = entry.key.indexOf('|');
      if (separator <= 0) continue;
      final entity = entry.key.substring(0, separator);
      final id = entry.key.substring(separator + 1);
      entityCounts[entity] = (entityCounts[entity] ?? 0) + 1;
      final incoming = entry.value is Map
          ? Map<String, dynamic>.from(entry.value as Map)
          : <String, dynamic>{};
      final current = get(entity, id);
      if (current == null) {
        newRecords++;
      } else if (_equivalent(current, incoming)) {
        duplicates++;
      } else {
        conflicts++;
      }
    }
    return DataImportPreview(
      total: newRecords + duplicates + conflicts,
      newRecords: newRecords,
      duplicates: duplicates,
      conflicts: conflicts,
      entities: entityCounts,
    );
  }

  Future<int> importNamespace(
    Map<String, dynamic> backup, {
    DataMergeStrategy strategy = DataMergeStrategy.keepLocal,
  }) async {
    _validateBackup(backup);
    if (backup['format'] != 'gabiru-local-backup' || backup['version'] != 1) {
      throw const FormatException(
        'O arquivo não é um backup Gabiru compatível.',
      );
    }
    final entities = Map<String, dynamic>.from(
      backup['entities'] as Map? ?? {},
    );
    var imported = 0;
    for (final entry in entities.entries) {
      final separator = entry.key.indexOf('|');
      if (separator <= 0) continue;
      final entity = entry.key.substring(0, separator);
      var id = entry.key.substring(separator + 1);
      final incoming = entry.value is Map
          ? Map<String, dynamic>.from(entry.value as Map)
          : <String, dynamic>{};
      final current = get(entity, id);
      if (current != null && _equivalent(current, incoming)) continue;
      if (current != null && strategy == DataMergeStrategy.keepServer) {
        continue;
      }
      if (current != null && strategy == DataMergeStrategy.duplicateLocal) {
        id = randomLocalId();
        incoming['id'] = id;
      }
      incoming['id'] = id;
      incoming['_pending_sync'] = _mode == DataMode.onlineSync;
      await put(entity, incoming);
      if (_mode == DataMode.onlineSync) {
        await enqueue({
          'operation_id': randomLocalId(),
          'operation':
              current == null || strategy == DataMergeStrategy.duplicateLocal
              ? 'create'
              : 'update',
          'entity': entity,
          'record_id': id,
          'values': incoming,
          'client_mutation_id': randomLocalId(),
          if (current?['version'] != null) 'base_version': current!['version'],
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'attempts': 0,
          'status': 'pending',
        });
      }
      imported++;
    }
    final metadata = Map<String, dynamic>.from(
      backup['metadata'] as Map? ?? {},
    );
    for (final entry in metadata.entries) {
      await _metadata.put('$namespace|${entry.key}', jsonEncode(entry.value));
    }
    return imported;
  }

  DataImportPreview previewLocalOnlyMigration() {
    final source = '${DataMode.localOnly.name}|$_scope|';
    final backup = _backupFromPrefix(source);
    final previous = _mode;
    _mode = DataMode.onlineSync;
    try {
      return previewImportNamespace(backup);
    } finally {
      _mode = previous;
    }
  }

  Future<DataMigrationResult> migrateLocalOnlyToOnline(
    DataMergeStrategy strategy,
  ) async {
    final source = '${DataMode.localOnly.name}|$_scope|';
    final backup = _backupFromPrefix(source);
    final preview = previewLocalOnlyMigration();
    await createAutomaticSnapshot();
    final previous = _mode;
    _mode = DataMode.onlineSync;
    try {
      final imported = await importNamespace(backup, strategy: strategy);
      return DataMigrationResult(
        imported: imported,
        duplicates: preview.duplicates,
        conflicts: preview.conflicts,
      );
    } finally {
      _mode = previous;
    }
  }

  Future<void> createAutomaticSnapshot() async {
    final backup = await exportNamespace();
    await _metadata.put(
      _metaKey('automatic_backup'),
      jsonEncode({
        'label': 'Antes de migração crítica',
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'backup': backup,
      }),
    );
  }

  Map<String, dynamic>? automaticSnapshot() =>
      _decodeMap(_metadata.get(_metaKey('automatic_backup')));

  Map<String, dynamic> _backupFromPrefix(String prefix) => {
    'format': 'gabiru-local-backup',
    'version': 1,
    'created_at': DateTime.now().toUtc().toIso8601String(),
    'namespace': prefix.substring(0, prefix.length - 1),
    'entities': {
      for (final key in _entities.keys.whereType<String>())
        if (key.startsWith(prefix))
          key.substring(prefix.length): jsonDecode(_entities.get(key)!),
    },
    'metadata': <String, dynamic>{},
  };

  void _validateBackup(Map<String, dynamic> backup) {
    if (backup['format'] != 'gabiru-local-backup' || backup['version'] != 1) {
      throw const FormatException(
        'O arquivo não é um backup Gabiru compatível.',
      );
    }
  }

  bool _equivalent(Map<String, dynamic> left, Map<String, dynamic> right) =>
      jsonEncode(_normalized(left)) == jsonEncode(_normalized(right));

  dynamic _normalized(dynamic value) {
    if (value is Map) {
      const ignored = {
        '_pending_sync',
        '_client_mutation_id',
        'created_date',
        'updated_date',
        'version',
      };
      final keys =
          value.keys
              .map((key) => key.toString())
              .where((key) => !ignored.contains(key))
              .toList()
            ..sort();
      return {for (final key in keys) key: _normalized(value[key])};
    }
    if (value is List) return value.map(_normalized).toList();
    return value;
  }

  Future<int> copyOnlineDataToLocalOnly() async {
    final source = '${DataMode.onlineSync.name}|$_scope|';
    final destination = '${DataMode.localOnly.name}|$_scope|';
    var count = 0;
    for (final key in _entities.keys.whereType<String>().toList()) {
      if (!key.startsWith(source)) continue;
      await _entities.put(
        '$destination${key.substring(source.length)}',
        _entities.get(key)!,
      );
      count++;
    }
    return count;
  }

  static String randomLocalId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<List<int>> _encryptionKey() async {
    final preferences = await SharedPreferences.getInstance();
    String? encoded;
    if (!kIsWeb) {
      try {
        encoded = await _secureStorage.read(key: _keyName);
      } catch (_) {
        encoded = preferences.getString(_keyName);
      }
    } else {
      encoded = preferences.getString(_keyName);
    }
    if (encoded?.isNotEmpty == true) return base64Decode(encoded!);
    final key = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    encoded = base64Encode(key);
    if (!kIsWeb) {
      try {
        await _secureStorage.write(key: _keyName, value: encoded);
      } catch (_) {
        await preferences.setString(_keyName, encoded);
      }
    } else {
      await preferences.setString(_keyName, encoded);
    }
    return key;
  }

  Map<String, dynamic>? _decodeMap(String? raw) {
    if (raw == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return null;
    }
  }
}
