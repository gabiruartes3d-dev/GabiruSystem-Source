import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api_client.dart';
import '../core/calculations.dart';
import '../core/formatters.dart';
import '../core/local_file_picker.dart';
import '../core/product_image_optimizer.dart';
import 'image_crop_dialog.dart';
import 'legacy_form.dart';

class ProductWizardDialog extends StatefulWidget {
  const ProductWizardDialog({
    super.key,
    required this.api,
    required this.categories,
    required this.equipments,
    required this.supplies,
    required this.marketplaceFees,
    required this.company,
    this.initial,
  });

  final ApiClient api;
  final List<Map<String, dynamic>> categories;
  final List<Map<String, dynamic>> equipments;
  final List<Map<String, dynamic>> supplies;
  final List<Map<String, dynamic>> marketplaceFees;
  final Map<String, dynamic> company;
  final Map<String, dynamic>? initial;

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required ApiClient api,
    required List<Map<String, dynamic>> categories,
    required List<Map<String, dynamic>> equipments,
    required List<Map<String, dynamic>> supplies,
    required List<Map<String, dynamic>> marketplaceFees,
    required Map<String, dynamic> company,
    Map<String, dynamic>? initial,
  }) => showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ProductWizardDialog(
      api: api,
      categories: categories,
      equipments: equipments,
      supplies: supplies,
      marketplaceFees: marketplaceFees,
      company: company,
      initial: initial,
    ),
  );

  @override
  State<ProductWizardDialog> createState() => _ProductWizardDialogState();
}

class _ProductWizardDialogState extends State<ProductWizardDialog> {
  static const _steps = [
    'Informações',
    'Uploads',
    'Equipamento',
    'Materiais',
    'Mão de Obra',
    'Preço',
  ];

  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _c = {};
  int _step = 0;
  bool _uploading = false;
  String _category = '';
  String _equipmentId = '';
  String _productionTimeMode = 'unit';
  String _supplyId = '';
  final _supplyQuantity = TextEditingController();
  final _otherDescription = TextEditingController();
  final _otherValue = TextEditingController();
  late List<Map<String, dynamic>> _materials;
  late List<Map<String, dynamic>> _otherCosts;
  late Set<String> _marketplaceFeeIds;
  _PricingDriver _pricingDriver = _PricingDriver.margin;
  bool _syncingPricing = false;
  final Set<String> _temporaryUploadUrls = {};
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    final item = widget.initial ?? const <String, dynamic>{};
    final savedProductionMode =
        item['production_time_mode']?.toString() ?? 'unit';
    final savedBatchMinutes = asDouble(item['batch_time_minutes']);
    final savedPrintDuration = splitSavedPrintDuration(
      totalMinutes: savedProductionMode == 'batch' && savedBatchMinutes > 0
          ? savedBatchMinutes
          : item['print_time_minutes'],
      totalHours: item['print_time_hours'],
    );
    for (final key in [
      'name',
      'sku',
      'description',
      'stock_quantity',
      'image_url',
      'model_3mf_url',
      'print_time_hours',
      'print_time_mins',
      'prep_time_min',
      'post_time_min',
      'assembly_time_min',
      'packaging_time_min',
      'dev_value',
      'dev_quantity',
      'margin_percent',
      'suggested_price',
      'batch_quantity',
    ]) {
      var value = item[key];
      if (savedProductionMode == 'batch' &&
          const {
            'prep_time_min',
            'post_time_min',
            'assembly_time_min',
            'packaging_time_min',
          }.contains(key) &&
          item['batch_$key'] != null) {
        value = item['batch_$key'];
      }
      if (widget.initial != null && key == 'print_time_hours') {
        value = savedPrintDuration.hours;
      }
      if (widget.initial != null && key == 'print_time_mins') {
        value = savedPrintDuration.minutes;
      }
      _c[key] = TextEditingController(
        text: value?.toString() ?? (key == 'margin_percent' ? '30' : ''),
      );
    }
    _category = item['category']?.toString() ?? '';
    _equipmentId = item['equipment_id']?.toString() ?? '';
    _productionTimeMode = savedProductionMode;
    if (_c['batch_quantity']!.text.isEmpty) {
      _c['batch_quantity']!.text = '1';
    }
    final savedBatchMaterials = _mapList(item['batch_materials']);
    _materials =
        savedProductionMode == 'batch' && savedBatchMaterials.isNotEmpty
        ? savedBatchMaterials
        : _mapList(item['materials']);
    final savedBatchOtherCosts = _mapList(item['batch_other_costs_list']);
    _otherCosts =
        savedProductionMode == 'batch' && savedBatchOtherCosts.isNotEmpty
        ? savedBatchOtherCosts
        : _mapList(item['other_costs_list']);
    _marketplaceFeeIds = item['marketplace_fee_ids'] is List
        ? (item['marketplace_fee_ids'] as List)
              .map((value) => value.toString())
              .where((value) => value.isNotEmpty)
              .toSet()
        : <String>{};
    for (final controller in _c.values) {
      controller.addListener(_refresh);
    }
    _c['margin_percent']!.addListener(_marginControllerChanged);
    _c['suggested_price']!.addListener(_priceControllerChanged);
  }

  static List<Map<String, dynamic>> _mapList(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : [];

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final controller in _c.values) {
      controller.dispose();
    }
    _supplyQuantity.dispose();
    _otherDescription.dispose();
    _otherValue.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _equipment => widget.equipments
      .where((e) => e['id']?.toString() == _equipmentId)
      .firstOrNull;
  Map<String, dynamic>? get _selectedSupply => widget.supplies
      .where((e) => e['id']?.toString() == _supplyId)
      .firstOrNull;

  double get _hours =>
      asDouble(_c['print_time_hours']!.text) +
      asDouble(_c['print_time_mins']!.text) / 60;
  bool get _isTableMode => _productionTimeMode == 'batch';
  double get _piecesPerTable =>
      asDouble(_c['batch_quantity']!.text).clamp(1, 100000);
  double _perPiece(double value) => valuePerProducedPiece(
    totalValue: value,
    productionMode: _productionTimeMode,
    piecesPerTable: _piecesPerTable,
  );
  double get _tableMaterialCost =>
      _materials.fold(0, (sum, item) => sum + asDouble(item['total_cost']));
  double get _materialCost => _perPiece(_tableMaterialCost);
  double get _tableOtherCost => _otherCosts.fold(0, (sum, item) {
    final value = asDouble(item['value']);
    final perPiece = item['calculation_basis']?.toString() != 'table';
    return sum + (perPiece && _isTableMode ? value * _piecesPerTable : value);
  });
  Map<String, dynamic> get _energyConfig =>
      widget.company['energy_config'] is Map
      ? Map<String, dynamic>.from(widget.company['energy_config'] as Map)
      : <String, dynamic>{};
  Map<String, dynamic>? get _officialTariff =>
      _energyConfig['official_tariff'] is Map
      ? Map<String, dynamic>.from(_energyConfig['official_tariff'] as Map)
      : null;
  double get _energyConsumptionKwh => _equipment == null
      ? 0
      : asDouble(_equipment!['power_watts']) / 1000 * _hours;
  double get _gridTariff => _energyConfig['tariff_mode'] == 'manual'
      ? asDouble(_energyConfig['manual_rate_per_kwh'])
      : asDouble(_officialTariff?['totalPerKwh']) > 0
      ? asDouble(_officialTariff?['totalPerKwh'])
      : asDouble(_equipment?['energy_cost_per_kwh']);
  double get _appliedEnergyRate {
    if (_energyConfig['has_solar'] != true) return _gridTariff;
    final gridShare = (asDouble(_energyConfig['grid_share_percent']) / 100)
        .clamp(0, 1);
    final ownShare = 1 - gridShare;
    return gridShare * _gridTariff +
        ownShare * asDouble(_energyConfig['own_energy_cost_per_kwh']);
  }

  bool get _energyConfigIncomplete =>
      (_energyConfig['tariff_mode'] == 'manual' &&
          asDouble(_energyConfig['manual_rate_per_kwh']) <= 0) ||
      (_energyConfig['has_solar'] == true &&
          (1 -
                  (asDouble(_energyConfig['grid_share_percent']) / 100).clamp(
                    0,
                    1,
                  )) >
              0 &&
          _energyConfig['own_energy_cost_per_kwh'] == null);
  String get _energyConfigurationMessage =>
      _energyConfig['tariff_mode'] == 'manual' &&
          asDouble(_energyConfig['manual_rate_per_kwh']) <= 0
      ? 'Informe uma tarifa manual maior que zero nas configurações de energia.'
      : 'Defina o custo configurável da energia própria nas configurações para incluir corretamente a parcela solar.';
  double get _otherCost => _perPiece(_tableOtherCost);
  double get _tableEnergyCost =>
      _equipment == null ? 0 : _energyConsumptionKwh * _appliedEnergyRate;
  double get _energyCost => _perPiece(_tableEnergyCost);
  double get _tableDepreciationCost {
    final life = asDouble(_equipment?['estimated_lifespan_hours']);
    return life <= 0
        ? 0
        : asDouble(_equipment?['purchase_value']) / life * _hours;
  }

  double get _depreciationCost => _perPiece(_tableDepreciationCost);
  double get _tableOperationalCost =>
      asDouble(_equipment?['operational_cost_per_hour']) * _hours;
  double get _operationalCost => _perPiece(_tableOperationalCost);
  double get _laborMinutes => [
    'prep_time_min',
    'post_time_min',
    'assembly_time_min',
    'packaging_time_min',
  ].fold(0, (sum, key) => sum + asDouble(_c[key]!.text));
  double get _tableLaborCost =>
      laborCostForMinutes(minutes: _laborMinutes, company: widget.company);
  double get _laborCost => _perPiece(_tableLaborCost);
  double get _developmentCost {
    final quantity = asDouble(_c['dev_quantity']!.text);
    return quantity <= 0 ? 0 : asDouble(_c['dev_value']!.text) / quantity;
  }

  double get _totalCost =>
      _materialCost +
      _energyCost +
      _depreciationCost +
      _operationalCost +
      _laborCost +
      _developmentCost +
      _otherCost;
  double get _tableTotalCost => valuePerProductionTable(
    unitValue: _totalCost,
    productionMode: _productionTimeMode,
    piecesPerTable: _piecesPerTable,
  );
  double get _suggestedPrice {
    final informed = asDouble(_c['suggested_price']!.text);
    if (informed > 0) return informed;
    final margin = asDouble(_c['margin_percent']!.text);
    return salePriceFromMarkup(_totalCost, margin);
  }

  double get _effectiveMargin {
    final informed = asDouble(_c['suggested_price']!.text);
    return informed > 0
        ? markupPercentage(_totalCost, informed)
        : asDouble(_c['margin_percent']!.text);
  }

  double get _tableSuggestedPrice => valuePerProductionTable(
    unitValue: _suggestedPrice,
    productionMode: _productionTimeMode,
    piecesPerTable: _piecesPerTable,
  );

  double get _tableWeightGrams => _materials.fold<double>(
    0,
    (sum, item) => sum + asDouble(item['quantity']),
  );
  double get _unitWeightGrams => _perPiece(_tableWeightGrams);

  List<Map<String, dynamic>> _perPieceMaterials() => _materials
      .map(
        (item) => {
          ...item,
          'quantity': round2(_perPiece(asDouble(item['quantity']))),
          'total_cost': round2(_perPiece(asDouble(item['total_cost']))),
        },
      )
      .toList();

  List<Map<String, dynamic>> _perPieceOtherCosts() => _otherCosts
      .map(
        (item) => {
          ...item,
          'value': round2(
            _perPiece(
              asDouble(item['value']) *
                  (item['calculation_basis']?.toString() != 'table' &&
                          _isTableMode
                      ? _piecesPerTable
                      : 1),
            ),
          ),
        },
      )
      .toList();

  void _marginChanged(String value) {
    if (_syncingPricing) return;
    final margin = tryParseLocalizedNumber(value);
    if (margin == null) return;
    _pricingDriver = _PricingDriver.margin;
    _setPricingText(
      _c['suggested_price']!,
      salePriceFromMarkup(_totalCost, margin),
    );
  }

  void _marginControllerChanged() => _marginChanged(_c['margin_percent']!.text);

  void _priceChanged(String value) {
    if (_syncingPricing) return;
    final price = tryParseLocalizedNumber(value);
    if (price == null || _totalCost <= 0) return;
    _pricingDriver = _PricingDriver.price;
    _setPricingText(_c['margin_percent']!, markupPercentage(_totalCost, price));
  }

  void _priceControllerChanged() => _priceChanged(_c['suggested_price']!.text);

  void _setPricingText(TextEditingController controller, double value) {
    final text = round2(value).toStringAsFixed(2);
    if (controller.text == text) return;
    _syncingPricing = true;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _syncingPricing = false;
  }

  void _syncPricingForCurrentCost() {
    if (_pricingDriver == _PricingDriver.price) {
      final price = tryParseLocalizedNumber(_c['suggested_price']!.text);
      if (price != null && _totalCost > 0) {
        _setPricingText(
          _c['margin_percent']!,
          markupPercentage(_totalCost, price),
        );
      }
      return;
    }
    final margin = tryParseLocalizedNumber(_c['margin_percent']!.text);
    if (margin != null) {
      _setPricingText(
        _c['suggested_price']!,
        salePriceFromMarkup(_totalCost, margin),
      );
    }
  }

  void _selectStep(int value) {
    if (value == _steps.length - 1) _syncPricingForCurrentCost();
    setState(() => _step = value);
  }

  void _next() {
    if (_step == 0 && !_formKey.currentState!.validate()) return;
    if (_step + 1 == _steps.length - 1) _syncPricingForCurrentCost();
    setState(() => _step = (_step + 1).clamp(0, _steps.length - 1));
  }

  void _save() {
    if (_energyConfigIncomplete) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_energyConfigurationMessage)));
      setState(() => _step = _steps.length - 1);
      return;
    }
    if (!_formKey.currentState!.validate()) {
      setState(() => _step = 0);
      return;
    }
    final tableMinutes = (_hours * 60).round();
    final unitMinutes = _perPiece(tableMinutes.toDouble());
    final unitMaterials = _perPieceMaterials();
    final unitOtherCosts = _perPieceOtherCosts();
    _saved = true;
    Navigator.pop(context, {
      'name': _c['name']!.text.trim(),
      'sku': _c['sku']!.text.trim(),
      'description': _c['description']!.text.trim(),
      'category': _category,
      'image_url': _c['image_url']!.text.trim(),
      'model_3mf_url': _c['model_3mf_url']!.text.trim(),
      'equipment_id': _equipmentId,
      'print_time_hours': double.parse((unitMinutes / 60).toStringAsFixed(4)),
      'print_time_minutes': round2(unitMinutes),
      'production_time_minutes': round2(unitMinutes),
      'production_time_mode': _productionTimeMode,
      'batch_time_minutes': _isTableMode ? tableMinutes : 0,
      'batch_quantity': _piecesPerTable,
      'production_cost_basis': 'unit',
      'weight_grams': round2(_unitWeightGrams),
      'batch_weight_grams': round2(_tableWeightGrams),
      'materials': unitMaterials,
      'batch_materials': _isTableMode ? _materials : unitMaterials,
      'other_costs': round2(_otherCost),
      'other_costs_list': unitOtherCosts,
      'batch_other_costs': round2(_tableOtherCost),
      'batch_other_costs_list': _isTableMode ? _otherCosts : unitOtherCosts,
      'prep_time_min': round2(_perPiece(asDouble(_c['prep_time_min']!.text))),
      'post_time_min': round2(_perPiece(asDouble(_c['post_time_min']!.text))),
      'assembly_time_min': round2(
        _perPiece(asDouble(_c['assembly_time_min']!.text)),
      ),
      'packaging_time_min': round2(
        _perPiece(asDouble(_c['packaging_time_min']!.text)),
      ),
      'batch_prep_time_min': asDouble(_c['prep_time_min']!.text),
      'batch_post_time_min': asDouble(_c['post_time_min']!.text),
      'batch_assembly_time_min': asDouble(_c['assembly_time_min']!.text),
      'batch_packaging_time_min': asDouble(_c['packaging_time_min']!.text),
      'dev_value': asDouble(_c['dev_value']!.text),
      'dev_quantity': asDouble(_c['dev_quantity']!.text),
      'margin_percent': round2(_effectiveMargin),
      'suggested_price': double.parse(_suggestedPrice.toStringAsFixed(2)),
      'batch_suggested_price': double.parse(
        _tableSuggestedPrice.toStringAsFixed(2),
      ),
      'total_material_cost': double.parse(_materialCost.toStringAsFixed(2)),
      'batch_total_material_cost': double.parse(
        _tableMaterialCost.toStringAsFixed(2),
      ),
      'total_energy_cost': _energyCost,
      'batch_total_energy_cost': _tableEnergyCost,
      'energy_consumption_kwh': _perPiece(_energyConsumptionKwh),
      'energy_rate_per_kwh': _appliedEnergyRate,
      'energy_source': _energyConfig['tariff_mode'] == 'manual'
          ? 'manual'
          : (_officialTariff == null ? 'equipment_manual' : 'ANEEL'),
      'energy_tariff_valid_from': _officialTariff?['validFrom'],
      'energy_tariff_valid_until': _officialTariff?['validUntil'],
      'total_depreciation_cost': double.parse(
        _depreciationCost.toStringAsFixed(2),
      ),
      'batch_total_depreciation_cost': double.parse(
        _tableDepreciationCost.toStringAsFixed(2),
      ),
      'total_operational_cost': double.parse(
        _operationalCost.toStringAsFixed(2),
      ),
      'batch_total_operational_cost': double.parse(
        _tableOperationalCost.toStringAsFixed(2),
      ),
      'total_labor_cost': round2(_laborCost),
      'batch_total_labor_cost': round2(_tableLaborCost),
      'total_dev_cost': double.parse(_developmentCost.toStringAsFixed(2)),
      'total_production_cost': _totalCost,
      'batch_total_production_cost': _tableTotalCost,
      'stock_quantity': asDouble(_c['stock_quantity']!.text),
      'marketplace_fee_ids': _marketplaceFeeIds.toList(),
    });
  }

  void _addMaterial() {
    final supply = _selectedSupply;
    final quantity = asDouble(_supplyQuantity.text);
    if (supply == null || quantity <= 0) return;
    final unitCost = asDouble(supply['cost_per_unit']);
    final sourceUnit = supply['unit']?.toString() ?? 'g';
    final totalCost = productMaterialCost(
      quantity: quantity,
      supplyUnit: sourceUnit,
      costPerUnit: unitCost,
    );
    setState(() {
      _materials.add({
        'supply_id': supply['id'],
        'supply_name': supply['name'],
        'quantity': quantity,
        'unit': productMaterialUnit(sourceUnit),
        // Quantidade armazenada em g/ml exige custo correspondente a g/ml,
        // não ao kg/L de compra. O servidor usa a mesma convenção ao atualizar.
        'cost_per_unit': sourceUnit == 'kg' || sourceUnit == 'L'
            ? unitCost / 1000
            : unitCost,
        'total_cost': totalCost,
      });
      _supplyId = '';
      _supplyQuantity.clear();
    });
  }

  void _addOtherCost() {
    final value = asDouble(_otherValue.text);
    if (_otherDescription.text.trim().isEmpty || value <= 0) return;
    setState(() {
      _otherCosts.add({
        'description': _otherDescription.text.trim(),
        'value': value,
        // O modo (peça ou mesa) já é escolhido na etapa de equipamento.
        // Em produção por mesa, cada item adicional é aplicado a todas as
        // peças da mesa e seu total é diluído no custo unitário.
        'calculation_basis': 'piece',
      });
      _otherDescription.clear();
      _otherValue.clear();
    });
  }

  Future<void> _pickImage() async {
    try {
      final file = await pickImageFile();
      if (file == null || !mounted) return;
      setState(() => _uploading = true);
      final optimizedSource = await optimizeProductImage(file.bytes);
      if (!mounted) return;
      final cropped = await ImageCropDialog.show(context, optimizedSource);
      if (cropped == null || !mounted) return;

      final optimizedCrop = await optimizeProductImage(cropped);
      final url = await widget.api.upload(
        optimizedProductImageFileName(file.name),
        optimizedCrop,
      );
      if (url.isEmpty) {
        throw StateError('A API não retornou o endereço da imagem.');
      }
      if (!mounted) return;
      final previousTemporaryUrl = _c['image_url']!.text.trim();
      _c['image_url']!.text = url;
      _temporaryUploadUrls.add(url);
      if (_temporaryUploadUrls.remove(previousTemporaryUrl)) {
        await widget.api.deleteUploadedFile(previousTemporaryUrl);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Imagem enviada com sucesso.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao selecionar ou enviar imagem: $error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pick3mf() async {
    try {
      final file = await pick3mfFile();
      if (file == null || !mounted) return;
      if (!file.name.toLowerCase().endsWith('.3mf')) {
        throw StateError('Selecione um arquivo com extensão .3mf.');
      }

      setState(() => _uploading = true);
      final url = await widget.api.upload(file.name, file.bytes);
      if (url.isEmpty) {
        throw StateError('A API não retornou o endereço do arquivo 3MF.');
      }
      if (!mounted) return;
      final previousTemporaryUrl = _c['model_3mf_url']!.text.trim();
      _c['model_3mf_url']!.text = url;
      _temporaryUploadUrls.add(url);
      if (_temporaryUploadUrls.remove(previousTemporaryUrl)) {
        await widget.api.deleteUploadedFile(previousTemporaryUrl);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Arquivo 3MF enviado com sucesso.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao enviar o arquivo 3MF: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _clearUpload(String field) async {
    final url = _c[field]!.text.trim();
    setState(() => _c[field]!.clear());
    if (_temporaryUploadUrls.remove(url)) {
      try {
        await widget.api.deleteUploadedFile(url);
      } catch (_) {
        // O backend também limpa o arquivo quando o produto salvo é atualizado.
      }
    }
  }

  Future<void> _cancel() async {
    if (!_saved) {
      for (final url in _temporaryUploadUrls) {
        try {
          await widget.api.deleteUploadedFile(url);
        } catch (_) {
          // A limpeza também é protegida pelo backend e pode ser repetida.
        }
      }
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null ? 'Novo Produto' : 'Editar Produto',
    maxWidth: 760,
    onClose: _cancel,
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
      OutlinedButton(onPressed: _cancel, child: const Text('Cancelar')),
      const SizedBox(width: 10),
      if (_step < _steps.length - 1)
        FilledButton(onPressed: _next, child: const Text('Próximo'))
      else
        FilledButton(onPressed: _save, child: const Text('Salvar')),
    ],
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LegacyStepIndicator(
            labels: _steps,
            current: _step,
            onSelected: _selectStep,
          ),
          const SizedBox(height: 26),
          switch (_step) {
            0 => _information(),
            1 => _uploads(),
            2 => _equipmentStep(),
            3 => _materialsStep(),
            4 => _laborStep(),
            _ => _priceStep(),
          },
        ],
      ),
    ),
  );

  Widget _information() => Column(
    children: [
      LabeledField(
        label: 'Nome do Produto',
        required: true,
        child: TextFormField(
          controller: _c['name'],
          inputFormatters: const [UpperCaseTextFormatter()],
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.inventory_2_outlined, size: 18),
            hintText: 'Ex: Peça de Engrenagem',
          ),
          validator: (value) => value?.trim().isEmpty == true
              ? 'Informe o nome do produto.'
              : null,
        ),
      ),
      _gap,
      LabeledField(
        label: 'SKU',
        child: TextFormField(
          controller: _c['sku'],
          inputFormatters: const [UpperCaseTextFormatter()],
          decoration: const InputDecoration(
            hintText: 'Ex: PROD-001 (opcional)',
          ),
        ),
      ),
      _gap,
      LabeledField(
        label: 'Descrição',
        child: TextFormField(
          controller: _c['description'],
          inputFormatters: const [UpperCaseTextFormatter()],
          maxLines: 2,
          decoration: const InputDecoration(
            hintText: 'Descreva o produto (opcional)',
          ),
        ),
      ),
      _gap,
      LabeledField(
        label: 'Categoria',
        child: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _category,
          items: [
            const DropdownMenuItem(value: '', child: Text('Sem categoria')),
            ...widget.categories.map(
              (c) => DropdownMenuItem(
                value: c['name']?.toString() ?? '',
                child: Text(c['name']?.toString() ?? 'Categoria'),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _category = value ?? ''),
        ),
      ),
      _gap,
      LabeledField(label: 'Estoque inicial', child: _number('stock_quantity')),
    ],
  );

  Widget _uploads() => FormSection(
    title: 'Arquivos do produto',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _uploading ? null : _pickImage,
          child: Container(
            width: 192,
            height: 192,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLowest,
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
                width: 2,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: _c['image_url']!.text.trim().isEmpty
                ? const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_photo_alternate_outlined, size: 34),
                      SizedBox(height: 8),
                      Text('Selecionar imagem', style: TextStyle(fontSize: 12)),
                    ],
                  )
                : ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      _c['image_url']!.text,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.broken_image_outlined),
                          SizedBox(height: 6),
                          Text(
                            'Não foi possível carregar',
                            style: TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        LabeledField(
          label: 'Endereço da imagem',
          helper: 'Cole a URL da imagem já enviada para a nuvem.',
          child: TextFormField(
            controller: _c['image_url'],
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.image_outlined, size: 18),
              hintText: 'https://...',
            ),
          ),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _uploading ? null : _pickImage,
          icon: _uploading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.image_outlined, size: 18),
          label: Text(
            _uploading
                ? 'Enviando imagem...'
                : 'Selecionar imagem (JPG, PNG, WEBP, GIF, JFIF ou BMP)',
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'JPG, JFIF, PNG, WEBP, GIF e BMP são aceitos. Após o recorte, a imagem é salva em PNG para garantir compatibilidade.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (_c['image_url']!.text.isNotEmpty)
          TextButton(
            onPressed: _uploading ? null : () => _clearUpload('image_url'),
            child: const Text('Remover imagem'),
          ),
        const Divider(height: 32),
        const Text(
          'Modelo para impressão (3MF)',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'Anexe o arquivo 3MF que será vinculado ao cadastro deste produto.',
        ),
        const SizedBox(height: 10),
        if (_c['model_3mf_url']!.text.trim().isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.view_in_ar_outlined, size: 20),
                const SizedBox(width: 10),
                const Expanded(child: Text('Arquivo 3MF anexado')),
                IconButton(
                  tooltip: 'Remover arquivo 3MF',
                  onPressed: _uploading
                      ? null
                      : () => _clearUpload('model_3mf_url'),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ),
        if (_c['model_3mf_url']!.text.trim().isNotEmpty)
          const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _uploading ? null : _pick3mf,
          icon: _uploading
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.upload_file_outlined, size: 18),
          label: Text(
            _uploading ? 'Enviando arquivo...' : 'Selecionar arquivo 3MF',
          ),
        ),
      ],
    ),
  );

  Widget _equipmentStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FormSection(
        title: 'Equipamento',
        description:
            'Impressora usada para calcular energia, depreciação e custo operacional.',
        child: widget.equipments.isEmpty
            ? const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded),
                      SizedBox(width: 10),
                      Expanded(child: Text('Nenhum equipamento cadastrado.')),
                    ],
                  ),
                ),
              )
            : DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _equipmentId,
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Selecione um equipamento...'),
                  ),
                  ...widget.equipments.map(
                    (e) => DropdownMenuItem(
                      value: e['id']?.toString() ?? '',
                      child: Text(e['name']?.toString() ?? 'Equipamento'),
                    ),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _equipmentId = value ?? ''),
              ),
      ),
      const SizedBox(height: 20),
      LabeledField(
        label: _isTableMode
            ? 'Tempo total para imprimir a mesa'
            : 'Tempo de Impressão',
        child: Row(
          children: [
            Expanded(child: _number('print_time_hours', suffix: 'h')),
            const SizedBox(width: 12),
            Expanded(child: _number('print_time_mins', suffix: 'min')),
          ],
        ),
      ),
      const SizedBox(height: 16),
      LabeledField(
        label: 'Como este tempo deve ser calculado nos pedidos?',
        child: DropdownButtonFormField<String>(
          initialValue: _productionTimeMode,
          items: const [
            DropdownMenuItem(value: 'unit', child: Text('Por unidade')),
            DropdownMenuItem(
              value: 'batch',
              child: Text('Por mesa (várias peças por impressão)'),
            ),
            DropdownMenuItem(
              value: 'order',
              child: Text('Tempo fixo para o pedido'),
            ),
          ],
          onChanged: (value) =>
              setState(() => _productionTimeMode = value ?? 'unit'),
        ),
      ),
      if (_productionTimeMode == 'batch') ...[
        const SizedBox(height: 16),
        LabeledField(
          label: 'Quantidade de peças produzidas por mesa',
          child: _number('batch_quantity', suffix: 'un'),
        ),
        const SizedBox(height: 12),
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.grid_view_rounded),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'A mesa produz ${formatNumber(_piecesPerTable)} peça(s) em '
                    '${formatNumber(_hours * 60)} minuto(s). O tempo médio por peça é '
                    '${formatNumber(_perPiece(_hours * 60))} minuto(s).',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  Widget _materialsStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Adicionar Insumo',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              if (_isTableMode) ...[
                const SizedBox(height: 5),
                Text(
                  'Informe o material total consumido pela mesa completa. O sistema dividirá pela quantidade de peças.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _supplyId,
                decoration: const InputDecoration(labelText: 'Insumo'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Selecione...'),
                  ),
                  ...widget.supplies.map(
                    (s) => DropdownMenuItem(
                      value: s['id']?.toString() ?? '',
                      child: Text(
                        '${s['name']} — ${formatMoney(asDouble(s['cost_per_unit']))}/${s['unit'] ?? 'un'}',
                      ),
                    ),
                  ),
                ],
                onChanged: (value) => setState(() => _supplyId = value ?? ''),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _supplyQuantity,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText:
                            'Quantidade (${productMaterialUnit(_selectedSupply?['unit']?.toString() ?? 'un')})',
                        hintText: 'Ex: 250',
                        helperText: _selectedSupply?['unit'] == 'kg'
                            ? 'Informe em gramas; o custo por kg será convertido automaticamente.'
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _addMaterial,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      ..._materials.indexed.map(
        (entry) => Card(
          child: ListTile(
            title: Text(entry.$2['supply_name']?.toString() ?? 'Insumo'),
            subtitle: Text(
              '${entry.$2['quantity']} ${entry.$2['unit']} × ${formatMoney(asDouble(entry.$2['cost_per_unit']))} = ${formatMoney(asDouble(entry.$2['total_cost']))}${_isTableMode ? ' por mesa' : ''}',
            ),
            trailing: IconButton(
              onPressed: () => setState(() => _materials.removeAt(entry.$1)),
              icon: const Icon(Icons.delete_outline),
            ),
          ),
        ),
      ),
      if (_isTableMode) ...[
        _totalBox('Custo de materiais por mesa', _tableMaterialCost),
        _totalBox('Custo de materiais por peça', _materialCost),
      ] else
        _totalBox('Custo de Materiais', _materialCost),
    ],
  );

  Widget _laborStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FormSection(
        title: 'Mão de Obra de Produção',
        description: _isTableMode
            ? 'Informe os tempos totais usados na mesa completa. O custo será dividido pelas peças produzidas.'
            : 'Informe os tempos de cada etapa. O sistema calcula o custo usando o valor da hora de trabalho.',
        child: _grid([
          _labeledNumber('Preparação (min)', 'prep_time_min'),
          _labeledNumber('Pós-processamento (min)', 'post_time_min'),
          _labeledNumber('Montagem (min)', 'assembly_time_min'),
          _labeledNumber('Embalagem (min)', 'packaging_time_min'),
        ]),
      ),
      const SizedBox(height: 16),
      _summaryCard([
        _Summary(
          'Energia consumida',
          '${NumberFormat('0.0000', 'pt_BR').format(_perPiece(_energyConsumptionKwh))} kWh/peça',
        ),
        _Summary(
          'Tarifa aplicada',
          'R\$ ${NumberFormat('0.00000', 'pt_BR').format(_appliedEnergyRate)}/kWh${_energyConfig['has_solar'] == true ? ' (média rede/solar)' : ''}',
        ),
        _Summary(
          _isTableMode
              ? 'Tempo total de mão de obra da mesa'
              : 'Tempo total de mão de obra',
          '${_laborMinutes.toStringAsFixed(0)} min',
        ),
        _Summary(
          _isTableMode
              ? 'Custo de mão de obra por peça'
              : 'Custo de mão de obra',
          formatMoney(_laborCost),
        ),
        _Summary(
          'Valor da hora de trabalho',
          '${formatMoney(companyHourlyRate(widget.company))}/hora',
        ),
      ]),
      if (_energyConfigIncomplete)
        Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            _energyConfigurationMessage,
            style: TextStyle(color: Colors.red),
          ),
        ),
      const SizedBox(height: 20),
      FormSection(
        title: 'Desenvolvimento (opcional)',
        description:
            'Custo de pesquisa, modelagem e testes, diluído pela quantidade prevista de peças.',
        child: _grid([
          LabeledField(
            label: 'Valor do Desenvolvimento',
            child: MoneyField(controller: _c['dev_value']!),
          ),
          _labeledNumber('Quantidade Prevista de Peças', 'dev_quantity'),
        ]),
      ),
      if (asDouble(_c['dev_quantity']!.text) > 0)
        _totalBox('Custo por peça', _developmentCost),
    ],
  );

  Widget _priceStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Outros Custos',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 10),
      if (_isTableMode)
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            'O valor informado será aplicado a cada peça da mesa e o total será calculado automaticamente.',
          ),
        ),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _otherDescription,
              inputFormatters: const [UpperCaseTextFormatter()],
              decoration: const InputDecoration(
                hintText: 'Descrição (ex: Parafusos)',
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(width: 130, child: MoneyField(controller: _otherValue)),
          const SizedBox(width: 8),
          IconButton.filled(
            onPressed: _addOtherCost,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      ..._otherCosts.indexed.map(
        (entry) => ListTile(
          dense: true,
          title: Text(entry.$2['description']?.toString() ?? ''),
          subtitle: Text(
            _isTableMode
                ? 'Valor por peça × ${formatNumber(_piecesPerTable)} peças na mesa'
                : 'Valor por peça',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(formatMoney(asDouble(entry.$2['value']))),
              IconButton(
                onPressed: () => setState(() => _otherCosts.removeAt(entry.$1)),
                icon: const Icon(Icons.close, size: 17),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      _summaryCard([
        _Summary(
          _isTableMode ? 'Materiais por peça' : 'Materiais',
          formatMoney(_materialCost),
        ),
        _Summary(
          _isTableMode ? 'Energia por peça' : 'Energia',
          formatMoney(_energyCost),
        ),
        _Summary(
          _isTableMode ? 'Depreciação por peça' : 'Depreciação',
          formatMoney(_depreciationCost),
        ),
        _Summary(
          _isTableMode ? 'Operacional por peça' : 'Operacional',
          formatMoney(_operationalCost),
        ),
        _Summary(
          _isTableMode ? 'Mão de obra por peça' : 'Mão de Obra',
          formatMoney(_laborCost),
        ),
        _Summary('Desenvolvimento por peça', formatMoney(_developmentCost)),
        _Summary(
          _isTableMode ? 'Outros por peça' : 'Outros',
          formatMoney(_otherCost),
        ),
        _Summary(
          _isTableMode ? 'Custo total por peça' : 'Custo total de produção',
          formatMoney(_totalCost),
          bold: true,
        ),
        if (_isTableMode)
          _Summary(
            'Custo total da mesa',
            formatMoney(_tableTotalCost),
            bold: true,
          ),
      ]),
      const SizedBox(height: 20),
      FormSection(
        title: 'Precificação',
        description:
            'Altere a margem para recalcular o preço ou informe o preço para recalcular a margem.',
        child: _grid([
          LabeledField(
            label: 'Margem de Lucro (%)',
            child: _number('margin_percent', suffix: '%'),
          ),
          LabeledField(
            label: _isTableMode
                ? 'Preço de Venda por Peça (R\$)'
                : 'Preço de Venda (R\$)',
            child: MoneyField(controller: _c['suggested_price']!),
          ),
        ]),
      ),
      _totalBox(
        _isTableMode ? 'Preço de venda por peça' : 'Preço de venda sugerido',
        _suggestedPrice,
        primary: true,
      ),
      if (_isTableMode)
        _totalBox(
          'Preço de venda da mesa (${formatNumber(_piecesPerTable)} peças)',
          _tableSuggestedPrice,
          primary: true,
        ),
      const SizedBox(height: 20),
      FormSection(
        title: 'Preços nos marketplaces',
        description:
            'Escolha as taxas que este produto deve exibir. O preço base acima não será alterado.',
        child: _marketplaceFeesPicker(),
      ),
    ],
  );

  Widget _marketplaceFeesPicker() {
    final colors = Theme.of(context).colorScheme;
    final fees = widget.marketplaceFees
        .where(
          (fee) =>
              fee['active'] != false ||
              _marketplaceFeeIds.contains(fee['id']?.toString()),
        )
        .toList();
    if (fees.isEmpty) {
      return const Text(
        'Nenhuma taxa ativa cadastrada. Cadastre as taxas no menu Marketplace.',
        style: TextStyle(fontSize: 12),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: fees.map((fee) {
            final id = fee['id']?.toString() ?? '';
            final selected = _marketplaceFeeIds.contains(id);
            return FilterChip(
              avatar: Icon(
                Icons.storefront_outlined,
                size: 17,
                color: selected
                    ? colors.onPrimaryContainer
                    : colors.onSurfaceVariant,
              ),
              label: Text(marketplaceFeeLabel(fee)),
              labelStyle: TextStyle(
                color: selected ? colors.onPrimaryContainer : colors.onSurface,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
              selected: selected,
              showCheckmark: true,
              checkmarkColor: colors.onPrimaryContainer,
              backgroundColor: colors.surfaceContainerHighest,
              selectedColor: colors.primaryContainer,
              side: BorderSide(
                color: selected ? colors.primary : colors.outlineVariant,
                width: selected ? 1.5 : 1,
              ),
              onSelected: id.isEmpty
                  ? null
                  : (selected) => setState(() {
                      if (selected) {
                        _marketplaceFeeIds.add(id);
                      } else {
                        _marketplaceFeeIds.remove(id);
                      }
                    }),
            );
          }).toList(),
        ),
        if (_marketplaceFeeIds.isNotEmpty) ...[
          const SizedBox(height: 12),
          ...fees
              .where(
                (fee) => _marketplaceFeeIds.contains(fee['id']?.toString()),
              )
              .map((fee) {
                final calculation = calculateMarketplaceFee(
                  fee,
                  _suggestedPrice,
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Expanded(child: Text(marketplaceFeeLabel(fee))),
                      Text(
                        '${formatMoney(calculation.finalPrice)}  (+${formatMoney(calculation.feeAmount)})',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                );
              }),
        ],
      ],
    );
  }

  Widget _labeledNumber(String label, String key) =>
      LabeledField(label: label, child: _number(key));
  Widget _number(
    String key, {
    String? suffix,
    ValueChanged<String>? onChanged,
  }) => TextFormField(
    controller: _c[key],
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(suffixText: suffix, hintText: '0'),
    onChanged: onChanged,
  );

  Widget _grid(List<Widget> children) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 520) {
        return Column(
          children: children
              .expand((e) => [e, const SizedBox(height: 12)])
              .toList(),
        );
      }
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: children
            .map(
              (e) => SizedBox(width: (constraints.maxWidth - 12) / 2, child: e),
            )
            .toList(),
      );
    },
  );

  Widget _summaryCard(List<_Summary> rows) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: rows
            .map(
              (row) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        row.label,
                        style: TextStyle(
                          color: row.bold
                              ? null
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                          fontWeight: row.bold ? FontWeight.w600 : null,
                        ),
                      ),
                    ),
                    Text(
                      row.value,
                      style: TextStyle(
                        fontWeight: row.bold
                            ? FontWeight.w700
                            : FontWeight.w500,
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

  Widget _totalBox(String label, double value, {bool primary = false}) =>
      Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: primary
              ? Theme.of(context).colorScheme.primaryContainer
              : Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Row(
          children: [
            Expanded(child: Text(label)),
            Text(
              formatMoney(value),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: primary ? Theme.of(context).colorScheme.primary : null,
              ),
            ),
          ],
        ),
      );

  static const _gap = SizedBox(height: 16);
}

enum _PricingDriver { margin, price }

class _Summary {
  const _Summary(this.label, this.value, {this.bold = false});
  final String label;
  final String value;
  final bool bold;
}
