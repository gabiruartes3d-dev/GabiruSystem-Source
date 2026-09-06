import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../core/sale_financials.dart';
import '../services/production_deadline_service.dart';
import '../widgets/data_bar_chart.dart';
import '../widgets/feedback.dart';
import '../widgets/metric_card.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.api,
    required this.companyName,
  });

  final ApiClient api;
  final String companyName;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = true;
  bool _hasLoaded = false;
  String _period = '30d';
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _financial = [];
  List<Map<String, dynamic>> _supplies = [];
  List<Map<String, dynamic>> _equipments = [];
  List<Map<String, dynamic>> _quotes = [];
  List<Map<String, dynamic>> _reminders = [];
  List<Map<String, dynamic>> _customerOrders = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final result = await Future.wait([
        widget.api.list('Order'),
        widget.api.list('FinancialEntry'),
        widget.api.list('Supply'),
        widget.api.list('Equipment'),
        widget.api.list('Quote'),
        widget.api.list('Reminder'),
        widget.api.list('CustomerOrder'),
      ]);
      if (!mounted) return;
      setState(() {
        _orders = result[0];
        _financial = result[1];
        _supplies = result[2];
        _equipments = result[3];
        _quotes = result[4];
        _reminders = result[5];
        _customerOrders = result[6];
      });
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  bool _inPeriod(Map<String, dynamic> order) {
    if (_period == 'all') return true;
    final raw = order['updated_date'] ?? order['created_date'];
    final date = DateTime.tryParse(raw?.toString() ?? '');
    if (date == null) return false;
    final now = DateTime.now();
    if (_period == 'today') {
      return date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    }
    final days = _period == '7d' ? 7 : 30;
    return date.isAfter(now.subtract(Duration(days: days)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    final periodOrders = _orders.where(_inPeriod).toList();
    final finished = periodOrders
        .where((order) => order['status'] == 'finished')
        .toList();
    final salesTotals = calculateSalesTotals(finished);
    final revenue = salesTotals.revenue;
    final totalCost = salesTotals.cost;
    final materialCost = finished.fold<double>(0, (sum, item) {
      final materials = item['materials'];
      if (materials is! List) return sum;
      return sum +
          materials.fold<double>(0, (materialSum, material) {
            if (material is! Map) return materialSum;
            return materialSum + asDouble(material['total_cost']);
          });
    });
    final energyCost = finished.fold<double>(
      0,
      (sum, item) => sum + asDouble(item['total_energy_cost']),
    );
    final laborCost = finished.fold<double>(
      0,
      (sum, item) => sum + asDouble(item['total_labor_cost']),
    );
    final depreciationCost = finished.fold<double>(
      0,
      (sum, item) => sum + asDouble(item['total_depreciation_cost']),
    );
    final operationalCost = finished.fold<double>(
      0,
      (sum, item) => sum + asDouble(item['total_operational_cost']),
    );
    final developmentCost = finished.fold<double>(
      0,
      (sum, item) => sum + asDouble(item['total_dev_cost']),
    );
    final profit = salesTotals.profit;
    final profitPercent = salesTotals.marginPercent;
    final ticket = salesTotals.ticket;
    final now = DateTime.now();

    final deadlineService = const ProductionDeadlineService();
    final productionPlans =
        _orders
            .map(
              (order) => (order: order, plan: deadlineService.calculate(order)),
            )
            .where((entry) => entry.plan.startBy != null)
            .toList()
          ..sort((a, b) => a.plan.startBy!.compareTo(b.plan.startBy!));
    final startLate = productionPlans
        .where((entry) => entry.plan.level == ProductionDeadlineLevel.late)
        .length;
    final startNow = productionPlans
        .where((entry) => entry.plan.level == ProductionDeadlineLevel.now)
        .length;
    final startToday = productionPlans
        .where((entry) => entry.plan.level == ProductionDeadlineLevel.today)
        .length;
    final next24Hours = productionPlans.where((entry) {
      final difference = entry.plan.startBy!.difference(now);
      return !difference.isNegative && difference <= const Duration(hours: 24);
    }).length;
    final toReceive = _financial
        .where(
          (item) =>
              item['type'] == 'receivable' &&
              item['status'] != 'paid' &&
              item['status'] != 'cancelled',
        )
        .fold<double>(0, (sum, item) => sum + asDouble(item['value']));
    final toPay = _financial
        .where(
          (item) =>
              item['type'] == 'payable' &&
              item['status'] != 'paid' &&
              item['status'] != 'cancelled',
        )
        .fold<double>(0, (sum, item) => sum + asDouble(item['value']));
    final overdueFinancial = _financial
        .where((item) => item['status'] == 'overdue')
        .length;
    final balance = _financial
        .where((item) => item['status'] == 'paid')
        .fold<double>(
          0,
          (sum, item) =>
              sum +
              (item['type'] == 'receivable'
                  ? asDouble(item['value'])
                  : -asDouble(item['value'])),
        );

    final lowStock = _supplies.where(
      (item) =>
          asDouble(item['quantity_in_stock']) <=
          asDouble(item['min_stock_alert']),
    );
    bool isToday(Object? raw) {
      final date = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
      return date != null &&
          date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    }

    final deliveriesToday = _customerOrders.where((order) {
      final status = order['status']?.toString() ?? '';
      return !const {
            'completed',
            'delivered',
            'cancelled',
            'canceled',
          }.contains(status) &&
          isToday(order['deadline'] ?? order['delivery_date']);
    }).length;
    final remindersToday = _reminders.where((reminder) {
      return reminder['enabled'] != false &&
          reminder['status'] != 'dismissed' &&
          isToday(reminder['scheduled_at']);
    }).length;
    final quotesExpiring = _quotes.where((quote) {
      if (const {'approved', 'rejected', 'expired'}.contains(quote['status'])) {
        return false;
      }
      final validity = DateTime.tryParse(
        quote['valid_until']?.toString() ?? '',
      );
      return validity != null &&
          validity.difference(now) <= const Duration(hours: 24);
    }).length;
    final monthly = _monthlyData();
    final daily = _dailyData();
    final periodLabel = switch (_period) {
      'today' => 'Hoje',
      '7d' => '7 dias',
      '30d' => '30 dias',
      _ => 'Tudo',
    };

    return LayoutBuilder(
      builder: (context, constraints) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            constraints.maxWidth < 600 ? 16 : 24,
            24,
            constraints.maxWidth < 600 ? 16 : 24,
            36,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      runSpacing: 14,
                      children: [
                        const Text(
                          'Dashboard',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          children:
                              const [
                                ('today', 'Hoje'),
                                ('7d', '7 dias'),
                                ('30d', '30 dias'),
                                ('all', 'Tudo'),
                              ].map((option) {
                                final selected = _period == option.$1;
                                return selected
                                    ? FilledButton(
                                        onPressed: () =>
                                            setState(() => _period = option.$1),
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size(0, 38),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                        ),
                                        child: Text(option.$2),
                                      )
                                    : OutlinedButton(
                                        onPressed: () =>
                                            setState(() => _period = option.$1),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 38),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                          ),
                                        ),
                                        child: Text(option.$2),
                                      );
                              }).toList(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _SectionHeading(
                      title: 'Desempenho de Vendas',
                      subtitle: 'Receita, lucro e ticket médio — $periodLabel',
                    ),
                    const SizedBox(height: 12),
                    _MetricGrid(
                      idealColumns: 4,
                      children: [
                        MetricCard(
                          label: 'Faturamento',
                          value: formatMoney(revenue),
                          icon: Icons.trending_up,
                          color: Colors.green,
                          subtitle: periodLabel,
                        ),
                        MetricCard(
                          label: 'Lucro Total',
                          value: formatMoney(profit),
                          icon: Icons.attach_money,
                          color: Colors.teal,
                          subtitle:
                              'Margem: ${profitPercent.toStringAsFixed(2)}%',
                        ),
                        MetricCard(
                          label: 'Vendas no Período',
                          value: '${finished.length}',
                          icon: Icons.shopping_cart_outlined,
                          color: Colors.deepPurple,
                          subtitle: periodLabel,
                        ),
                        MetricCard(
                          label: 'Ticket Médio',
                          value: formatMoney(ticket),
                          icon: Icons.receipt_long_outlined,
                          color: Colors.pink,
                          subtitle: periodLabel,
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _SectionHeading(
                      title: 'Composição de Custos',
                      subtitle: 'Detalhamento por categoria — $periodLabel',
                    ),
                    const SizedBox(height: 12),
                    _MetricGrid(
                      idealColumns: 4,
                      children: [
                        MetricCard(
                          label: 'Material',
                          value: formatMoney(materialCost),
                          icon: Icons.view_in_ar_outlined,
                          color: Colors.green,
                        ),
                        MetricCard(
                          label: 'Energia',
                          value: formatMoney(energyCost),
                          icon: Icons.bolt_outlined,
                          color: Colors.blue,
                        ),
                        MetricCard(
                          label: 'Mão de Obra',
                          value: formatMoney(laborCost),
                          icon: Icons.engineering_outlined,
                          color: Colors.orange,
                        ),
                        MetricCard(
                          label: 'Depreciação',
                          value: formatMoney(depreciationCost),
                          icon: Icons.trending_down,
                          color: Colors.purple,
                        ),
                        MetricCard(
                          label: 'Operacional',
                          value: formatMoney(operationalCost),
                          icon: Icons.precision_manufacturing_outlined,
                          color: Colors.cyan,
                        ),
                        MetricCard(
                          label: 'Desenvolv.',
                          value: formatMoney(developmentCost),
                          icon: Icons.design_services_outlined,
                          color: Colors.pink,
                        ),
                        MetricCard(
                          label: 'Custo Total no Período',
                          value: formatMoney(totalCost),
                          icon: Icons.attach_money,
                          color: Colors.amber,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _TwoColumns(
                      left: _Panel(
                        title: 'Faturamento / Custo / Lucro',
                        child: _GroupedBars(
                          labels: monthly.map((point) => point.label).toList(),
                          groups: monthly
                              .map(
                                (point) => [
                                  point.revenue,
                                  point.cost,
                                  point.revenue - point.cost,
                                ],
                              )
                              .toList(),
                          colors: const [Colors.green, Colors.red, Colors.blue],
                          seriesLabels: const ['Receita', 'Custo', 'Lucro'],
                          valueFormatter: formatMoney,
                          emptyText: 'Sem vendas concluídas nos últimos meses',
                        ),
                      ),
                      right: _Panel(
                        title: 'Distribuição de Custos',
                        child: _DonutSummary(
                          values: [
                            materialCost,
                            energyCost,
                            laborCost,
                            depreciationCost,
                            operationalCost,
                            developmentCost,
                          ],
                          labels: const [
                            'Material',
                            'Energia',
                            'Mão de Obra',
                            'Depreciação',
                            'Operacional',
                            'Desenvolv.',
                          ],
                          colors: const [
                            Colors.green,
                            Colors.blue,
                            Colors.orange,
                            Colors.purple,
                            Colors.cyan,
                            Colors.pink,
                          ],
                          valueFormatter: formatMoney,
                          emptyText: 'Sem dados no período',
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const _SectionHeading(
                      title: 'Fluxo de Caixa',
                      subtitle: 'Contas e saldo financeiro',
                    ),
                    const SizedBox(height: 12),
                    _Panel(
                      title: 'Resumo Financeiro',
                      titleIcon: Icons.attach_money,
                      child: _FinancialSummary(
                        receivable: toReceive,
                        payable: toPay,
                        overdue: overdueFinancial,
                        balance: balance,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const _SectionHeading(
                      title: 'Hoje',
                      subtitle:
                          'Entregas, lembretes, estoque e orçamentos que exigem atenção',
                    ),
                    const SizedBox(height: 12),
                    _MetricGrid(
                      idealColumns: 4,
                      children: [
                        MetricCard(
                          label: 'Entregas hoje',
                          value: '$deliveriesToday',
                          icon: Icons.local_shipping_outlined,
                          color: Colors.red,
                        ),
                        MetricCard(
                          label: 'Lembretes hoje',
                          value: '$remindersToday',
                          icon: Icons.alarm_outlined,
                          color: Colors.deepOrange,
                        ),
                        MetricCard(
                          label: 'Estoque baixo',
                          value: '${lowStock.length}',
                          icon: Icons.inventory_2_outlined,
                          color: Colors.orange,
                        ),
                        MetricCard(
                          label: 'Orçamentos vencendo',
                          value: '$quotesExpiring',
                          icon: Icons.description_outlined,
                          color: Colors.deepPurple,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _MetricGrid(
                      idealColumns: 4,
                      children: [
                        MetricCard(
                          label: 'Produção atrasada',
                          value: '$startLate',
                          icon: Icons.notifications_none,
                          color: Colors.red,
                        ),
                        MetricCard(
                          label: 'Produzir agora',
                          value: '$startNow',
                          icon: Icons.schedule,
                          color: Colors.deepOrange,
                        ),
                        MetricCard(
                          label: 'Produzir hoje',
                          value: '$startToday',
                          icon: Icons.receipt_long_outlined,
                          color: Colors.orange,
                        ),
                        MetricCard(
                          label: 'Próximas 24h',
                          value: '$next24Hours',
                          icon: Icons.print_outlined,
                          color: Colors.deepPurple,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _Panel(
                      title: 'Próximos a produzir',
                      titleIcon: Icons.low_priority,
                      child: productionPlans.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'Nenhuma produção com prazo calculado.',
                              ),
                            )
                          : Column(
                              children: productionPlans.take(5).map((entry) {
                                final order = entry.order;
                                final start = entry.plan.startBy!;
                                return ListTile(
                                  dense: true,
                                  leading: CircleAvatar(
                                    child: Text(
                                      '${productionPlans.indexOf(entry) + 1}',
                                    ),
                                  ),
                                  title: Text(
                                    order['order_number']
                                                ?.toString()
                                                .isNotEmpty ==
                                            true
                                        ? 'Pedido ${order['order_number']}'
                                        : order['product_name']?.toString() ??
                                              'Produção',
                                  ),
                                  subtitle: Text(
                                    'Iniciar até ${formatDate(start.toIso8601String())} '
                                    '${start.hour.toString().padLeft(2, '0')}:${start.minute.toString().padLeft(2, '0')} • '
                                    '${entry.plan.estimatedMinutes} min estimados',
                                  ),
                                  trailing: Text(
                                    entry.plan.label,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                    ),
                    const SizedBox(height: 16),
                    _Panel(
                      title: 'Pipeline de Produção',
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _statuses.map((status) {
                          final count = _orders
                              .where((order) => order['status'] == status.key)
                              .length;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: Theme.of(
                                  context,
                                ).colorScheme.outlineVariant,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: status.color,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  status.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: status.color.withValues(alpha: .16),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '$count',
                                    style: TextStyle(
                                      color: status.color,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _TwoColumns(
                      left: _Panel(
                        title: 'Fluxo de Caixa (Mensal)',
                        child: _GroupedBars(
                          labels: monthly.map((point) => point.label).toList(),
                          groups: monthly
                              .map((point) => [point.revenue, point.cost])
                              .toList(),
                          colors: const [Colors.green, Colors.red],
                          seriesLabels: const ['Receita', 'Custo'],
                          valueFormatter: formatMoney,
                          emptyText: 'Sem movimentação nos últimos meses',
                        ),
                      ),
                      right: _Panel(
                        title: 'Ordens Finalizadas/Dia',
                        child: _GroupedBars(
                          labels: daily.map((point) => point.$1).toList(),
                          groups: daily
                              .map((point) => [point.$2.toDouble()])
                              .toList(),
                          colors: const [Colors.green],
                          seriesLabels: const ['Finalizadas'],
                          valueFormatter: _integerValue,
                          emptyText: 'Sem dados',
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _TwoColumns(
                      left: _Panel(
                        title: 'Distribuição de Status',
                        child: _DonutSummary(
                          values: _statuses
                              .map(
                                (status) => _orders
                                    .where(
                                      (order) => order['status'] == status.key,
                                    )
                                    .length
                                    .toDouble(),
                              )
                              .toList(),
                          labels: _statuses
                              .map((status) => status.label)
                              .toList(),
                          colors: _statuses
                              .map((status) => status.color)
                              .toList(),
                          valueFormatter: _integerValue,
                          emptyText: 'Sem dados',
                        ),
                      ),
                      right: _Panel(
                        title: 'Status de Equipamentos',
                        child: _EquipmentStatus(equipments: _equipments),
                      ),
                    ),
                    if (lowStock.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _StockAlerts(items: lowStock.take(5).toList()),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<_MonthPoint> _monthlyData() {
    final now = DateTime.now();
    const labels = [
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
    return List.generate(6, (index) {
      final date = DateTime(now.year, now.month - (5 - index));
      final monthOrders = _orders.where((order) {
        if (order['status'] != 'finished') return false;
        final raw = order['updated_date'] ?? order['created_date'];
        final parsed = DateTime.tryParse(raw?.toString() ?? '');
        return parsed != null &&
            parsed.year == date.year &&
            parsed.month == date.month;
      });
      final totals = calculateSalesTotals(monthOrders);
      return _MonthPoint(labels[date.month - 1], totals.revenue, totals.cost);
    });
  }

  List<(String, int)> _dailyData() {
    final now = DateTime.now();
    const labels = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];
    return List.generate(7, (index) {
      final day = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: 6 - index));
      final count = _orders.where((order) {
        if (order['status'] != 'finished') return false;
        final parsed = DateTime.tryParse(
          order['updated_date']?.toString() ?? '',
        );
        return parsed != null &&
            parsed.year == day.year &&
            parsed.month == day.month &&
            parsed.day == day.day;
      }).length;
      return (labels[day.weekday - 1], count);
    });
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 2),
      Text(
        subtitle,
        style: TextStyle(
          fontSize: 13,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.children, required this.idealColumns});

  final List<Widget> children;
  final int idealColumns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 1000
          ? idealColumns
          : constraints.maxWidth >= 560
          ? math.min(2, idealColumns)
          : 1;
      const gap = 14.0;
      final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: children
            .map((child) => SizedBox(width: width, height: 164, child: child))
            .toList(),
      );
    },
  );
}

class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth >= 900
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: 16),
              Expanded(child: right),
            ],
          )
        : Column(children: [left, const SizedBox(height: 16), right]),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.titleIcon});

  final String title;
  final Widget child;
  final IconData? titleIcon;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (titleIcon != null) ...[
                Icon(
                  titleIcon,
                  size: 17,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
              ],
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}

class _FinancialSummary extends StatelessWidget {
  const _FinancialSummary({
    required this.receivable,
    required this.payable,
    required this.overdue,
    required this.balance,
  });

  final double receivable;
  final double payable;
  final int overdue;
  final double balance;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 850
          ? 4
          : constraints.maxWidth >= 450
          ? 2
          : 1;
      const gap = 12.0;
      final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
      final items = [
        _FinancialTile('↓  A Receber', formatMoney(receivable), Colors.green),
        _FinancialTile('↑  A Pagar', formatMoney(payable), Colors.red),
        _FinancialTile('⚠  Vencidas', '$overdue', Colors.amber),
        _FinancialTile(
          '□  Saldo',
          formatMoney(balance),
          balance >= 0 ? Colors.green : Colors.red,
        ),
      ];
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: items
            .map((item) => SizedBox(width: width, child: item))
            .toList(),
      );
    },
  );
}

class _FinancialTile extends StatelessWidget {
  const _FinancialTile(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      border: Border.all(color: color.withValues(alpha: .2)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: color)),
        const SizedBox(height: 6),
        Text(
          value,
          style: TextStyle(fontWeight: FontWeight.w600, color: color),
        ),
      ],
    ),
  );
}

class _GroupedBars extends StatelessWidget {
  const _GroupedBars({
    required this.labels,
    required this.groups,
    required this.colors,
    required this.seriesLabels,
    required this.valueFormatter,
    this.emptyText,
  });

  final List<String> labels;
  final List<List<double>> groups;
  final List<Color> colors;
  final List<String> seriesLabels;
  final String Function(double) valueFormatter;
  final String? emptyText;

  @override
  Widget build(BuildContext context) => DataBarChart(
    labels: labels,
    series: List.generate(seriesLabels.length, (seriesIndex) {
      return DataBarSeries(
        label: seriesLabels[seriesIndex],
        values: groups
            .map(
              (group) => seriesIndex < group.length ? group[seriesIndex] : 0.0,
            )
            .toList(),
        color: colors[seriesIndex % colors.length],
        negativeColor: Colors.red,
      );
    }),
    valueFormatter: valueFormatter,
    height: 176,
    emptyText: emptyText ?? 'Sem dados no período',
  );
}

class _DonutSummary extends StatelessWidget {
  const _DonutSummary({
    required this.values,
    required this.labels,
    required this.colors,
    required this.emptyText,
    required this.valueFormatter,
  });

  final List<double> values;
  final List<String> labels;
  final List<Color> colors;
  final String emptyText;
  final String Function(double) valueFormatter;

  @override
  Widget build(BuildContext context) {
    final total = values.fold<double>(0, (sum, value) => sum + value);
    if (total == 0) {
      return SizedBox(
        height: 176,
        child: Center(
          child: Text(
            emptyText,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: 176,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 130,
            height: 130,
            child: CustomPaint(
              painter: _DonutPainter(values: values, colors: colors),
            ),
          ),
          const SizedBox(width: 20),
          Flexible(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: List.generate(values.length, (index) {
                if (values[index] == 0) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 9, height: 9, color: colors[index]),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          '${labels[index]} · ${valueFormatter(values[index])} (${(values[index] / total * 100).round()}%)',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({required this.values, required this.colors});

  final List<double> values;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (sum, value) => sum + value);
    final rect = Offset.zero & size;
    var start = -math.pi / 2;
    for (var index = 0; index < values.length; index++) {
      if (values[index] == 0) continue;
      final sweep = math.pi * 2 * values[index] / total;
      canvas.drawArc(
        rect.deflate(16),
        start,
        sweep,
        false,
        Paint()
          ..color = colors[index]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22
          ..strokeCap = StrokeCap.butt,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.colors != colors;
}

class _EquipmentStatus extends StatelessWidget {
  const _EquipmentStatus({required this.equipments});

  final List<Map<String, dynamic>> equipments;

  @override
  Widget build(BuildContext context) {
    final available = equipments
        .where((item) => item['status'] == 'available')
        .length;
    final inUse = equipments.where((item) => item['status'] == 'in_use').length;
    final maintenance = equipments
        .where((item) => item['status'] == 'maintenance')
        .length;
    return SizedBox(
      height: 176,
      child: Column(
        children: [
          _StatusRow(
            Icons.check_circle_outline,
            'Disponível',
            available,
            Colors.green,
          ),
          _StatusRow(Icons.print_outlined, 'Em produção', inUse, Colors.blue),
          _StatusRow(
            Icons.warning_amber_rounded,
            'Manutenção',
            maintenance,
            Colors.amber,
          ),
          const Spacer(),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Total de Equipamentos',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  '${equipments.length}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow(this.icon, this.label, this.value, this.color);

  final IconData icon;
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 9),
        Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
        Text(
          '$value',
          style: TextStyle(fontWeight: FontWeight.w600, color: color),
        ),
      ],
    ),
  );
}

class _StockAlerts extends StatelessWidget {
  const _StockAlerts({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.amber.withValues(alpha: .05),
      border: Border.all(color: Colors.amber.withValues(alpha: .3)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: Colors.amber,
              size: 18,
            ),
            const SizedBox(width: 8),
            Text(
              'Alertas de Estoque (${items.length})',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...items.map(
          (item) => Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: .08),
              border: Border.all(color: Colors.amber.withValues(alpha: .2)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item['name']?.toString() ?? 'Insumo',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        '${item['quantity_in_stock'] ?? 0} ${item['unit'] ?? ''} / Mín: ${item['min_stock_alert'] ?? 0} ${item['unit'] ?? ''}',
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const Text(
                  'Estoque baixo',
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.red,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _MonthPoint {
  const _MonthPoint(this.label, this.revenue, this.cost);

  final String label;
  final double revenue;
  final double cost;
}

class _StatusSpec {
  const _StatusSpec(this.key, this.label, this.color);

  final String key;
  final String label;
  final Color color;
}

String _integerValue(double value) => value.toStringAsFixed(0);

const _statuses = [
  _StatusSpec('new', 'Novo', Color(0xFF6B7280)),
  _StatusSpec('preparing', 'Preparando', Color(0xFFF59E0B)),
  _StatusSpec('queued', 'Na fila', Color(0xFFF97316)),
  _StatusSpec('in_production', 'Em produção', Color(0xFF3B82F6)),
  _StatusSpec('post_production', 'Pós-produção', Color(0xFF6366F1)),
  _StatusSpec('ready', 'Pronto', Color(0xFF22C55E)),
  _StatusSpec('finished', 'Finalizado', Color(0xFF16A34A)),
];
