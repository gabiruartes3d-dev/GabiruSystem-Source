import 'package:flutter/material.dart';

import '../core/calculations.dart';
import '../core/formatters.dart';
import 'app_search_field.dart';
import 'legacy_form.dart';

class OrderWizardDialog extends StatefulWidget {
  const OrderWizardDialog({
    super.key,
    required this.products,
    required this.equipments,
    required this.clients,
    this.initial,
  });

  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> equipments;
  final List<Map<String, dynamic>> clients;
  final Map<String, dynamic>? initial;

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required List<Map<String, dynamic>> products,
    required List<Map<String, dynamic>> equipments,
    required List<Map<String, dynamic>> clients,
    Map<String, dynamic>? initial,
  }) => showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => OrderWizardDialog(
      products: products,
      equipments: equipments,
      clients: clients,
      initial: initial,
    ),
  );

  @override
  State<OrderWizardDialog> createState() => _OrderWizardDialogState();
}

class _OrderWizardDialogState extends State<OrderWizardDialog> {
  static const _steps = ['Básico', 'Campos', 'Arquivos', 'Resumo'];
  final _formKey = GlobalKey<FormState>();
  final _quantity = TextEditingController(text: '1');
  final _customPrintTime = TextEditingController();
  final _customUnitPrice = TextEditingController();
  final _deadline = TextEditingController();
  final _deadlineTime = TextEditingController(text: '18:00');
  final _estimatedProductionHours = TextEditingController();
  final _estimatedProductionMinutes = TextEditingController();
  final _safetyMarginHours = TextEditingController(text: '3');
  final _notes = TextEditingController();
  final _fieldName = TextEditingController();
  final _fieldValue = TextEditingController();
  final _fileName = TextEditingController();
  final _fileUrl = TextEditingController();
  final _extraQuantity = TextEditingController(text: '1');
  String _productId = '';
  String _equipmentId = '';
  String _clientId = '';
  String _extraProductId = '';
  String _priority = 'normal';
  int _step = 0;
  late List<Map<String, dynamic>> _customFields;
  late List<Map<String, dynamic>> _files;
  late List<Map<String, dynamic>> _extraItems;

  @override
  void initState() {
    super.initState();
    final item = widget.initial ?? const <String, dynamic>{};
    _productId = item['product_id']?.toString() ?? '';
    _equipmentId = item['equipment_id']?.toString() ?? '';
    _clientId = item['client_id']?.toString() ?? '';
    _priority = item['priority']?.toString() ?? 'normal';
    _quantity.text = item['quantity']?.toString() ?? '1';
    _customPrintTime.text = item['print_time_hours']?.toString() ?? '0';
    _customUnitPrice.text = item['unit_price']?.toString() ?? '0';
    _deadline.text = formatDateInput(item['deadline']);
    _deadlineTime.text = item['deadline_time']?.toString() ?? '18:00';
    final manualMinutes = asDouble(
      item['estimated_production_minutes_manual'],
    ).round();
    _estimatedProductionHours.text = manualMinutes > 0
        ? '${manualMinutes ~/ 60}'
        : '';
    _estimatedProductionMinutes.text = manualMinutes > 0
        ? '${manualMinutes.remainder(60)}'
        : '';
    _safetyMarginHours.text =
        (asDouble(item['safety_margin_minutes']) > 0
                ? asDouble(item['safety_margin_minutes']) / 60
                : 3)
            .toStringAsFixed(0);
    _notes.text = item['notes']?.toString() ?? '';
    _customFields = _mapList(item['custom_fields']);
    _files = _mapList(item['files']);
    final savedItems = _mapList(item['items']);
    _extraItems = savedItems
        .where((entry) => entry['product_id']?.toString() != _productId)
        .toList();
    for (final controller in [_quantity, _customPrintTime, _customUnitPrice]) {
      controller.addListener(_refresh);
    }
  }

  static List<Map<String, dynamic>> _mapList(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : [];

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final controller in [
      _quantity,
      _customPrintTime,
      _customUnitPrice,
      _deadline,
      _deadlineTime,
      _estimatedProductionHours,
      _estimatedProductionMinutes,
      _safetyMarginHours,
      _notes,
      _fieldName,
      _fieldValue,
      _fileName,
      _fileUrl,
      _extraQuantity,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic>? _find(List<Map<String, dynamic>> items, String id) =>
      items.where((item) => item['id']?.toString() == id).firstOrNull;

  Map<String, dynamic>? get _product => _find(widget.products, _productId);
  Map<String, dynamic>? get _equipment =>
      _find(widget.equipments, _equipmentId);
  Map<String, dynamic>? get _client => _find(widget.clients, _clientId);
  double get _qty => asDouble(_quantity.text).clamp(1, double.infinity);
  double get _printHours => asDouble(_customPrintTime.text) > 0
      ? asDouble(_customPrintTime.text)
      : asDouble(_product?['print_time_hours']);
  int get _manualProductionMinutes =>
      (asDouble(_estimatedProductionHours.text) * 60 +
              asDouble(_estimatedProductionMinutes.text))
          .round();
  double get _unitPrice => asDouble(_customUnitPrice.text) > 0
      ? asDouble(_customUnitPrice.text)
      : asDouble(_product?['suggested_price']);
  List<Map<String, dynamic>> get _plannedItems => [
    if (_product != null)
      {
        'product_id': _productId,
        'product_name': _product?['name'] ?? '',
        'quantity': _qty,
        'production_time_mode':
            _product?['production_time_mode']?.toString() ?? 'unit',
        'production_time_minutes': asDouble(
          _product?['production_time_minutes'],
        ).round(),
        'batch_time_minutes': asDouble(_product?['batch_time_minutes']).round(),
        'batch_quantity': asDouble(
          _product?['batch_quantity'],
        ).clamp(1, 100000),
        'print_time_hours': _printHours,
      },
    ..._extraItems,
  ];

  Map<String, dynamic>? _productForItem(Map<String, dynamic> item) =>
      _find(widget.products, item['product_id']?.toString() ?? '');

  double _productionHoursForItem(
    Map<String, dynamic> item,
    Map<String, dynamic>? product,
  ) {
    final quantity = asDouble(item['quantity']).clamp(1, double.infinity);
    final mode =
        item['production_time_mode']?.toString() ??
        product?['production_time_mode']?.toString() ??
        'unit';
    final unitHours = asDouble(item['print_time_hours']) > 0
        ? asDouble(item['print_time_hours'])
        : asDouble(product?['print_time_hours']);
    if (mode == 'batch') {
      final piecesPerTable = asDouble(
        item['batch_quantity'] ?? product?['batch_quantity'],
      ).clamp(1, 100000);
      final tableMinutes = asDouble(
        item['batch_time_minutes'] ?? product?['batch_time_minutes'],
      );
      final tableHours = tableMinutes > 0
          ? tableMinutes / 60
          : unitHours * piecesPerTable;
      return (quantity / piecesPerTable).ceil() * tableHours;
    }
    if (mode == 'manual' || mode == 'order') return unitHours;
    return unitHours * quantity;
  }

  double get _materialCost => round2(
    _plannedItems.fold<double>(0, (sum, item) {
      final product = _productForItem(item);
      return sum +
          asDouble(product?['total_material_cost']) *
              asDouble(item['quantity']).clamp(1, double.infinity);
    }),
  );
  double get _energyCost => _plannedItems.isEmpty || _equipment == null
      ? 0
      : _plannedItems.fold<double>(0, (sum, item) {
          final product = _productForItem(item);
          final hours = _productionHoursForItem(item, product);
          final rate = asDouble(product?['energy_rate_per_kwh']) > 0
              ? asDouble(product?['energy_rate_per_kwh'])
              : asDouble(_equipment?['energy_cost_per_kwh']);
          return sum +
              asDouble(_equipment?['power_watts']) / 1000 * hours * rate;
        });
  double get _depreciationCost {
    if (_product == null || _equipment == null) return 0;
    final life = asDouble(_equipment?['estimated_lifespan_hours']);
    if (life <= 0) return 0;
    return round2(
      _plannedItems.fold<double>(0, (sum, item) {
        final product = _productForItem(item);
        final hours = _productionHoursForItem(item, product);
        return sum + asDouble(_equipment?['purchase_value']) / life * hours;
      }),
    );
  }

  double get _totalCost => _materialCost + _energyCost + _depreciationCost;
  double get _totalPrice => round2(
    _unitPrice * _qty +
        _extraItems.fold<double>(0, (sum, item) {
          final product = _productForItem(item);
          return sum +
              asDouble(product?['suggested_price']) *
                  asDouble(item['quantity']).clamp(1, double.infinity);
        }),
  );
  double get _profitMargin => markupPercentage(_totalCost, _totalPrice);

  void _next() {
    if (_step == 0 && !_formKey.currentState!.validate()) return;
    setState(() => _step++);
  }

  void _save() {
    if (_product == null) {
      setState(() => _step = 0);
      return;
    }
    Navigator.pop(context, {
      'product_id': _productId,
      'product_name': _product?['name'] ?? '',
      'product_image': _product?['image_url'] ?? '',
      'quantity': _qty,
      'items': _plannedItems,
      'priority': _priority,
      'equipment_id': _equipmentId,
      'equipment_name': _equipment?['name'] ?? '',
      'client_id': _clientId,
      'client_name': _client?['name'] ?? '',
      'custom_fields': _customFields,
      'notes': _notes.text.trim(),
      'files': _files,
      'status': widget.initial?['status'] ?? 'new',
      'deadline': isoDate(_deadline.text),
      'deadline_time': _deadlineTime.text,
      'unit_cost': round2(_totalCost / _qty),
      'unit_price': round2(_unitPrice),
      'total_cost': _totalCost,
      'total_price': _totalPrice,
      'profit_margin': _profitMargin,
      'print_time_hours': _printHours,
      'production_time_minutes': asDouble(
        _product?['production_time_minutes'],
      ).round(),
      'production_time_mode':
          _product?['production_time_mode']?.toString() ?? 'unit',
      'batch_time_minutes': asDouble(_product?['batch_time_minutes']).round(),
      'batch_quantity': asDouble(_product?['batch_quantity']).clamp(1, 100000),
      'estimated_production_minutes_manual': _manualProductionMinutes,
      'safety_margin_minutes': (asDouble(_safetyMarginHours.text) * 60).round(),
      if (widget.initial?['order_number'] != null)
        'order_number': widget.initial!['order_number'],
    });
  }

  Future<void> _pickDeadline() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: parseDate(_deadline.text) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      _deadline.text = formatDateInput(selected);
    }
  }

  Future<void> _pickDeadlineTime() async {
    final parts = _deadlineTime.text.split(':');
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 18,
        minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      ),
    );
    if (selected != null) {
      _deadlineTime.text =
          '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
    }
  }

  void _addField() {
    if (_fieldName.text.trim().isEmpty) return;
    setState(() {
      _customFields.add({
        'key': _fieldName.text.trim(),
        'value': _fieldValue.text.trim(),
      });
      _fieldName.clear();
      _fieldValue.clear();
    });
  }

  void _addFile() {
    if (_fileUrl.text.trim().isEmpty) return;
    setState(() {
      _files.add({
        'name': _fileName.text.trim().isEmpty
            ? 'Arquivo'
            : _fileName.text.trim(),
        'url': _fileUrl.text.trim(),
      });
      _fileName.clear();
      _fileUrl.clear();
    });
  }

  void _addExtraProduct() {
    final product = _find(widget.products, _extraProductId);
    final quantity = asDouble(_extraQuantity.text).clamp(1, 100000);
    if (product == null || _extraProductId == _productId) return;
    setState(() {
      _extraItems.add({
        'product_id': _extraProductId,
        'product_name': product['name'] ?? '',
        'quantity': quantity,
        'production_time_mode':
            product['production_time_mode']?.toString() ?? 'unit',
        'production_time_minutes': asDouble(
          product['production_time_minutes'],
        ).round(),
        'batch_time_minutes': asDouble(product['batch_time_minutes']).round(),
        'batch_quantity': asDouble(product['batch_quantity']).clamp(1, 100000),
        'print_time_hours': asDouble(product['print_time_hours']),
      });
      _extraProductId = '';
      _extraQuantity.text = '1';
    });
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null
        ? 'Nova Ordem de Produção'
        : 'Editar Ordem de Produção',
    maxWidth: 720,
    onSubmit: _save,
    onNext: _step < _steps.length - 1 ? _next : _save,
    onPrevious: _step > 0 ? () => setState(() => _step--) : null,
    actions: [
      if (_step > 0)
        OutlinedButton(
          onPressed: () => setState(() => _step--),
          child: const Text('Voltar'),
        ),
      const Spacer(),
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      const SizedBox(width: 10),
      if (_step < _steps.length - 1)
        FilledButton(onPressed: _next, child: const Text('Próximo'))
      else
        FilledButton(
          onPressed: _save,
          child: Text(widget.initial == null ? 'Criar Ordem' : 'Salvar'),
        ),
    ],
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LegacyStepIndicator(
            labels: _steps,
            current: _step,
            onSelected: (value) => setState(() => _step = value),
          ),
          const SizedBox(height: 26),
          switch (_step) {
            0 => _basic(),
            1 => _fields(),
            2 => _attachments(),
            _ => _summary(),
          },
        ],
      ),
    ),
  );

  Widget _basic() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabeledField(
        label: 'Produto',
        required: true,
        child: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _productId,
          decoration: const InputDecoration(
            hintText: 'Selecione um produto...',
          ),
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('Selecione um produto...'),
            ),
            ...widget.products.map(
              (item) => DropdownMenuItem(
                value: item['id']?.toString() ?? '',
                child: Text(item['name']?.toString() ?? 'Produto'),
              ),
            ),
          ],
          onChanged: (value) {
            setState(() => _productId = value ?? '');
            final product = _product;
            if (product != null) {
              _customPrintTime.text = asDouble(
                product['print_time_hours'],
              ).toString();
              _customUnitPrice.text = asDouble(
                product['suggested_price'],
              ).toString();
            }
          },
          validator: (value) =>
              value?.isEmpty == true ? 'Selecione um produto.' : null,
        ),
      ),
      const SizedBox(height: 16),
      LabeledField(
        label: 'Equipamento',
        child: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _equipmentId,
          items: [
            const DropdownMenuItem(
              value: '',
              child: Text('Sem equipamento definido'),
            ),
            ...widget.equipments.map(
              (item) => DropdownMenuItem(
                value: item['id']?.toString() ?? '',
                child: Text(item['name']?.toString() ?? 'Equipamento'),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _equipmentId = value ?? ''),
        ),
      ),
      const SizedBox(height: 16),
      LabeledField(
        label: 'Prioridade',
        child: DropdownButtonFormField<String>(
          initialValue: _priority,
          items: const [
            DropdownMenuItem(value: 'low', child: Text('Baixa')),
            DropdownMenuItem(value: 'normal', child: Text('Normal')),
            DropdownMenuItem(value: 'high', child: Text('Alta')),
            DropdownMenuItem(value: 'urgent', child: Text('Urgente')),
          ],
          onChanged: (value) => setState(() => _priority = value ?? 'normal'),
        ),
      ),
      const SizedBox(height: 16),
      FormSection(
        title: 'Outros produtos na mesma ordem',
        description:
            'Agrupe produtos do mesmo pedido para calcular tempo, custo e ocupação das impressoras.',
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: constraints.maxWidth < 520
                        ? constraints.maxWidth
                        : constraints.maxWidth - 174,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _extraProductId,
                      decoration: const InputDecoration(
                        labelText: 'Produto adicional',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('Selecione...'),
                        ),
                        ...widget.products
                            .where(
                              (item) => item['id']?.toString() != _productId,
                            )
                            .map(
                              (item) => DropdownMenuItem(
                                value: item['id']?.toString() ?? '',
                                child: Text(
                                  item['name']?.toString() ?? 'Produto',
                                ),
                              ),
                            ),
                      ],
                      onChanged: (value) =>
                          setState(() => _extraProductId = value ?? ''),
                    ),
                  ),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _extraQuantity,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Qtd.'),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'Adicionar produto',
                    onPressed: _addExtraProduct,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
            ..._extraItems.indexed.map(
              (entry) => ListTile(
                dense: true,
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(entry.$2['product_name']?.toString() ?? 'Produto'),
                subtitle: Text(
                  '${asDouble(entry.$2['quantity']).toStringAsFixed(0)} unidade(s)',
                ),
                trailing: IconButton(
                  onPressed: () =>
                      setState(() => _extraItems.removeAt(entry.$1)),
                  icon: const Icon(Icons.delete_outline),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          SizedBox(
            width: 160,
            child: LabeledField(
              label: 'Quantidade',
              child: TextFormField(
                controller: _quantity,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(hintText: '1'),
              ),
            ),
          ),
          SizedBox(
            width: 210,
            child: LabeledField(
              label: 'Prazo',
              child: TextFormField(
                controller: _deadline,
                readOnly: true,
                onTap: _pickDeadline,
                decoration: const InputDecoration(
                  suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                  hintText: 'dd/mm/aaaa',
                ),
              ),
            ),
          ),
          SizedBox(
            width: 150,
            child: LabeledField(
              label: 'Hora da entrega',
              child: TextFormField(
                controller: _deadlineTime,
                readOnly: true,
                onTap: _pickDeadlineTime,
                decoration: const InputDecoration(
                  suffixIcon: Icon(Icons.schedule, size: 18),
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      FormSection(
        title: 'Planejamento inteligente',
        description:
            'Se necessário, corrija o tempo total estimado. Deixe vazio para usar o produto e a quantidade.',
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 140,
              child: TextFormField(
                controller: _estimatedProductionHours,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Tempo total',
                  suffixText: 'h',
                ),
              ),
            ),
            SizedBox(
              width: 140,
              child: TextFormField(
                controller: _estimatedProductionMinutes,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(suffixText: 'min'),
              ),
            ),
            SizedBox(
              width: 190,
              child: TextFormField(
                controller: _safetyMarginHours,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Margem de segurança',
                  suffixText: 'h',
                ),
              ),
            ),
          ],
        ),
      ),
      if (_product != null) ...[
        const SizedBox(height: 16),
        _infoCard([
          _Info('Produto', _product?['name']?.toString() ?? ''),
          _Info('Preço unitário', formatMoney(_unitPrice)),
          _Info('Custo total', formatMoney(_totalCost)),
          _Info('Valor total', formatMoney(_totalPrice)),
          _Info(
            'Lucro',
            '${formatMoney(_totalPrice - _totalCost)} ($_profitMargin%)',
          ),
        ]),
      ],
    ],
  );

  Widget _fields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FormSection(
        title: 'Cliente (opcional)',
        child: AppSearchAutocomplete<Map<String, dynamic>>(
          options: widget.clients,
          initialValue: TextEditingValue(
            text:
                widget.clients
                    .where((item) => item['id']?.toString() == _clientId)
                    .firstOrNull?['name']
                    ?.toString() ??
                '',
          ),
          displayStringForOption: (item) =>
              item['name']?.toString() ?? 'Cliente',
          searchTextForOption: (item) =>
              '${item['name'] ?? ''} ${formatPhone(item['phone'] ?? item['whatsapp'])}',
          onSelected: (item) =>
              setState(() => _clientId = item['id']?.toString() ?? ''),
          onCleared: () => setState(() => _clientId = ''),
          hintText: 'Buscar cliente por nome ou telefone...',
        ),
      ),
      const SizedBox(height: 20),
      FormSection(
        title: 'Campos Personalizados',
        description: 'Adicione informações específicas desta ordem.',
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _fieldName,
                    decoration: const InputDecoration(
                      hintText: 'Nome do campo',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _fieldValue,
                    decoration: const InputDecoration(hintText: 'Valor'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _addField,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            ..._customFields.indexed.map(
              (entry) => ListTile(
                dense: true,
                title: Text(entry.$2['key']?.toString() ?? ''),
                subtitle: Text(entry.$2['value']?.toString() ?? ''),
                trailing: IconButton(
                  onPressed: () =>
                      setState(() => _customFields.removeAt(entry.$1)),
                  icon: const Icon(Icons.close, size: 17),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      LabeledField(
        label: 'Observações',
        child: TextFormField(
          controller: _notes,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: 'Detalhes, acabamento, cores, instruções...',
          ),
        ),
      ),
    ],
  );

  Widget _attachments() => FormSection(
    title: 'Arquivos da Ordem',
    description: 'Anexe modelos, imagens de referência ou documentos.',
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _fileName,
                decoration: const InputDecoration(hintText: 'Nome do arquivo'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _fileUrl,
                decoration: const InputDecoration(hintText: 'https://...'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _addFile,
              icon: const Icon(Icons.attach_file),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_files.isEmpty)
          Container(
            height: 150,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_upload_outlined, size: 34),
                SizedBox(height: 8),
                Text('Nenhum arquivo adicionado'),
              ],
            ),
          ),
        ..._files.indexed.map(
          (entry) => ListTile(
            leading: const Icon(Icons.insert_drive_file_outlined),
            title: Text(entry.$2['name']?.toString() ?? 'Arquivo'),
            subtitle: Text(
              entry.$2['url']?.toString() ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              onPressed: () => setState(() => _files.removeAt(entry.$1)),
              icon: const Icon(Icons.delete_outline),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _summary() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Resumo da Ordem',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 14),
      _infoCard([
        _Info('Produto', _product?['name']?.toString() ?? 'Não selecionado'),
        _Info('Quantidade', _qty.toStringAsFixed(0)),
        _Info('Equipamento', _equipment?['name']?.toString() ?? 'Não definido'),
        _Info('Cliente', _client?['name']?.toString() ?? 'Não informado'),
        _Info(
          'Prazo',
          _deadline.text.isEmpty ? 'Não informado' : _deadline.text,
        ),
        _Info('Arquivos', '${_files.length}'),
        _Info('Produtos agrupados', '${_plannedItems.length}'),
        _Info('Prioridade', _priority),
      ]),
      const SizedBox(height: 14),
      _infoCard([
        _Info('Custo total', formatMoney(_totalCost)),
        _Info('Valor total', formatMoney(_totalPrice), strong: true),
        _Info(
          'Lucro',
          '${formatMoney(_totalPrice - _totalCost)} ($_profitMargin%)',
        ),
        _Info('Tempo estimado', '${_printHours.toStringAsFixed(1)} h'),
      ]),
    ],
  );

  Widget _infoCard(List<_Info> rows) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: rows
            .map(
              (row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.label,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        row.value,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontWeight: row.strong
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    ),
  );
}

class _Info {
  const _Info(this.label, this.value, {this.strong = false});
  final String label;
  final String value;
  final bool strong;
}
