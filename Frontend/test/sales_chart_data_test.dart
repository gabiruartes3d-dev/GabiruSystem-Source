import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/sales_chart_data.dart';

void main() {
  final now = DateTime(2026, 8, 9, 12);

  Map<String, dynamic> order(
    DateTime date, {
    double revenue = 100,
    double cost = 60,
    String status = 'finished',
  }) => {
    'status': status,
    'updated_date': date.toIso8601String(),
    'total_price': revenue,
    'total_cost': cost,
  };

  test('agrupa vendas de hoje em intervalos reais de quatro horas', () {
    final buckets = buildSalesChartBuckets(
      [
        order(DateTime(2026, 8, 9, 1), revenue: 50, cost: 20),
        order(DateTime(2026, 8, 9, 5), revenue: 80, cost: 30),
        order(DateTime(2026, 8, 8, 23), revenue: 999),
      ],
      'today',
      now: now,
    );

    expect(buckets.map((item) => item.label), [
      '00h',
      '04h',
      '08h',
      '12h',
      '16h',
      '20h',
    ]);
    expect(buckets[0].sales, 1);
    expect(buckets[0].revenue, 50);
    expect(buckets[1].sales, 1);
    expect(buckets[1].profit, 50);
    expect(buckets.fold<int>(0, (sum, item) => sum + item.sales), 2);
  });

  test('período de sete dias usa dias de calendário e ignora canceladas', () {
    final orders = [
      order(DateTime(2026, 8, 3, 10)),
      order(DateTime(2026, 8, 9, 9)),
      order(DateTime(2026, 8, 2, 23)),
      order(DateTime(2026, 8, 8, 9), status: 'cancelled'),
    ];
    final buckets = buildSalesChartBuckets(orders, '7d', now: now);

    expect(saleOrderInPeriod(orders[0], '7d', now: now), isTrue);
    expect(saleOrderInPeriod(orders[2], '7d', now: now), isFalse);
    expect(buckets.length, 7);
    expect(buckets.fold<int>(0, (sum, item) => sum + item.sales), 2);
  });

  test('período completo agrupa cronologicamente por mês', () {
    final buckets = buildSalesChartBuckets(
      [
        order(DateTime(2026, 6, 1), revenue: 20, cost: 5),
        order(DateTime(2026, 7, 1), revenue: 30, cost: 10),
        order(DateTime(2026, 7, 20), revenue: 40, cost: 15),
      ],
      'all',
      now: now,
    );

    expect(buckets.map((item) => item.label), ['jun/26', 'jul/26']);
    expect(buckets[1].sales, 2);
    expect(buckets[1].revenue, 70);
    expect(buckets[1].profit, 45);
  });
}
