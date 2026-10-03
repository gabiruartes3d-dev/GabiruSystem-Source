import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/calculations.dart';
import '../core/formatters.dart';
import 'legacy_form.dart';

class ProductDetailDialog extends StatefulWidget {
  const ProductDetailDialog({
    super.key,
    required this.product,
    required this.equipments,
    required this.marketplaceFees,
    required this.company,
  });

  final Map<String, dynamic> product;
  final List<Map<String, dynamic>> equipments;
  final List<Map<String, dynamic>> marketplaceFees;
  final Map<String, dynamic> company;

  static Future<bool> show(
    BuildContext context, {
    required Map<String, dynamic> product,
    required List<Map<String, dynamic>> equipments,
    required List<Map<String, dynamic>> marketplaceFees,
    required Map<String, dynamic> company,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => ProductDetailDialog(
          product: product,
          equipments: equipments,
          marketplaceFees: marketplaceFees,
          company: company,
        ),
      ) ??
      false;

  @override
  State<ProductDetailDialog> createState() => _ProductDetailDialogState();
}

class _ProductDetailDialogState extends State<ProductDetailDialog> {
  int _selectedTab = 0;

  bool get _isTableMode =>
      widget.product['production_time_mode']?.toString() == 'batch';
  double get _piecesPerTable =>
      asDouble(widget.product['batch_quantity']).clamp(1, 100000);
  double get _tableTimeMinutes {
    final saved = asDouble(widget.product['batch_time_minutes']);
    return saved > 0 ? saved : _printHours * 60 * _piecesPerTable;
  }

  double get _tableWeightGrams {
    final saved = asDouble(widget.product['batch_weight_grams']);
    return saved > 0
        ? saved
        : asDouble(widget.product['weight_grams']) * _piecesPerTable;
  }

  double get _tableTotalCost {
    final saved = asDouble(widget.product['batch_total_production_cost']);
    return saved > 0 ? saved : _totalCost * _piecesPerTable;
  }

  double get _tableSalePrice {
    final saved = asDouble(widget.product['batch_suggested_price']);
    return saved > 0
        ? saved
        : asDouble(widget.product['suggested_price']) * _piecesPerTable;
  }

  List<Map<String, dynamic>> _list(dynamic value) => value is List
      ? value
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList()
      : [];

  Map<String, dynamic>? get _equipment {
    final equipmentId = widget.product['equipment_id']?.toString();
    return widget.equipments
        .where((item) => item['id']?.toString() == equipmentId)
        .firstOrNull;
  }

  double get _printHours {
    final stored = asDouble(widget.product['print_time_hours']);
    return stored > 0
        ? stored
        : asDouble(widget.product['print_time_minutes']) / 60;
  }

  Future<void> _openModelFile(String value) async {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível baixar o arquivo 3MF.'),
          ),
        );
      }
    }
  }

  Future<void> _open3dViewer(String value) async {
    final viewerUrl = Uri.parse('https://3dviewer.net/embed.html#model=$value');
    if (!await launchUrl(viewerUrl, mode: LaunchMode.externalApplication) &&
        mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível abrir o visualizador 3D.'),
        ),
      );
    }
  }

  double _storedOr(String key, double Function() calculate) {
    final stored = asDouble(widget.product[key]);
    return stored > 0 ? stored : calculate();
  }

  double get _materialsCost => _storedOr(
    'total_material_cost',
    () => _list(
      widget.product['materials'],
    ).fold(0, (sum, item) => sum + asDouble(item['total_cost'])),
  );

  double get _energyCost => _storedOr(
    'total_energy_cost',
    () =>
        asDouble(_equipment?['power_watts']) /
        1000 *
        _printHours *
        asDouble(_equipment?['energy_cost_per_kwh']),
  );

  double get _depreciationCost => _storedOr('total_depreciation_cost', () {
    final lifespan = asDouble(_equipment?['estimated_lifespan_hours']);
    return lifespan <= 0
        ? 0
        : asDouble(_equipment?['purchase_value']) / lifespan * _printHours;
  });

  double get _operationalCost => _storedOr(
    'total_operational_cost',
    () => asDouble(_equipment?['operational_cost_per_hour']) * _printHours,
  );

  double get _laborCost => _storedOr('total_labor_cost', () {
    final minutes = [
      'prep_time_min',
      'post_time_min',
      'assembly_time_min',
      'packaging_time_min',
    ].fold<double>(0, (sum, key) => sum + asDouble(widget.product[key]));
    return laborCostForMinutes(minutes: minutes, company: widget.company);
  });

  double get _developmentCost => _storedOr('total_dev_cost', () {
    final quantity = asDouble(widget.product['dev_quantity']);
    return quantity <= 0 ? 0 : asDouble(widget.product['dev_value']) / quantity;
  });

  double get _otherCosts {
    final listed = _list(
      widget.product['other_costs_list'],
    ).fold<double>(0, (sum, item) => sum + asDouble(item['value']));
    return listed > 0 ? listed : asDouble(widget.product['other_costs']);
  }

  double get _totalCost => _storedOr(
    'total_production_cost',
    () =>
        _materialsCost +
        _energyCost +
        _depreciationCost +
        _operationalCost +
        _laborCost +
        _developmentCost +
        _otherCosts,
  );

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final image = product['original_image_url']?.toString().isNotEmpty == true
        ? product['original_image_url'].toString()
        : product['image_url']?.toString() ?? '';
    final model3mfUrl = product['model_3mf_url']?.toString().trim() ?? '';
    final materials = _list(product['materials']);
    final additionalCosts = _list(product['other_costs_list']);
    final salePrice = asDouble(product['suggested_price']);
    final grossProfit = salePrice - _totalCost;
    final profitPercent = salePrice <= 0 ? 0.0 : grossProfit / salePrice * 100;

    return LegacyModalShell(
      title: 'Detalhes do Produto',
      maxWidth: 760,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Fechar'),
        ),
        const SizedBox(width: 10),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, true),
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: const Text('Editar'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (image.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: Image.network(
                  image,
                  width: double.infinity,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const _ImagePlaceholder(),
                ),
              ),
            ),
            const SizedBox(height: 18),
          ],
          Text(
            product['name']?.toString() ?? 'Produto',
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            _text(product['category'], 'Sem categoria'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if ((product['description']?.toString() ?? '').isNotEmpty) ...[
            const SizedBox(height: 16),
            _Section(
              title: 'Descrição',
              child: Text(product['description'].toString()),
            ),
          ],
          const SizedBox(height: 16),
          _Section(
            title: 'Informações do produto',
            child: Column(
              children: [
                _Row(label: 'SKU', value: _text(product['sku'])),
                _Row(
                  label: 'Peso',
                  value:
                      '${formatNumber(product['weight_grams'])} g${_isTableMode ? ' por peça' : ''}',
                ),
                _Row(
                  label: 'Tempo de impressão',
                  value:
                      '${_formatDuration(_printHours * 60)}${_isTableMode ? ' por peça' : ''}',
                ),
                if (_isTableMode) ...[
                  _Row(label: 'Modo de produção', value: 'Por mesa'),
                  _Row(
                    label: 'Peças por mesa',
                    value: '${formatNumber(_piecesPerTable)} un',
                  ),
                  _Row(
                    label: 'Material por mesa',
                    value: '${formatNumber(_tableWeightGrams)} g',
                  ),
                  _Row(
                    label: 'Tempo por mesa',
                    value: _formatDuration(_tableTimeMinutes),
                  ),
                ],
                _Row(label: 'Equipamento', value: _text(_equipment?['name'])),
                _Row(
                  label: 'Estoque',
                  value: '${formatNumber(product['stock_quantity'])} un',
                  divider: false,
                ),
              ],
            ),
          ),
          if (model3mfUrl.isNotEmpty) ...[
            const SizedBox(height: 16),
            _Section(
              title: 'Modelo 3D',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Arquivo 3MF anexado a este produto.'),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _openModelFile(model3mfUrl),
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: const Text('Baixar 3MF'),
                      ),
                      FilledButton.icon(
                        onPressed: () => _open3dViewer(model3mfUrl),
                        icon: const Icon(Icons.view_in_ar_outlined, size: 18),
                        label: const Text('Visualizar em 3D'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          _Section(
            title: 'Custos e resultado',
            child: Column(
              children: [
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Custos')),
                    ButtonSegment(value: 1, label: Text('Análise financeira')),
                  ],
                  selected: {_selectedTab},
                  onSelectionChanged: (value) {
                    setState(() => _selectedTab = value.first);
                  },
                ),
                const SizedBox(height: 14),
                if (_selectedTab == 0)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _CostBreakdown(
                        values: [
                          ('Materiais', _materialsCost),
                          ('Energia', _energyCost),
                          ('Depreciação', _depreciationCost),
                          ('Custo operacional', _operationalCost),
                          ('Mão de obra', _laborCost),
                          ('Desenvolvimento', _developmentCost),
                          ('Outros custos', _otherCosts),
                        ],
                        total: _totalCost,
                      ),
                      if (widget.product['energy_consumption_kwh'] != null &&
                          widget.product['energy_rate_per_kwh'] != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            '${NumberFormat('0.0000', 'pt_BR').format(asDouble(widget.product['energy_consumption_kwh']))} kWh × R\$ ${NumberFormat('0.00000', 'pt_BR').format(asDouble(widget.product['energy_rate_per_kwh']))}/kWh • ${widget.product['energy_source'] ?? 'tarifa salva na precificação'}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
                  )
                else
                  _FinancialSummary(
                    salePrice: salePrice,
                    totalCost: _totalCost,
                    grossProfit: grossProfit,
                    profitPercent: profitPercent,
                  ),
              ],
            ),
          ),
          if (_isTableMode) ...[
            const SizedBox(height: 16),
            _Section(
              title: 'Valores por peça e por mesa',
              child: Column(
                children: [
                  _Row(label: 'Custo por peça', value: formatMoney(_totalCost)),
                  _Row(
                    label: 'Custo da mesa',
                    value: formatMoney(_tableTotalCost),
                  ),
                  _Row(
                    label: 'Preço de venda por peça',
                    value: formatMoney(salePrice),
                  ),
                  _Row(
                    label: 'Preço de venda da mesa',
                    value: formatMoney(_tableSalePrice),
                    divider: false,
                  ),
                ],
              ),
            ),
          ],
          if (materials.isNotEmpty) ...[
            const SizedBox(height: 16),
            _Section(
              title: _isTableMode ? 'Materiais por peça' : 'Materiais',
              child: Column(
                children: materials.indexed.map((entry) {
                  final item = entry.$2;
                  return _Row(
                    label: _text(item['supply_name'], 'Material'),
                    value:
                        '${formatNumber(item['quantity'])} ${item['unit'] ?? ''}  •  ${formatMoney(item['total_cost'])}',
                    divider: entry.$1 < materials.length - 1,
                  );
                }).toList(),
              ),
            ),
          ],
          if (additionalCosts.isNotEmpty) ...[
            const SizedBox(height: 16),
            _Section(
              title: 'Outros custos',
              child: Column(
                children: additionalCosts.indexed.map((entry) {
                  final item = entry.$2;
                  return _Row(
                    label: _text(item['description'], 'Custo'),
                    value: formatMoney(item['value']),
                    divider: entry.$1 < additionalCosts.length - 1,
                  );
                }).toList(),
              ),
            ),
          ],
          const SizedBox(height: 16),
          _PriceCard(
            label: _isTableMode
                ? 'Preço por peça sem marketplace'
                : 'Preço sem marketplace',
            value: formatMoney(salePrice),
            color: Colors.green,
          ),
          if (asDouble(product['marketplace_price']) > 0) ...[
            const SizedBox(height: 8),
            _PriceCard(
              label: 'Preço com marketplace',
              value: formatMoney(product['marketplace_price']),
              color: Colors.blue,
            ),
          ],
          ..._marketplacePriceCards(product, salePrice),
          const SizedBox(height: 10),
          _Row(
            label: 'Margem de lucro',
            value: '${asDouble(product['margin_percent']).toStringAsFixed(2)}%',
            divider: false,
          ),
        ],
      ),
    );
  }

  List<Widget> _marketplacePriceCards(
    Map<String, dynamic> product,
    double salePrice,
  ) {
    final selectedIds = product['marketplace_fee_ids'] is List
        ? (product['marketplace_fee_ids'] as List)
              .map((value) => value.toString())
              .toSet()
        : <String>{};
    final fees = widget.marketplaceFees
        .where((fee) => selectedIds.contains(fee['id']?.toString()))
        .toList();
    if (fees.isEmpty) return const [];
    return [
      const SizedBox(height: 14),
      const Text(
        'Preços por marketplace',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      ...fees.map((fee) {
        final calculation = calculateMarketplaceFee(fee, salePrice);
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _PriceCard(
            label:
                '${marketplaceFeeLabel(fee)} • taxa ${formatMoney(calculation.feeAmount)}',
            value: formatMoney(calculation.finalPrice),
            color: Colors.blue,
          ),
        );
      }),
    ];
  }
}

String _text(Object? value, [String fallback = '—']) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? fallback : text;
}

String _formatDuration(double totalMinutes) {
  final minutes = totalMinutes.round().clamp(0, 100000000);
  final hours = minutes ~/ 60;
  final remainingMinutes = minutes % 60;
  if (hours == 0) return '$remainingMinutes min';
  if (remainingMinutes == 0) return '${hours}h';
  return '${hours}h ${remainingMinutes}min';
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: Center(
      child: Icon(
        Icons.inventory_2_outlined,
        size: 48,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.divider = true});

  final String label;
  final String value;
  final bool divider;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9),
    decoration: BoxDecoration(
      border: divider
          ? Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            )
          : null,
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ),
      ],
    ),
  );
}

class _CostBreakdown extends StatelessWidget {
  const _CostBreakdown({required this.values, required this.total});

  final List<(String, double)> values;
  final double total;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ...values.map(
        (entry) => _Row(label: entry.$1, value: formatMoney(entry.$2)),
      ),
      _Row(label: 'Custo total', value: formatMoney(total), divider: false),
    ],
  );
}

class _FinancialSummary extends StatelessWidget {
  const _FinancialSummary({
    required this.salePrice,
    required this.totalCost,
    required this.grossProfit,
    required this.profitPercent,
  });

  final double salePrice;
  final double totalCost;
  final double grossProfit;
  final double profitPercent;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth >= 560
          ? (constraints.maxWidth - 20) / 3
          : constraints.maxWidth;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          _SummaryCard(
            width: width,
            label: 'Preço de venda',
            value: formatMoney(salePrice),
            color: Colors.green,
          ),
          _SummaryCard(
            width: width,
            label: 'Custo total',
            value: formatMoney(totalCost),
            color: Colors.orange,
          ),
          _SummaryCard(
            width: width,
            label: 'Lucro bruto',
            value: formatMoney(grossProfit),
            secondary: '${profitPercent.toStringAsFixed(2)}%',
            color: Theme.of(context).colorScheme.primary,
          ),
        ],
      );
    },
  );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.width,
    required this.label,
    required this.value,
    required this.color,
    this.secondary,
  });

  final double width;
  final String label;
  final String value;
  final Color color;
  final String? secondary;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        if (secondary != null)
          Text(
            secondary!,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    ),
  );
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      border: Border.all(color: color.withValues(alpha: .25)),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    ),
  );
}
