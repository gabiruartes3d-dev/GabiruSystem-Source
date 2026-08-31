import 'calculations.dart';
import 'formatters.dart';

class SaleFinancials {
  const SaleFinancials({
    required this.quantity,
    required this.subtotal,
    required this.discount,
    required this.revenue,
    required this.cost,
  });

  final double quantity;
  final double subtotal;
  final double discount;
  final double revenue;
  final double cost;

  double get profit => round2(revenue - cost);
  double get marginPercent => revenue <= 0 ? 0 : round2(profit / revenue * 100);
}

List<Map<String, dynamic>> saleItems(Map<String, dynamic> sale) {
  final rawItems = sale['items'];
  if (rawItems is List && rawItems.whereType<Map>().isNotEmpty) {
    return rawItems
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }
  if ((sale['product_id']?.toString().isNotEmpty ?? false) ||
      (sale['product_name']?.toString().isNotEmpty ?? false)) {
    return [
      {
        'product_id': sale['product_id'],
        'product_name': sale['product_name'],
        'product_image': sale['product_image'],
        'quantity': sale['quantity'] ?? 1,
        'unit_price': sale['unit_price'] ?? sale['total_price'] ?? 0,
        'unit_cost': sale['unit_cost'] ?? sale['total_cost'] ?? 0,
        'total_price': sale['total_price'],
        'total_cost': sale['total_cost'],
      },
    ];
  }
  return const [];
}

SaleFinancials saleFinancials(Map<String, dynamic> sale) {
  final rawItems = sale['items'];
  if (rawItems is List && rawItems.whereType<Map>().isNotEmpty) {
    var quantity = 0.0;
    var subtotal = 0.0;
    var cost = 0.0;
    for (final raw in rawItems.whereType<Map>()) {
      final item = Map<String, dynamic>.from(raw);
      final itemQuantity = asDouble(item['quantity']).clamp(0, double.infinity);
      final unitPrice = asDouble(item['unit_price']);
      final unitCost = asDouble(item['unit_cost']);
      quantity += itemQuantity;
      subtotal += _numberOr(
        item,
        'total_price',
        fallback: unitPrice * itemQuantity,
      );
      cost += _numberOr(item, 'total_cost', fallback: unitCost * itemQuantity);
    }
    subtotal = round2(subtotal);
    cost = round2(cost);
    final computedDiscount = _discountFor(sale, subtotal);
    final revenue = _numberOr(
      sale,
      'total_price',
      fallback: subtotal - computedDiscount,
    );
    return SaleFinancials(
      quantity: round2(quantity),
      subtotal: subtotal,
      discount: round2((subtotal - revenue).clamp(0, double.infinity)),
      revenue: round2(revenue),
      cost: cost,
    );
  }

  final quantity = asDouble(sale['quantity']).clamp(0, double.infinity);
  final subtotal = _numberOr(
    sale,
    'subtotal',
    fallback: asDouble(sale['unit_price']) * quantity,
  );
  final computedDiscount = _discountFor(sale, subtotal);
  final revenue = _numberOr(
    sale,
    'total_price',
    fallback: subtotal - computedDiscount,
  );
  final cost = _numberOr(
    sale,
    'total_cost',
    fallback: asDouble(sale['unit_cost']) * quantity,
  );
  return SaleFinancials(
    quantity: round2(quantity),
    subtotal: round2(subtotal),
    discount: round2((subtotal - revenue).clamp(0, double.infinity)),
    revenue: round2(revenue),
    cost: round2(cost),
  );
}

double _discountFor(Map<String, dynamic> sale, double subtotal) {
  if (sale.containsKey('discount_amount')) {
    return asDouble(sale['discount_amount']).clamp(0, subtotal);
  }
  final value = asDouble(sale['discount_value']);
  if (sale['discount_type'] == 'percent') {
    return (subtotal * value / 100).clamp(0, subtotal);
  }
  return value.clamp(0, subtotal);
}

double _numberOr(
  Map<dynamic, dynamic> values,
  String key, {
  required double fallback,
}) {
  if (!values.containsKey(key) || values[key] == null) return fallback;
  return tryParseLocalizedNumber(values[key]) ?? fallback;
}

class SalesTotals {
  const SalesTotals({
    required this.sales,
    required this.quantity,
    required this.revenue,
    required this.cost,
  });

  final int sales;
  final double quantity;
  final double revenue;
  final double cost;

  double get profit => round2(revenue - cost);
  double get ticket => sales == 0 ? 0 : round2(revenue / sales);
  double get marginPercent => revenue <= 0 ? 0 : round2(profit / revenue * 100);
}

SalesTotals calculateSalesTotals(Iterable<Map<String, dynamic>> sales) {
  var count = 0;
  var quantity = 0.0;
  var revenue = 0.0;
  var cost = 0.0;
  for (final sale in sales) {
    final financials = saleFinancials(sale);
    count++;
    quantity += financials.quantity;
    revenue += financials.revenue;
    cost += financials.cost;
  }
  return SalesTotals(
    sales: count,
    quantity: round2(quantity),
    revenue: round2(revenue),
    cost: round2(cost),
  );
}
