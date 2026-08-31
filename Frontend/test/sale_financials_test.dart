import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/sale_financials.dart';

void main() {
  test('calcula receita, custo e lucro de venda antiga', () {
    final result = saleFinancials({
      'quantity': 2,
      'unit_price': 30,
      'unit_cost': 12,
      'total_price': 55,
      'total_cost': 24,
    });
    expect(result.revenue, 55);
    expect(result.cost, 24);
    expect(result.profit, 31);
  });

  test('soma todos os itens e considera desconto na receita', () {
    final result = saleFinancials({
      'items': [
        {'quantity': 2, 'unit_price': 20, 'unit_cost': 8},
        {'quantity': 1, 'unit_price': 15, 'unit_cost': 5},
      ],
      'discount_type': 'percent',
      'discount_value': 10,
    });
    expect(result.subtotal, 55);
    expect(result.discount, 5.5);
    expect(result.revenue, 49.5);
    expect(result.cost, 21);
    expect(result.profit, 28.5);
  });

  test('totais usam a mesma regra central para todas as telas', () {
    final totals = calculateSalesTotals([
      {'quantity': 1, 'unit_price': 10, 'unit_cost': 4},
      {
        'items': [
          {'quantity': 2, 'unit_price': 5, 'unit_cost': 2},
        ],
        'discount_type': 'fixed',
        'discount_value': 1,
      },
    ]);
    expect(totals.sales, 2);
    expect(totals.revenue, 19);
    expect(totals.cost, 8);
    expect(totals.profit, 11);
  });
}
