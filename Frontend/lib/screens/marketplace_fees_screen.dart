import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/calculations.dart';
import '../core/formatters.dart';
import '../widgets/feedback.dart';
import '../widgets/record_action_menu.dart';
import '../widgets/legacy_form.dart';
import '../widgets/responsive_page_header.dart';

class MarketplaceFeesScreen extends StatefulWidget {
  const MarketplaceFeesScreen({super.key, required this.api, this.onClose});

  final ApiClient api;
  final VoidCallback? onClose;

  /// Formulário reutilizável para atalhos de criação de taxa.
  static Future<Map<String, dynamic>?> showFeeForm(
    BuildContext context, {
    Map<String, dynamic>? initial,
  }) => showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _FeeDialog(initial: initial),
  );

  /// Abre a gestão de taxas no mesmo padrão de modal usado no cadastro.
  static Future<void> showManager(BuildContext context, {required ApiClient api}) =>
      showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: SizedBox(
            width: 1000,
            height: 700,
            child: MarketplaceFeesScreen(
              api: api,
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        ),
      );

  @override
  State<MarketplaceFeesScreen> createState() => _MarketplaceFeesScreenState();
}

class _MarketplaceFeesScreenState extends State<MarketplaceFeesScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _hasLoaded = false;
  String _expandedId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final items = await widget.api.list('MarketplaceFee');
      if (mounted) setState(() => _items = items);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted)
        setState(() {
          _loading = false;
          _hasLoaded = true;
        });
    }
  }

  Future<void> _open([Map<String, dynamic>? item]) async {
    final values = await MarketplaceFeesScreen.showFeeForm(
      context,
      initial: item,
    );
    if (values == null || !mounted) return;
    try {
      if (item == null) {
        await widget.api.createEntity('MarketplaceFee', values);
      } else {
        await widget.api.updateEntity(
          'MarketplaceFee',
          item['id'].toString(),
          values,
        );
      }
      if (mounted) showSuccess(context, 'Taxa salva com sucesso.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Excluir marketplace?'),
        content: Text(
          'Deseja excluir ${marketplaceFeeLabel(item)} e todas as suas faixas de taxa? '
          'Os produtos vinculados não serão excluídos.',
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: destructiveFilledButtonStyle(context),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.deleteEntity('MarketplaceFee', item['id'].toString());
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(constraints.maxWidth < 600 ? 16 : 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ResponsivePageHeader(
                    icon: Icons.storefront_outlined,
                    title: 'Taxas de Marketplace',
                    description:
                        'Cadastre taxas e comissões por faixa de valor dos marketplaces.',
                    actions: [
                      FilledButton.icon(
                        onPressed: () => _open(),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Nova Taxa'),
                      ),
                      if (widget.onClose != null)
                        IconButton(
                          onPressed: widget.onClose,
                          icon: const Icon(Icons.close),
                          tooltip: 'Fechar',
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (_loading)
                    const SizedBox(
                      height: 300,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_items.isEmpty)
                    _empty()
                  else
                    _grid(),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _empty() => SizedBox(
    height: 300,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.storefront_outlined, size: 40),
          const SizedBox(height: 10),
          const Text('Nenhuma taxa cadastrada'),
          const Text(
            'Cadastre as taxas dos marketplaces para usar na calculadora.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _open(),
            child: const Text('Nova Taxa'),
          ),
        ],
      ),
    ),
  );

  Widget _grid() => LayoutBuilder(
    builder: (context, grid) {
      final columns = grid.maxWidth >= 900
          ? 3
          : grid.maxWidth >= 560
          ? 2
          : 1;
      final width = (grid.maxWidth - (columns - 1) * 14) / columns;
      return Wrap(
        spacing: 14,
        runSpacing: 14,
        children: _items
            .map((fee) => SizedBox(width: width, child: _card(fee)))
            .toList(),
      );
    },
  );

  Widget _card(Map<String, dynamic> fee) {
    final tiers = fee['fee_tiers'] is List
        ? fee['fee_tiers'] as List
        : const [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const CircleAvatar(
                  child: Icon(Icons.storefront_outlined, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        marketplaceFeeLabel(fee),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Text(
                        'Comissão e custos de venda',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  onSelected: (value) =>
                      value == 'edit' ? _open(fee) : _delete(fee),
                  itemBuilder: (_) => const [
                    EditRecordMenuItem(),
                    DeleteRecordMenuItem(),
                  ],
                ),
              ],
            ),
            const Divider(height: 26),
            Row(
              children: [
                Expanded(
                  child: _value(
                    'Percentual',
                    '${asDouble(fee['percentage']).toStringAsFixed(2)}%',
                  ),
                ),
                Expanded(
                  child: _value(
                    'Valor fixo',
                    formatMoney(asDouble(fee['fixed_value'])),
                  ),
                ),
              ],
            ),
            if (tiers.isNotEmpty) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => setState(() {
                  final id = fee['id']?.toString() ?? '';
                  _expandedId = _expandedId == id ? '' : id;
                }),
                icon: const Icon(Icons.layers_outlined, size: 15),
                label: Text('${tiers.length} faixa(s) de taxa'),
              ),
              if (_expandedId == fee['id']?.toString())
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    children: tiers.whereType<Map>().map((tier) {
                      final max = asDouble(tier['max_value']);
                      final fixed = asDouble(tier['fixed_value']);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${formatMoney(asDouble(tier['min_value']))} – ${max <= 0 ? '∞' : formatMoney(max)}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                            Text(
                              '${asDouble(tier['percentage']).toStringAsFixed(2)}% + ${formatMoney(fixed)}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  fee['active'] == false
                      ? Icons.pause_circle_outline
                      : Icons.check_circle_outline,
                  size: 15,
                  color: fee['active'] == false ? Colors.orange : Colors.green,
                ),
                const SizedBox(width: 5),
                Text(
                  fee['active'] == false ? 'Inativa' : 'Ativa',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _delete(fee),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Excluir marketplace'),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _value(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 11)),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
    ],
  );
}

class _FeeDialog extends StatefulWidget {
  const _FeeDialog({this.initial});
  final Map<String, dynamic>? initial;
  @override
  State<_FeeDialog> createState() => _FeeDialogState();
}

class _FeeDialogState extends State<_FeeDialog> {
  static const _marketplaces = [
    'Mercado Livre',
    'Shopee',
    'Amazon',
    'Magalu',
    'Etsy',
    'OLX',
    'Outro',
  ];

  final _percentage = TextEditingController();
  final _fixed = TextEditingController();
  final _customMarketplace = TextEditingController();
  late String _marketplaceSelection;
  late bool _active;
  late List<Map<String, TextEditingController>> _tiers;

  @override
  void initState() {
    super.initState();
    final item = widget.initial ?? const <String, dynamic>{};
    _percentage.text = item['percentage']?.toString() ?? '0';
    _fixed.text = item['fixed_value']?.toString() ?? '0';
    final savedMarketplace = item['marketplace']?.toString().trim().isNotEmpty == true
        ? item['marketplace'].toString().trim()
        : 'Mercado Livre';
    _marketplaceSelection = _marketplaces.contains(savedMarketplace)
        ? savedMarketplace
        : 'Outro';
    if (_marketplaceSelection == 'Outro' && savedMarketplace != 'Outro') {
      _customMarketplace.text = savedMarketplace;
    }
    _active = item['active'] != false;
    final raw = item['fee_tiers'] is List
        ? item['fee_tiers'] as List
        : const [];
    _tiers = raw.whereType<Map>().map(_tierFromMap).toList();
  }

  Map<String, TextEditingController> _tierFromMap(Map tier) => {
    'min': TextEditingController(text: tier['min_value']?.toString() ?? '0'),
    'max': TextEditingController(text: tier['max_value']?.toString() ?? '0'),
    'percentage': TextEditingController(
      text: tier['percentage']?.toString() ?? '0',
    ),
    'fixed': TextEditingController(
      text: tier['fixed_value']?.toString() ?? '0',
    ),
  };

  @override
  void dispose() {
    _percentage.dispose();
    _fixed.dispose();
    _customMarketplace.dispose();
    for (final tier in _tiers) {
      for (final controller in tier.values) {
        controller.dispose();
      }
    }
    super.dispose();
  }

  void _addTier() => setState(() => _tiers.add(_tierFromMap(const {})));
  void _remove(int index) {
    final tier = _tiers.removeAt(index);
    for (final controller in tier.values) {
      controller.dispose();
    }
    setState(() {});
  }

  void _save() {
    final marketplace = _marketplaceSelection == 'Outro'
        ? _customMarketplace.text.trim().toUpperCase()
        : _marketplaceSelection;
    if (marketplace.isEmpty || marketplace == 'Outro') {
      showError(context, 'Informe o nome do marketplace.');
      return;
    }
    final percentage = asDouble(_percentage.text);
    final fixedValue = asDouble(_fixed.text);
    if (percentage < 0 || percentage > 100 || fixedValue < 0) {
      showError(context, 'O percentual padrão deve estar entre 0 e 100.');
      return;
    }
    final tiers = <Map<String, dynamic>>[];
    for (var index = 0; index < _tiers.length; index++) {
      final tier = _tiers[index];
      final min = asDouble(tier['min']!.text);
      final max = asDouble(tier['max']!.text);
      final tierPercentage = asDouble(tier['percentage']!.text);
      final tierFixed = asDouble(tier['fixed']!.text);
      if (min < 0 || max < 0 || tierFixed < 0 || (max > 0 && max < min)) {
        showError(context, 'Confira os valores da faixa ${index + 1}.');
        return;
      }
      if (tierPercentage < 0 || tierPercentage > 100) {
        showError(
          context,
          'O percentual da faixa ${index + 1} deve estar entre 0 e 100.',
        );
        return;
      }
      tiers.add({
        'min_value': round2(min),
        'max_value': round2(max),
        'percentage': round2(tierPercentage),
        'fixed_value': round2(tierFixed),
      });
    }
    tiers.sort(
      (a, b) => asDouble(a['min_value']).compareTo(asDouble(b['min_value'])),
    );
    for (var index = 1; index < tiers.length; index++) {
      final previousMax = asDouble(tiers[index - 1]['max_value']);
      final currentMin = asDouble(tiers[index]['min_value']);
      if (previousMax == 0 || currentMin <= previousMax) {
        showError(
          context,
          'As faixas não podem se sobrepor. Ajuste os limites informados.',
        );
        return;
      }
    }
    Navigator.pop(context, {
      'marketplace': marketplace,
      'percentage': round2(percentage),
      'fixed_value': round2(fixedValue),
      'fee_tiers': tiers,
      'active': _active,
    });
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null ? 'Nova Taxa de Marketplace' : 'Editar Taxa',
    maxWidth: 660,
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      const SizedBox(width: 8),
      FilledButton(onPressed: _save, child: const Text('Salvar')),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledField(
          label: 'Marketplace',
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _marketplaceSelection,
            items: _marketplaces
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text(value)),
                    )
                    .toList(),
            onChanged: (value) => setState(
              () => _marketplaceSelection = value ?? 'Outro',
            ),
          ),
        ),
        if (_marketplaceSelection == 'Outro') ...[
          const SizedBox(height: 14),
          LabeledField(
            label: 'Nome do marketplace',
            required: true,
            child: TextField(
              controller: _customMarketplace,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: const [UpperCaseTextFormatter()],
              decoration: const InputDecoration(
                hintText: 'EX.: SHEIN, TIKTOK SHOP',
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        FormSection(
          title: 'Taxa Padrão',
          description:
              'Usada quando não há faixas ou o valor não se encaixa em nenhuma.',
          child: Row(
            children: [
              Expanded(
                child: LabeledField(
                  label: 'Percentual (%)',
                  child: TextField(
                    controller: _percentage,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(suffixText: '%'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LabeledField(
                  label: 'Valor fixo (R\$)',
                  child: MoneyField(controller: _fixed),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Faixas de Taxa por Valor',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Comissões diferentes por faixa de preço do produto.',
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: _addTier,
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Adicionar Faixa'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_tiers.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'Nenhuma faixa adicionada. A taxa padrão será usada para todos os valores.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12),
            ),
          ),
        ..._tiers.indexed.map((entry) => _tierCard(entry.$1, entry.$2)),
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Taxa ativa', style: TextStyle(fontSize: 14)),
          value: _active,
          onChanged: (value) => setState(() => _active = value ?? true),
        ),
      ],
    ),
  );

  Widget _tierCard(int index, Map<String, TextEditingController> tier) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                'Faixa ${index + 1}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => _remove(index),
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: LabeledField(
                  label: 'De (R\$)',
                  child: MoneyField(controller: tier['min']!),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: LabeledField(
                  label: 'Até (R\$)',
                  child: MoneyField(controller: tier['max']!),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: LabeledField(
                  label: '%',
                  child: TextField(
                    controller: tier['percentage'],
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(suffixText: '%'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: LabeledField(
                  label: 'Fixo (R\$)',
                  child: MoneyField(controller: tier['fixed']!),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
