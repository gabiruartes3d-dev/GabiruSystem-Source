import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/product_kits.dart';

void main() {
  final products = <Map<String, dynamic>>[
    {
      'id': 'product-1',
      'name': 'Chaveiro',
      'sku': 'CHA-1',
      'total_production_cost': 2.5,
      'suggested_price': 6,
      'stock_quantity': 12,
      'active': true,
    },
    {
      'id': 'product-2',
      'name': 'Suporte',
      'sku': 'SUP-1',
      'total_production_cost': 8,
      'suggested_price': 20,
      'stock_quantity': 5,
      'active': true,
    },
  ];

  final kit = <String, dynamic>{
    'id': 'kit-1',
    'name': 'Kit Escritório',
    'suggested_price': 39.9,
    'active': true,
    'items': [
      {
        'product_id': 'product-1',
        'product_name': 'Nome antigo',
        'quantity': 2,
        'unit_cost': 1,
        'unit_price': 3,
      },
      {
        'product_id': 'product-2',
        'product_name': 'Suporte',
        'quantity': 1,
        'unit_cost': 5,
        'unit_price': 10,
      },
    ],
  };

  test('calcula custo e disponibilidade usando os produtos atuais', () {
    expect(productKitCost(kit, products), 13);
    expect(productKitSalePrice(kit, products), 32);
    expect(productKitReferenceValue(kit, products), 32);
    expect(productKitAvailableQuantity(kit, products), 5);
  });

  test('atualiza os dados de catálogo e identifica o item como kit', () {
    final catalog = productKitCatalogItem(kit, products);

    expect(catalog['is_kit'], isTrue);
    expect(catalog['item_type'], 'kit');
    expect(catalog['total_production_cost'], 13);
    expect(catalog['suggested_price'], 32);
    expect(catalog['reference_products_value'], 32);
    expect(catalog['stock_quantity'], 5);
    expect(productCatalogLabel(catalog), 'Kit · Kit Escritório');
  });

  test('leva a composição do kit para a linha comercial', () {
    final catalog = productKitCatalogItem(kit, products);
    final line = productCatalogSaleLine(catalog);

    expect(line['product_name'], 'Kit: Kit Escritório');
    expect(line['item_type'], 'kit');
    expect(line['kit_id'], 'kit-1');
    expect(line['kit_items'], hasLength(2));
    expect(line['unit_cost'], 13);
    expect(line['unit_price'], 32);
  });

  test('soma custo e venda individuais para formar o valor do kit', () {
    final exampleProducts = <Map<String, dynamic>>[
      {
        'id': 'produto-1',
        'total_production_cost': 2,
        'suggested_price': 4,
        'active': true,
      },
      {
        'id': 'produto-2',
        'total_production_cost': 3,
        'suggested_price': 5,
        'active': true,
      },
    ];
    final exampleKit = <String, dynamic>{
      'items': [
        {'product_id': 'produto-1', 'quantity': 1},
        {'product_id': 'produto-2', 'quantity': 1},
      ],
    };

    expect(productKitCost(exampleKit, exampleProducts), 5);
    expect(productKitSalePrice(exampleKit, exampleProducts), 9);
  });

  test('não oferece kit incompleto nos seletores comerciais', () {
    final incomplete = {
      ...kit,
      'id': 'kit-2',
      'items': [
        {'product_id': 'produto-excluido', 'quantity': 1},
      ],
    };

    final catalog = productCatalogWithKits(products, [kit, incomplete]);

    expect(catalog.where((item) => item['is_kit'] == true), hasLength(1));
    expect(productKitIsComplete(incomplete, products), isFalse);
  });
}
