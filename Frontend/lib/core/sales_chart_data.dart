import 'sale_financials.dart';

class SalesChartBucket {
  const SalesChartBucket({
    required this.label,
    required this.sales,
    required this.revenue,
    required this.cost,
  });

  final String label;
  final int sales;
  final double revenue;
  final double cost;

  double get profit => revenue - cost;
}

DateTime? saleOrderDate(Map<String, dynamic> order) {
  for (final key in [
    'completed_date',
    'finished_date',
    'updated_date',
    'created_date',
  ]) {
    final parsed = DateTime.tryParse(order[key]?.toString() ?? '');
    if (parsed != null) return parsed.toLocal();
  }
  return null;
}

bool saleOrderInPeriod(
  Map<String, dynamic> order,
  String period, {
  DateTime? now,
}) {
  if (period == 'all') return true;
  final date = saleOrderDate(order);
  if (date == null) return false;
  final reference = now ?? DateTime.now();
  final today = DateTime(reference.year, reference.month, reference.day);
  final start = switch (period) {
    'today' => today,
    '7d' => today.subtract(const Duration(days: 6)),
    '90d' => today.subtract(const Duration(days: 89)),
    _ => today.subtract(const Duration(days: 29)),
  };
  return !date.isBefore(start) &&
      date.isBefore(today.add(const Duration(days: 1)));
}

List<SalesChartBucket> buildSalesChartBuckets(
  List<Map<String, dynamic>> orders,
  String period, {
  DateTime? now,
}) {
  final reference = now ?? DateTime.now();
  final finished = orders
      .where((order) => order['status'] == 'finished')
      .where((order) => saleOrderDate(order) != null)
      .toList();
  if (period == 'all') return _allTimeBuckets(finished);

  final today = DateTime(reference.year, reference.month, reference.day);
  late final DateTime start;
  late final int count;
  late final int daysPerBucket;
  if (period == 'today') {
    start = today;
    count = 6;
    daysPerBucket = 0;
  } else if (period == '7d') {
    start = today.subtract(const Duration(days: 6));
    count = 7;
    daysPerBucket = 1;
  } else if (period == '90d') {
    start = today.subtract(const Duration(days: 89));
    count = 6;
    daysPerBucket = 15;
  } else {
    start = today.subtract(const Duration(days: 29));
    count = 6;
    daysPerBucket = 5;
  }

  final mutable = List.generate(count, (_) => _MutableSalesBucket());
  final end = today.add(const Duration(days: 1));
  for (final order in finished) {
    final date = saleOrderDate(order)!;
    if (date.isBefore(start) || !date.isBefore(end)) continue;
    final index = period == 'today'
        ? date.difference(start).inHours ~/ 4
        : date.difference(start).inDays ~/ daysPerBucket;
    if (index < 0 || index >= mutable.length) continue;
    mutable[index].add(order);
  }

  return List.generate(count, (index) {
    final bucket = mutable[index];
    final label = period == 'today'
        ? '${(index * 4).toString().padLeft(2, '0')}h'
        : _shortDate(start.add(Duration(days: index * daysPerBucket)));
    return bucket.freeze(label);
  });
}

List<SalesChartBucket> buildMonthlySalesChartBuckets(
  List<Map<String, dynamic>> orders,
  DateTime month,
) {
  final start = DateTime(month.year, month.month);
  final nextMonth = DateTime(month.year, month.month + 1);
  const weekStarts = [1, 8, 15, 22, 29];
  final buckets = List.generate(weekStarts.length, (_) => _MutableSalesBucket());

  for (final order in orders) {
    if (order['status'] != 'finished') continue;
    final date = saleOrderDate(order);
    if (date == null || date.isBefore(start) || !date.isBefore(nextMonth)) {
      continue;
    }
    final index = ((date.day - 1) ~/ 7)
        .clamp(0, buckets.length - 1)
        .toInt();
    buckets[index].add(order);
  }

  final lastDay = nextMonth.subtract(const Duration(days: 1)).day;
  return List.generate(weekStarts.length, (index) {
    final firstDay = weekStarts[index];
    if (firstDay > lastDay) return buckets[index].freeze('');
    final finalDay = (firstDay + 6).clamp(firstDay, lastDay).toInt();
    return buckets[index].freeze('$firstDay–$finalDay');
  });
}

List<SalesChartBucket> _allTimeBuckets(List<Map<String, dynamic>> orders) {
  if (orders.isEmpty) return const [];
  final dates = orders.map(saleOrderDate).whereType<DateTime>().toList()
    ..sort();
  final first = dates.first;
  final last = dates.last;
  final spanMonths = (last.year - first.year) * 12 + last.month - first.month;
  final byYear = spanMonths > 23;
  final buckets = <String, _MutableSalesBucket>{};
  final orderKeys = <String, DateTime>{};
  for (final order in orders) {
    final date = saleOrderDate(order)!;
    final key = byYear
        ? '${date.year}'
        : '${date.year}-${date.month.toString().padLeft(2, '0')}';
    buckets.putIfAbsent(key, _MutableSalesBucket.new).add(order);
    orderKeys[key] = byYear
        ? DateTime(date.year)
        : DateTime(date.year, date.month);
  }
  final keys = buckets.keys.toList()
    ..sort((a, b) => orderKeys[a]!.compareTo(orderKeys[b]!));
  return keys.map((key) {
    final date = orderKeys[key]!;
    final label = byYear
        ? '${date.year}'
        : '${_months[date.month - 1]}/${date.year.toString().substring(2)}';
    return buckets[key]!.freeze(label);
  }).toList();
}

class _MutableSalesBucket {
  int sales = 0;
  double revenue = 0;
  double cost = 0;

  void add(Map<String, dynamic> order) {
    final financials = saleFinancials(order);
    sales++;
    revenue += financials.revenue;
    cost += financials.cost;
  }

  SalesChartBucket freeze(String label) => SalesChartBucket(
    label: label,
    sales: sales,
    revenue: revenue,
    cost: cost,
  );
}

String _shortDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}';

const _months = [
  'jan',
  'fev',
  'mar',
  'abr',
  'mai',
  'jun',
  'jul',
  'ago',
  'set',
  'out',
  'nov',
  'dez',
];
