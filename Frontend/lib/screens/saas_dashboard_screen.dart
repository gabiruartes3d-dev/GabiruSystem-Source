import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../core/plan_catalog.dart';
import '../widgets/data_bar_chart.dart';
import '../widgets/feedback.dart';
import '../widgets/metric_card.dart';

class SaasDashboardScreen extends StatefulWidget {
  const SaasDashboardScreen({super.key, required this.api});
  final ApiClient api;
  @override
  State<SaasDashboardScreen> createState() => _SaasDashboardScreenState();
}

class _SaasDashboardScreenState extends State<SaasDashboardScreen> {
  static final _prices = {
    for (final entry in PlanCatalog.all.entries)
      entry.key: entry.value.monthlyPrice,
  };
  static final _labels = {
    for (final entry in PlanCatalog.all.entries) entry.key: entry.value.name,
  };
  bool _loading = true;
  bool _hasLoaded = false;
  List<Map<String, dynamic>> _companies = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final items = await widget.api.list('Company');
      if (mounted) setState(() => _companies = items);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final active = _companies
        .where((e) => (e['access_status'] ?? 'active') == 'active')
        .length;
    final paid = _companies
        .where(
          (e) =>
              (e['plan_tier'] ?? 'free') != 'free' &&
              (e['access_status'] ?? 'active') == 'active',
        )
        .length;
    final mrr = _companies
        .where((e) => (e['access_status'] ?? 'active') == 'active')
        .fold<double>(
          0,
          (s, e) => s + (_prices[e['plan_tier'] ?? 'free'] ?? 0),
        );
    final now = DateTime.now();
    final newThisMonth = _companies.where((e) {
      final d = DateTime.tryParse(e['created_date']?.toString() ?? '');
      return d != null && d.year == now.year && d.month == now.month;
    }).length;
    final months = List.generate(
      12,
      (i) => DateTime(now.year, now.month - 11 + i, 1),
    );
    final signups = months
        .map(
          (month) => _companies
              .where((e) {
                final d = DateTime.tryParse(
                  e['created_date']?.toString() ?? '',
                );
                return d != null &&
                    d.year == month.year &&
                    d.month == month.month;
              })
              .length
              .toDouble(),
        )
        .toList();
    final distribution = <String, double>{
      for (final key in _labels.keys)
        key: _companies
            .where(
              (e) =>
                  (e['plan_tier'] ?? 'free') == key &&
                  (e['access_status'] ?? 'active') == 'active',
            )
            .length
            .toDouble(),
    };
    final scheme = Theme.of(context).colorScheme;
    return DefaultTextStyle.merge(
      style: TextStyle(color: scheme.onSurface),
      child: IconTheme.merge(
        data: IconThemeData(color: scheme.onSurface),
        child: LayoutBuilder(
          builder: (context, c) => RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.all(c.maxWidth < 600 ? 16 : 24),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1280),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.trending_up,
                              size: 30,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Dashboard SaaS',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurface,
                                  ),
                                ),
                                Text(
                                  'Visão geral das assinaturas e receita da plataforma',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        LayoutBuilder(
                          builder: (context, grid) {
                            final w = grid.maxWidth >= 900
                                ? (grid.maxWidth - 36) / 4
                                : (grid.maxWidth - 12) / 2;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                SizedBox(
                                  width: w,
                                  child: MetricCard(
                                    label: 'Assinaturas ativas',
                                    value: '$active',
                                    icon: Icons.business_outlined,
                                    color: Colors.blue,
                                    subtitle: '$paid planos pagos',
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: MetricCard(
                                    label: 'MRR estimado',
                                    value: formatMoney(mrr),
                                    icon: Icons.attach_money,
                                    color: Colors.green,
                                    subtitle: 'Receita recorrente mensal',
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: MetricCard(
                                    label: 'Novas adesões',
                                    value: '$newThisMonth',
                                    icon: Icons.person_add_alt_1_outlined,
                                    color: Colors.purple,
                                    subtitle: 'Neste mês',
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: MetricCard(
                                    label: 'Receita anual',
                                    value: formatMoney(mrr * 12),
                                    icon: Icons.workspace_premium_outlined,
                                    color: Colors.amber,
                                    subtitle: 'Projeção ARR',
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 18),
                        LayoutBuilder(
                          builder: (context, inner) {
                            final signupsPanel = _ChartPanel(
                              title: 'Novas adesões por mês',
                              subtitle: 'Últimos 12 meses',
                              child: _BarChart(
                                values: signups,
                                labels: months
                                    .map((m) => _month(m.month))
                                    .toList(),
                                color: Colors.blue,
                                seriesLabel: 'Adesões',
                                valueFormatter: _integerValue,
                                emptyText:
                                    'Nenhuma adesão nos últimos 12 meses',
                              ),
                            );
                            final plansPanel = _ChartPanel(
                              title: 'Distribuição por plano',
                              subtitle: 'Empresas ativas',
                              child: _PlanDistribution(
                                values: distribution,
                                labels: _labels,
                              ),
                            );
                            return inner.maxWidth >= 850
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(flex: 2, child: signupsPanel),
                                      const SizedBox(width: 16),
                                      Expanded(child: plansPanel),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      signupsPanel,
                                      const SizedBox(height: 16),
                                      plansPanel,
                                    ],
                                  );
                          },
                        ),
                        const SizedBox(height: 18),
                        _ChartPanel(
                          title: 'MRR estimado por mês',
                          subtitle:
                              'Estimativa baseada no plano atual de cada empresa',
                          child: _BarChart(
                            values: months
                                .map(
                                  (month) => _companies
                                      .where((e) {
                                        if ((e['access_status'] ?? 'active') !=
                                            'active') {
                                          return false;
                                        }
                                        final d = DateTime.tryParse(
                                          e['created_date']?.toString() ?? '',
                                        );
                                        return d != null &&
                                            (d.isBefore(
                                                  DateTime(
                                                    month.year,
                                                    month.month + 1,
                                                  ),
                                                ) ||
                                                d.isAtSameMomentAs(month));
                                      })
                                      .fold<double>(
                                        0,
                                        (s, e) =>
                                            s +
                                            (_prices[e['plan_tier'] ??
                                                    'free'] ??
                                                0),
                                      ),
                                )
                                .toList(),
                            labels: months.map((m) => _month(m.month)).toList(),
                            color: Colors.green,
                            seriesLabel: 'MRR',
                            valueFormatter: formatMoney,
                            emptyText: 'Nenhuma receita recorrente estimada',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _month(int month) => const [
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
  ][month - 1];
}

class _ChartPanel extends StatelessWidget {
  const _ChartPanel({required this.title, required this.child, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}

class _BarChart extends StatelessWidget {
  const _BarChart({
    required this.values,
    required this.labels,
    required this.color,
    required this.seriesLabel,
    required this.valueFormatter,
    required this.emptyText,
  });
  final List<double> values;
  final List<String> labels;
  final Color color;
  final String seriesLabel;
  final String Function(double) valueFormatter;
  final String emptyText;
  @override
  Widget build(BuildContext context) => DataBarChart(
    labels: labels,
    series: [DataBarSeries(label: seriesLabel, values: values, color: color)],
    valueFormatter: valueFormatter,
    height: 220,
    emptyText: emptyText,
  );
}

class _PlanDistribution extends StatelessWidget {
  const _PlanDistribution({required this.values, required this.labels});
  final Map<String, double> values;
  final Map<String, String> labels;
  @override
  Widget build(BuildContext context) {
    final total = values.values.fold<double>(0, (sum, value) => sum + value);
    final colors = [Colors.grey, Colors.blue, Colors.purple, Colors.amber];
    if (total <= 0) {
      return SizedBox(
        height: 220,
        child: Center(
          child: Text(
            'Nenhuma empresa cadastrada',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: 220,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: values.entries.indexed.map((entry) {
          final color = colors[entry.$1];
          final item = entry.$2;
          final percentage = item.value / total;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        labels[item.key] ?? item.key,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                    Text(
                      '${item.value.toInt()} (${(percentage * 100).round()}%)',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: percentage,
                  color: color,
                  backgroundColor: color.withValues(alpha: .12),
                  minHeight: 5,
                  borderRadius: BorderRadius.circular(99),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

String _integerValue(double value) => value.toStringAsFixed(0);
