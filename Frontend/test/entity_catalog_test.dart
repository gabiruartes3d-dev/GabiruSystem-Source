import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/formatters.dart';
import 'package:gabiru_app/models/entity_catalog.dart';

void main() {
  test('catálogo contém os módulos principais sem entidades duplicadas', () {
    final entities = EntityCatalog.all.map((config) => config.entity).toList();
    expect(
      entities,
      containsAll([
        'Client',
        'Product',
        'Order',
        'CustomerOrder',
        'FinancialEntry',
        'AuditLog',
      ]),
    );
    expect(entities.toSet().length, entities.length);
  });

  test('formatação monetária usa moeda brasileira', () {
    expect(formatMoney(1234.5), contains('R\$'));
  });

  test('financeiro aceita fiado e vínculo com cliente devedor', () {
    final fields = {
      for (final field in EntityCatalog.financial.fields) field.key: field,
    };
    expect(fields['payment_method']?.options['fiado'], 'Fiado');
    expect(fields, contains('client_id'));
    expect(fields, contains('client_name'));
    expect(fields, contains('client_phone'));
  });
}
