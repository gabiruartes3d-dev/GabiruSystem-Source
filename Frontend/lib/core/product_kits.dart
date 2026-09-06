import 'calculations.dart';
import 'formatters.dart';

List<Map<String, dynamic>> productKitItems(Map<String, dynamic> kit) {
  final rawItems = kit['items'];
  if (rawItems is! List) return const [];
  return rawItems
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();
}

Map<String, dynamic>? _productById(
  List<Map<String, dynamic>> products,
  Object? id,
) => products
    .where((product) => product['id']?.toString() == id?.toString())
    .firstOrNull;

List<Map<String, dynamic>> resolvedProductKitItems(
  Map<String, dynamic> kit,
  List<Map<String, dynamic>> products,
) => productKitItems(kit).map((item) {
  final product = _productById(products, item['product_id']);
  return {
    ...item,
    'product_name':
        product?['name'] ?? item['product_name'] ?? 'Produto removido',
    'product_sku': product?['sku'] ?? item['product_sku'] ?? '',
    'product_image': product?['image_url'] ?? item['product_image'] ?? '',
    'unit_cost': product == null
        ? asDouble(item['unit_cost'])
        : asDouble(product['total_production_cost']),
    'unit_price': product == null
        ? asDouble(item['unit_price'])
        : asDouble(product['suggested_price']),
    'available': product != null && product['active'] != false,
  };
}).toList();

double productKitCost(
  Map<String, dynamic> kit,
  List<Map<String, dynamic>> products,
) => round2(
  resolvedProductKitItems(kit, products).fold<double>(
    0,
    (total, item) =>
        total + asDouble(item['quantity']) * asDouble(item['unit_cost']),
  ),
);

double productKitSalePrice(
  Map<String, dynamic> kit,
  List<Map<String, dynamic>> products,
) {
  final customPrice = productKitCustomSalePrice(kit);
  return customPrice ?? productKitReferenceValue(kit, products);
}

double productKitReferenceValue(
  Map<String, dynamic> kit,
  List<Map<String, dynamic>> products,
) => round2(
  resolvedProductKitItems(kit, products).fold<double>(
    0,
    (total, item) =>
        total + asDouble(item['quantity']) * asDouble(item['unit_price']),
  ),
);

double? productKitCustomSalePrice(Map<String, dynamic> kit) {
  final value = tryParseLocalizedNumber(kit['custom_sale_price']);
  return value == null || value <= 0 ? null : round2(value);
}

int productKitAvailableQuantity(
  Map<String, dynamic> kit,
  List<Map<String, dynamic>> products,
) {
  final items = resolvedProductKitItems(kit, products);
  if (items.isEmpty || items.any((item) => item['available'] != true)) return 0;
  int? available;
  for (final item in items) {
    final quantity = asDouble(item['quantity']);
    if (quantity <= 0) return 0;
    final product = _productById(products, item['product_id']);
    if (product == null) return 0;
    final possible = _maxInt(
      0,
      (asDouble(product['stock_quantity']) / quantity).floor(),
    );
    available = available == null || possible < available
        ? possible
        : available;
  }
  return available ?? 0;
}

int _maxInt(int first, int second) => first > second ? first : second;

bool productKitIsComplete(
  Map<String, dynamic> kit,
  List<Map<String, dynamic>> products,
) {
  final items = resolvedProductKitItems(kit, products);
  return items.isNotEmpty && items.every((item) => item['available'] == true);
}

Map<String, dynamic> productKitCatalogItem(
  Map<String, dynamic> kit,
  List<Map<String, dynamic>> products,
) {
  final cost = productKitCost(kit, products);
  final salePrice = productKitSalePrice(kit, products);
  final referenceValue = productKitReferenceValue(kit, products);
  final items = resolvedProductKitItems(kit, products);
  return {
    ...kit,
    'items': items,
    'item_type': 'kit',
    'is_kit': true,
    'total_production_cost': cost,
    'reference_products_value': referenceValue,
    'suggested_price': salePrice,
    'custom_sale_price': productKitCustomSalePrice(kit),
    'margin_percent': round2(markupPercentage(cost, salePrice)),
    'stock_quantity': productKitAvailableQuantity(kit, products),
  };
}

List<Map<String, dynamic>> productCatalogWithKits(
  List<Map<String, dynamic>> products,
  List<Map<String, dynamic>> kits,
) => [
  ...products.map(
    (product) => {...product, 'item_type': 'product', 'is_kit': false},
  ),
  ...kits
      .where((kit) => kit['active'] != false)
      .where((kit) => productKitIsComplete(kit, products))
      .map((kit) => productKitCatalogItem(kit, products)),
];

String productCatalogLabel(Map<String, dynamic> item) {
  final name = item['name']?.toString() ?? 'Item';
  return item['is_kit'] == true ? 'Kit · $name' : name;
}

Map<String, dynamic> productCatalogSaleLine(Map<String, dynamic> item) => {
  'product_id': item['id'],
  'product_name': item['is_kit'] == true
      ? 'Kit: ${item['name'] ?? 'Sem nome'}'
      : item['name'],
  'product_sku': item['sku'] ?? '',
  'product_image': item['image_url'] ?? '',
  'item_type': item['is_kit'] == true ? 'kit' : 'product',
  if (item['is_kit'] == true) 'kit_id': item['id'],
  if (item['is_kit'] == true) 'kit_items': productKitItems(item),
  'unit_price': round2(asDouble(item['suggested_price'])),
  'unit_cost': round2(asDouble(item['total_production_cost'])),
};
