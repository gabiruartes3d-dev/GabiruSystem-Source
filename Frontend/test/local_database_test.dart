import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/offline/local_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('dados e fila offline persistem e modos permanecem separados', () async {
    SharedPreferences.setMockInitialValues({});
    final scope = 'test-${DateTime.now().microsecondsSinceEpoch}';
    final first = LocalDatabase();
    await first.initialize();
    first.configure(scope: scope, mode: DataMode.onlineSync);
    await first.put('Client', {
      'id': 'client-1',
      'name': 'José da Silva',
      'phone': '73991234567',
    });
    await first.enqueue({
      'operation_id': 'operation-1',
      'operation': 'create',
      'entity': 'Client',
      'record_id': 'client-1',
      'status': 'pending',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });

    final reopened = LocalDatabase();
    await reopened.initialize();
    reopened.configure(scope: scope, mode: DataMode.onlineSync);
    expect(reopened.list('Client').single['name'], 'José da Silva');
    expect(reopened.pendingCount, 1);

    reopened.configure(scope: scope, mode: DataMode.localOnly);
    expect(reopened.list('Client'), isEmpty);
    expect(reopened.pendingCount, 0);
  });

  test('prévia e migração local para nuvem deduplicam e enfileiram', () async {
    SharedPreferences.setMockInitialValues({});
    final scope = 'migration-${DateTime.now().microsecondsSinceEpoch}';
    final database = LocalDatabase();
    await database.initialize();
    database.configure(scope: scope, mode: DataMode.onlineSync);
    await database.put('Client', {'id': 'same', 'name': 'Mesmo'});
    await database.put('Client', {'id': 'conflict', 'name': 'Servidor'});
    database.configure(scope: scope, mode: DataMode.localOnly);
    await database.put('Client', {'id': 'same', 'name': 'Mesmo'});
    await database.put('Client', {'id': 'conflict', 'name': 'Aparelho'});
    await database.put('Client', {'id': 'new', 'name': 'Novo'});

    final preview = database.previewLocalOnlyMigration();
    expect(preview.total, 3);
    expect(preview.newRecords, 1);
    expect(preview.duplicates, 1);
    expect(preview.conflicts, 1);

    final result = await database.migrateLocalOnlyToOnline(
      DataMergeStrategy.keepLocal,
    );
    expect(result.imported, 2);
    expect(database.automaticSnapshot(), isNotNull);
    database.configure(scope: scope, mode: DataMode.onlineSync);
    expect(database.get('Client', 'conflict')?['name'], 'Aparelho');
    expect(database.pendingCount, 2);
  });

  test('formatação limpa dados, fila e metadados nos dois modos', () async {
    SharedPreferences.setMockInitialValues({});
    final scope = 'reset-${DateTime.now().microsecondsSinceEpoch}';
    final database = LocalDatabase();
    await database.initialize();

    for (final mode in DataMode.values) {
      database.configure(scope: scope, mode: mode);
      await database.put('Product', {
        'id': 'product-${mode.name}',
        'name': 'Produto temporário',
      });
      await database.enqueue({
        'operation_id': 'operation-${mode.name}',
        'operation': 'create',
        'entity': 'Product',
        'record_id': 'product-${mode.name}',
        'status': 'pending',
      });
      await database.setMetadata('last_sync', DateTime.now().toIso8601String());
    }

    await database.clearScope(scope);

    for (final mode in DataMode.values) {
      database.configure(scope: scope, mode: mode);
      expect(database.list('Product'), isEmpty);
      expect(database.pendingCount, 0);
      expect(database.metadata('last_sync'), isNull);
    }
  });
}
