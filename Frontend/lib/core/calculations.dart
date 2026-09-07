import 'formatters.dart';

const defaultCompanyHourlyRate = 50.0;

double round2(num value) => ((value.toDouble() + 1e-9) * 100).round() / 100;

double companyHourlyRate(Map<String, dynamic>? company) {
  final rawValue = company?['hourly_rate'];
  final parsed = tryParseLocalizedNumber(rawValue);
  if (parsed == null) return defaultCompanyHourlyRate;
  return parsed.clamp(0, double.infinity).toDouble();
}

double laborCostForMinutes({
  required double minutes,
  required Map<String, dynamic>? company,
}) =>
    round2(minutes.clamp(0, double.infinity) / 60 * companyHourlyRate(company));

Map<String, dynamic> repriceProductForHourlyRate(
  Map<String, dynamic> product,
  double hourlyRate,
) {
  final company = <String, dynamic>{'hourly_rate': hourlyRate};
  final unitMinutes = [
    'prep_time_min',
    'post_time_min',
    'assembly_time_min',
    'packaging_time_min',
  ].fold<double>(0, (sum, key) => sum + asDouble(product[key]));
  final productionMode = product['production_time_mode']?.toString() ?? 'unit';
  final pieces = asDouble(product['batch_quantity']).clamp(1, 100000);
  final batchMinutes = productionMode == 'batch'
      ? [
          'batch_prep_time_min',
          'batch_post_time_min',
          'batch_assembly_time_min',
          'batch_packaging_time_min',
        ].fold<double>(0, (sum, key) => sum + asDouble(product[key]))
      : unitMinutes;
  final unitLabor = laborCostForMinutes(minutes: unitMinutes, company: company);
  final tableLabor = productionMode == 'batch'
      ? laborCostForMinutes(
          minutes: batchMinutes > 0 ? batchMinutes : unitMinutes * pieces,
          company: company,
        )
      : unitLabor;
  final oldUnitLabor = asDouble(product['total_labor_cost']);
  final oldTableLabor = asDouble(product['batch_total_labor_cost']);
  final storedUnitTotal = asDouble(product['total_production_cost']);
  final storedTableTotal = asDouble(product['batch_total_production_cost']);
  final storedUnitBase = (storedUnitTotal - oldUnitLabor).clamp(
    0,
    double.infinity,
  );
  final calculatedUnitBase = _nonLaborUnitCost(product);
  final unitBaseCost = storedUnitBase > calculatedUnitBase
      ? storedUnitBase
      : calculatedUnitBase;
  final tableBaseCost = productionMode == 'batch'
      ? (storedTableTotal > 0
            ? (storedTableTotal - oldTableLabor).clamp(0, double.infinity)
            : unitBaseCost * pieces)
      : unitBaseCost;
  final unitTotal = round2(unitBaseCost + unitLabor);
  final tableTotal = round2(tableBaseCost + tableLabor);
  final margin = asDouble(product['margin_percent']);
  final suggestedPrice = unitTotal > 0
      ? salePriceFromMarkup(unitTotal, margin)
      : asDouble(product['suggested_price']);
  final tableSuggestedPrice = tableTotal > 0
      ? salePriceFromMarkup(tableTotal, margin)
      : asDouble(product['batch_suggested_price']);
  return {
    'total_labor_cost': unitLabor,
    'batch_total_labor_cost': tableLabor,
    'total_production_cost': unitTotal,
    'batch_total_production_cost': tableTotal,
    'suggested_price': suggestedPrice,
    'batch_suggested_price': tableSuggestedPrice,
  };
}

double _nonLaborUnitCost(Map<String, dynamic> product) {
  final savedMaterial = asDouble(product['total_material_cost']);
  final materials = product['materials'] is List
      ? (product['materials'] as List).whereType<Map>().fold<double>(
          0,
          (sum, item) => sum + asDouble(item['total_cost']),
        )
      : 0.0;
  final savedOther = asDouble(product['other_costs']);
  final listedOther = product['other_costs_list'] is List
      ? (product['other_costs_list'] as List).whereType<Map>().fold<double>(
          0,
          (sum, item) => sum + asDouble(item['value']),
        )
      : 0.0;
  return [
    savedMaterial > 0 ? savedMaterial : materials,
    asDouble(product['total_energy_cost']),
    asDouble(product['total_depreciation_cost']),
    asDouble(product['total_operational_cost']),
    asDouble(product['total_dev_cost']),
    savedOther > 0 ? savedOther : listedOther,
  ].fold<double>(0, (sum, value) => sum + value);
}

double salePriceFromMarkup(double totalCost, double percentage) =>
    round2(totalCost * (1 + percentage / 100));

double markupPercentage(double totalCost, double salePrice) =>
    totalCost <= 0 ? 0 : round2(((salePrice - totalCost) / totalCost) * 100);

double valuePerProducedPiece({
  required double totalValue,
  required String productionMode,
  required double piecesPerTable,
}) {
  if (productionMode != 'batch') return totalValue;
  final quantity = piecesPerTable <= 0 ? 1 : piecesPerTable;
  return totalValue / quantity;
}

double valuePerProductionTable({
  required double unitValue,
  required String productionMode,
  required double piecesPerTable,
}) {
  if (productionMode != 'batch') return unitValue;
  final quantity = piecesPerTable <= 0 ? 1 : piecesPerTable;
  return unitValue * quantity;
}

({int hours, int minutes}) splitSavedPrintDuration({
  Object? totalMinutes,
  Object? totalHours,
}) {
  final savedMinutes = tryParseLocalizedNumber(totalMinutes);
  final savedHours = asDouble(totalHours);
  final durationInMinutes =
      savedMinutes != null && (savedMinutes > 0 || savedHours <= 0)
      ? savedMinutes.round()
      : (savedHours * 60).round();
  return (
    hours: durationInMinutes ~/ 60,
    minutes: durationInMinutes.remainder(60),
  );
}

String productMaterialUnit(String supplyUnit) => switch (supplyUnit) {
  'kg' => 'g',
  'L' => 'ml',
  _ => supplyUnit,
};

double productMaterialCost({
  required double quantity,
  required String supplyUnit,
  required double costPerUnit,
}) => round2(
  supplyUnit == 'kg' || supplyUnit == 'L'
      ? quantity / 1000 * costPerUnit
      : quantity * costPerUnit,
);

class MarketplaceFeeCalculation {
  const MarketplaceFeeCalculation({
    required this.percentage,
    required this.fixedValue,
    required this.feeAmount,
    required this.finalPrice,
  });

  final double percentage;
  final double fixedValue;
  final double feeAmount;
  final double finalPrice;
}

/// Nome exibido da taxa. A identificação da taxa é o próprio marketplace;
/// não obrigamos o usuário a manter um segundo nome para a mesma informação.
String marketplaceFeeLabel(Map<String, dynamic>? fee) {
  final marketplace = fee?['marketplace']?.toString().trim() ?? '';
  return marketplace.isEmpty ? 'Taxa de marketplace' : marketplace;
}

MarketplaceFeeCalculation calculateMarketplaceFee(
  Map<String, dynamic>? fee,
  double price,
) {
  if (fee == null) {
    return MarketplaceFeeCalculation(
      percentage: 0,
      fixedValue: 0,
      feeAmount: 0,
      finalPrice: round2(price),
    );
  }

  var percentage = asDouble(fee['percentage']);
  var fixedValue = asDouble(fee['fixed_value']);
  final tiers = fee['fee_tiers'];
  if (tiers is List) {
    for (final raw in tiers) {
      if (raw is! Map) continue;
      final min = raw['min_value'] == null ? 0 : asDouble(raw['min_value']);
      final max = raw['max_value'] == null ? 0 : asDouble(raw['max_value']);
      if (price >= min && (max == 0 || price <= max)) {
        percentage = asDouble(raw['percentage']);
        fixedValue = asDouble(raw['fixed_value']);
        break;
      }
    }
  }

  final feeAmount = round2(price * (percentage / 100) + fixedValue);
  return MarketplaceFeeCalculation(
    percentage: percentage,
    fixedValue: fixedValue,
    feeAmount: feeAmount,
    finalPrice: round2(price + feeAmount),
  );
}
