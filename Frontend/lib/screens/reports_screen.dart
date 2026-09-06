import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../core/sale_financials.dart';
import '../widgets/feedback.dart';
import '../widgets/metric_card.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.api});
  final ApiClient api;
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  static const _tabs = [
    'Vendas',
    'Por cliente',
    'Por produto',
    'Por equipamento',
    'Financeiro',
    'Filamentos',
    'Margem Real',
  ];
  bool _loading = true;
  bool _hasLoaded = false;
  int _tab = 0;
  List<Map<String, dynamic>> _orders = [],
      _financial = [],
      _equipments = [],
      _supplies = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final r = await Future.wait([
        widget.api.list('Order'),
        widget.api.list('FinancialEntry'),
        widget.api.list('Equipment'),
        widget.api.list('Supply'),
      ]);
      if (mounted) {
        setState(() {
          _orders = r[0];
          _financial = r[1];
          _equipments = r[2];
          _supplies = r[3];
        });
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  List<Map<String, dynamic>> get _sales =>
      _orders.where((e) => e['status'] == 'finished').toList();
  SalesTotals get _totals => calculateSalesTotals(_sales);
  double get _revenue => _totals.revenue;
  double get _cost => _totals.cost;
  Future<void> _export() async {
    final rows = <String>[
      'Código,Cliente,Produto,Quantidade,Receita,Custo,Lucro',
    ];
    for (final item in _sales) {
      final financials = saleFinancials(item);
      rows.add(
        [
          '${item['order_number'] ?? ''}',
          '${item['client_name'] ?? ''}',
          '${item['product_name'] ?? ''}',
          '${item['quantity'] ?? 0}',
          '${financials.revenue}',
          '${financials.cost}',
          '${financials.profit}',
        ].map((v) => '"${v.replaceAll('"', '""')}"').join(','),
      );
    }
    final uri = Uri.dataFromString(
      rows.join('\n'),
      mimeType: 'text/csv',
      encoding: const Utf8Codec(),
    );
    try {
      if (!await launchUrl(uri)) {
        throw Exception('Não foi possível abrir o arquivo.');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final profit = _revenue - _cost;
    final margin = _revenue <= 0 ? 0 : profit / _revenue * 100;
    return LayoutBuilder(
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
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bar_chart_outlined, size: 30),
                            SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Relatórios',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Análises detalhadas de vendas, custos e desempenho.',
                                  style: TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          ],
                        ),
                        OutlinedButton.icon(
                          onPressed: _export,
                          icon: const Icon(Icons.download_outlined, size: 18),
                          label: const Text('Exportar CSV'),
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
                                label: 'Receita líquida',
                                value: formatMoney(_revenue),
                                icon: Icons.trending_up,
                                color: Colors.green,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: MetricCard(
                                label: 'Custos totais',
                                value: formatMoney(_cost),
                                icon: Icons.trending_down,
                                color: Colors.orange,
                                subtitle: 'Produção e operação',
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: MetricCard(
                                label: 'Lucro líquido',
                                value: formatMoney(profit),
                                icon: Icons.attach_money,
                                color: Colors.blue,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: MetricCard(
                                label: 'Margem média',
                                value: '${margin.toStringAsFixed(1)}%',
                                icon: Icons.percent,
                                color: Colors.purple,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 20),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SegmentedButton<int>(
                        segments: List.generate(
                          _tabs.length,
                          (i) => ButtonSegment(value: i, label: Text(_tabs[i])),
                        ),
                        selected: {_tab},
                        showSelectedIcon: false,
                        onSelectionChanged: (v) =>
                            setState(() => _tab = v.first),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _tabBody(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabBody() => switch (_tab) {
    0 => _salesTab(),
    1 => _groupTable('Cliente', _group(_sales, 'client_name')),
    2 => _groupTable('Produto', _group(_sales, 'product_name')),
    3 => _equipmentTab(),
    4 => _financialTab(),
    5 => _suppliesTab(),
    _ => _marginTab(),
  };
  Map<String, Map<String, double>> _group(
    List<Map<String, dynamic>> rows,
    String key,
  ) {
    final map = <String, Map<String, double>>{};
    for (final row in rows) {
      final financials = saleFinancials(row);
      final name = row[key]?.toString().isNotEmpty == true
          ? row[key].toString()
          : 'Não informado';
      final item = map.putIfAbsent(
        name,
        () => {'quantity': 0, 'revenue': 0, 'cost': 0},
      );
      item['quantity'] = item['quantity']! + financials.quantity;
      item['revenue'] = item['revenue']! + financials.revenue;
      item['cost'] = item['cost']! + financials.cost;
    }
    return map;
  }

  Widget _salesTab() {
    final monthly = <String, double>{};
    for (final row in _sales) {
      final financials = saleFinancials(row);
      final date = DateTime.tryParse(
        row['updated_date']?.toString() ??
            row['created_date']?.toString() ??
            '',
      );
      if (date == null) continue;
      final key = '${date.month.toString().padLeft(2, '0')}/${date.year}';
      monthly[key] = (monthly[key] ?? 0) + financials.revenue;
    }
    final maxValue = monthly.values.fold<double>(
      0,
      (current, value) => value > current ? value : current,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Vendas por período',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 16),
            if (monthly.isEmpty)
              const Padding(
                padding: EdgeInsets.all(35),
                child: Text(
                  'Ainda não há vendas finalizadas.',
                  textAlign: TextAlign.center,
                ),
              )
            else
              ...monthly.entries.map(
                (entry) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      SizedBox(width: 75, child: Text(entry.key)),
                      Expanded(
                        child: LinearProgressIndicator(
                          value: maxValue <= 0 ? 0 : entry.value / maxValue,
                          minHeight: 12,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 100,
                        child: Text(
                          formatMoney(entry.value),
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _groupTable(
    String title,
    Map<String, Map<String, double>> rows,
  ) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Desempenho por ${title.toLowerCase()}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const Divider(height: 1),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(35),
            child: Text('Sem dados para exibir.', textAlign: TextAlign.center),
          )
        else
          ...rows.entries.map(
            (e) => ListTile(
              title: Text(e.key),
              subtitle: Text(
                '${e.value['quantity']!.toStringAsFixed(0)} unidade(s) · Custo ${formatMoney(e.value['cost'])}',
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatMoney(e.value['revenue']),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Lucro ${formatMoney(e.value['revenue']! - e.value['cost']!)}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
  Widget _equipmentTab() {
    final grouped = _group(_sales, 'equipment_name');
    return Column(
      children: [
        _groupTable('equipamento', grouped),
        const SizedBox(height: 12),
        if (_equipments.isNotEmpty)
          Card(
            child: Column(
              children: _equipments
                  .map(
                    (e) => ListTile(
                      leading: const Icon(
                        Icons.precision_manufacturing_outlined,
                      ),
                      title: Text(e['name']?.toString() ?? 'Equipamento'),
                      trailing: Text(e['status']?.toString() ?? '-'),
                    ),
                  )
                  .toList(),
            ),
          ),
      ],
    );
  }

  Widget _financialTab() {
    final received = _financial
        .where((e) => e['type'] == 'receivable' && e['status'] == 'paid')
        .fold<double>(0, (s, e) => s + asDouble(e['value']));
    final paid = _financial
        .where((e) => e['type'] == 'payable' && e['status'] == 'paid')
        .fold<double>(0, (s, e) => s + asDouble(e['value']));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            _row('Recebido', received, Colors.green),
            _row('Pago', paid, Colors.red),
            const Divider(),
            _row('Saldo realizado', received - paid, Colors.blue),
          ],
        ),
      ),
    );
  }

  Widget _suppliesTab() => Card(
    child: Column(
      children: [
        const Padding(
          padding: EdgeInsets.all(16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Filamentos e insumos',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        ..._supplies.map(
          (e) => ListTile(
            leading: const Icon(Icons.layers_outlined),
            title: Text(e['name']?.toString() ?? 'Insumo'),
            subtitle: Text(e['category']?.toString() ?? '-'),
            trailing: Text('${e['quantity_in_stock'] ?? 0} ${e['unit'] ?? ''}'),
          ),
        ),
      ],
    ),
  );
  Widget _marginTab() => _groupTable('produto', _group(_sales, 'product_name'));
  Widget _row(String label, double value, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(
          formatMoney(value),
          style: TextStyle(fontWeight: FontWeight.w700, color: color),
        ),
      ],
    ),
  );
}
