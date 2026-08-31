import 'package:flutter_test/flutter_test.dart';

import 'package:gabiru_app/core/calculations.dart';
import 'package:gabiru_app/core/formatters.dart';

void main() {
  group('conversões de unidades', () {
    test('converte custo por kg para quantidade em gramas', () {
      expect(productMaterialUnit('kg'), 'g');
      expect(
        productMaterialCost(quantity: 100, supplyUnit: 'kg', costPerUnit: 120),
        12,
      );
      expect(
        productMaterialCost(quantity: 250, supplyUnit: 'kg', costPerUnit: 120),
        30,
      );
    });

    test('mantém cálculo direto para custo por grama', () {
      expect(
        productMaterialCost(quantity: 250, supplyUnit: 'g', costPerUnit: .12),
        30,
      );
    });
  });

  group('porcentagens', () {
    test('preço usa acréscimo percentual sobre o custo', () {
      expect(salePriceFromMarkup(100, 30), 130);
      expect(markupPercentage(100, 130), 30);
    });

    test('aceita números no formato brasileiro', () {
      expect(asDouble('1.234,56'), 1234.56);
      expect(asDouble('16,75%'), 16.75);
    });
  });

  group('produção por mesa', () {
    test('divide material e tempo da mesa pela quantidade de peças', () {
      expect(
        valuePerProducedPiece(
          totalValue: 100,
          productionMode: 'batch',
          piecesPerTable: 10,
        ),
        10,
      );
      expect(
        valuePerProducedPiece(
          totalValue: 10,
          productionMode: 'batch',
          piecesPerTable: 10,
        ),
        1,
      );
    });

    test('calcula o valor completo da mesa a partir do valor unitário', () {
      expect(
        valuePerProductionTable(
          unitValue: 1.56,
          productionMode: 'batch',
          piecesPerTable: 10,
        ),
        closeTo(15.6, .0001),
      );
    });

    test('mantém o valor integral no modo por unidade', () {
      expect(
        valuePerProducedPiece(
          totalValue: 100,
          productionMode: 'unit',
          piecesPerTable: 10,
        ),
        100,
      );
    });
  });

  group('mão de obra', () {
    test('calcula minutos pelo valor da hora configurado', () {
      expect(
        laborCostForMinutes(minutes: 30, company: {'hourly_rate': 60}),
        30,
      );
    });

    test('usa o padrão das empresas antigas quando o campo não existe', () {
      expect(companyHourlyRate({}), defaultCompanyHourlyRate);
      expect(laborCostForMinutes(minutes: 30, company: const {}), 25);
    });

    test('recalcula custo e preço preservando a margem do produto', () {
      final result = repriceProductForHourlyRate({
        'prep_time_min': 30,
        'total_labor_cost': 0,
        'total_production_cost': 20,
        'margin_percent': 30,
      }, 60);
      expect(result['total_labor_cost'], 30);
      expect(result['total_production_cost'], 50);
      expect(result['suggested_price'], 65);
    });

    test('não zera preço de produto antigo sem composição de custos', () {
      final result = repriceProductForHourlyRate({
        'suggested_price': 80,
        'batch_suggested_price': 80,
      }, 60);
      expect(result['suggested_price'], 80);
      expect(result['batch_suggested_price'], 80);
    });
  });

  group('tempo de impressão salvo', () {
    test('não soma novamente horas decimais e minutos totais', () {
      final duration = splitSavedPrintDuration(
        totalHours: .36,
        totalMinutes: 22,
      );
      expect(duration.hours, 0);
      expect(duration.minutes, 22);
    });

    test('decompõe minutos totais maiores que uma hora', () {
      final duration = splitSavedPrintDuration(
        totalHours: 1.5,
        totalMinutes: 90,
      );
      expect(duration.hours, 1);
      expect(duration.minutes, 30);
    });

    test('preserva horas quando o registro antigo não possui minutos', () {
      final duration = splitSavedPrintDuration(totalHours: 2);
      expect(duration.hours, 2);
      expect(duration.minutes, 0);
    });
  });

  group('tarifas de marketplace', () {
    final fee = <String, dynamic>{
      'percentage': 16,
      'fixed_value': 4,
      'fee_tiers': [
        {'min_value': 0, 'max_value': 50, 'percentage': 20, 'fixed_value': 2},
        {
          'min_value': 50.01,
          'max_value': 0,
          'percentage': 12.5,
          'fixed_value': 3,
        },
      ],
    };

    test('aplica percentual e valor fixo da faixa correspondente', () {
      final result = calculateMarketplaceFee(fee, 40);
      expect(result.percentage, 20);
      expect(result.fixedValue, 2);
      expect(result.feeAmount, 10);
      expect(result.finalPrice, 50);
    });

    test('aceita faixa sem limite máximo e arredonda centavos', () {
      final result = calculateMarketplaceFee(fee, 100);
      expect(result.percentage, 12.5);
      expect(result.fixedValue, 3);
      expect(result.feeAmount, 15.5);
      expect(result.finalPrice, 115.5);
    });

    test('usa tarifa padrão quando nenhuma faixa corresponde', () {
      final result = calculateMarketplaceFee({
        'percentage': 16,
        'fixed_value': 4,
        'fee_tiers': [
          {
            'min_value': 200,
            'max_value': 300,
            'percentage': 10,
            'fixed_value': 1,
          },
        ],
      }, 100);
      expect(result.feeAmount, 20);
    });
  });
}
