import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../models/entity_config.dart';
import '../services/viacep_service.dart';
import 'feedback.dart';
import 'legacy_form.dart';

class EntityFormDialog extends StatefulWidget {
  const EntityFormDialog({
    super.key,
    required this.config,
    this.initial,
    this.viaCepService,
  });

  final EntityConfig config;
  final Map<String, dynamic>? initial;
  final ViaCepService? viaCepService;

  static Future<Map<String, dynamic>?> show(
    BuildContext context,
    EntityConfig config, {
    Map<String, dynamic>? initial,
  }) => showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EntityFormDialog(config: config, initial: initial),
  );

  @override
  State<EntityFormDialog> createState() => _EntityFormDialogState();
}

class _EntityFormDialogState extends State<EntityFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, bool> _booleans = {};
  final Map<String, String?> _selections = {};
  final Map<String, String> _colors = {};
  late final ViaCepService _viaCepService;
  Timer? _cepDebounce;
  bool _lookingUpCep = false;
  String? _cepMessage;
  bool _cepLookupSucceeded = false;
  String? _lastLookedUpCep;
  int _cepRequestId = 0;

  @override
  void initState() {
    super.initState();
    _viaCepService = widget.viaCepService ?? ViaCepService();
    for (final field in widget.config.fields) {
      final value = widget.initial?[field.key] ?? field.defaultValue;
      if (field.key == 'color') {
        _colors[field.key] = value?.toString() ?? '#3b82f6';
        continue;
      }
      switch (field.kind) {
        case FieldKind.boolean:
          _booleans[field.key] = value is bool
              ? value
              : value?.toString() == 'true';
        case FieldKind.select:
          _selections[field.key] = _normalizeSelection(
            widget.config.entity,
            field.key,
            value?.toString(),
          );
        case FieldKind.json:
          _controllers[field.key] = TextEditingController(
            text: value == null
                ? ''
                : const JsonEncoder.withIndent('  ').convert(value),
          );
        default:
          _controllers[field.key] = TextEditingController(
            text: _isPhoneField(field.key)
                ? formatPhone(value)
                : field.key == 'zip_code'
                ? formatCep(value)
                : field.kind == FieldKind.date
                ? formatDateInput(value)
                : value?.toString() ?? '',
          );
      }
    }
  }

  @override
  void dispose() {
    _cepDebounce?.cancel();
    if (widget.viaCepService == null) _viaCepService.close();
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  bool get _hasViaCepFields =>
      widget.config.entity == 'Client' &&
      _controllers.containsKey('zip_code') &&
      _controllers.containsKey('street') &&
      _controllers.containsKey('neighborhood') &&
      _controllers.containsKey('city') &&
      _controllers.containsKey('state');

  void _scheduleCepLookup(String value) {
    if (!_hasViaCepFields) return;
    _cepDebounce?.cancel();
    final digits = cepDigits(value);
    if (digits.length != 8) {
      if (_cepMessage != null || _lastLookedUpCep != null) {
        setState(() {
          _cepMessage = null;
          _cepLookupSucceeded = false;
          _lastLookedUpCep = null;
        });
      }
      return;
    }
    _cepDebounce = Timer(const Duration(milliseconds: 450), () => _lookupCep());
  }

  Future<void> _lookupCep({bool force = false}) async {
    if (!_hasViaCepFields) return;
    final digits = cepDigits(_controllers['zip_code']!.text);
    if (digits.length != 8) {
      setState(() {
        _cepMessage = 'Informe um CEP com 8 dígitos.';
        _cepLookupSucceeded = false;
      });
      return;
    }
    if (!force && digits == _lastLookedUpCep) return;
    final requestId = ++_cepRequestId;

    setState(() {
      _lookingUpCep = true;
      _cepMessage = 'Consultando endereço...';
      _cepLookupSucceeded = false;
    });
    try {
      final address = await _viaCepService.findAddress(digits);
      if (!mounted ||
          requestId != _cepRequestId ||
          digits != cepDigits(_controllers['zip_code']!.text)) {
        return;
      }
      _controllers['zip_code']!.text = formatCep(address.cep);
      _setAddressValue('street', address.street);
      _setAddressValue('neighborhood', address.neighborhood);
      _setAddressValue('city', address.city);
      _setAddressValue('state', address.state);
      setState(() {
        _lastLookedUpCep = digits;
        _cepMessage = 'Endereço preenchido pelo ViaCEP.';
        _cepLookupSucceeded = true;
      });
    } on ViaCepException catch (error) {
      if (!mounted || requestId != _cepRequestId) return;
      setState(() {
        _lastLookedUpCep = digits;
        _cepMessage = error.message;
        _cepLookupSucceeded = false;
      });
    } finally {
      if (mounted && requestId == _cepRequestId) {
        setState(() => _lookingUpCep = false);
      }
    }
  }

  void _setAddressValue(String key, String value) {
    if (value.isNotEmpty) _controllers[key]?.text = value;
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final result = <String, dynamic>{};
    try {
      for (final field in widget.config.fields) {
        if (field.key == 'color') {
          result[field.key] = _colors[field.key] ?? '#3b82f6';
          continue;
        }
        switch (field.kind) {
          case FieldKind.boolean:
            result[field.key] = _booleans[field.key] ?? false;
          case FieldKind.select:
            result[field.key] = _selections[field.key] ?? '';
          case FieldKind.number:
            final text = _controllers[field.key]!.text.trim();
            result[field.key] = text.isEmpty ? 0 : asDouble(text);
          case FieldKind.json:
            final text = _controllers[field.key]!.text.trim();
            result[field.key] = text.isEmpty
                ? (field.defaultValue ?? const [])
                : jsonDecode(text);
          case FieldKind.date:
            result[field.key] = isoDate(_controllers[field.key]!.text);
          default:
            final text = _controllers[field.key]!.text.trim();
            result[field.key] = _isPhoneField(field.key)
                ? phoneDigits(text)
                : text;
        }
      }
      Navigator.pop(context, result);
    } on FormatException {
      showError(
        context,
        'Confira os campos informados. Há um conteúdo inválido.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.initial != null;
    return LegacyModalShell(
      title: _dialogTitle(
        widget.config.entity,
        widget.config.singular,
        editing,
      ),
      maxWidth: _dialogWidth(widget.config.entity),
      onSubmit: _submit,
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        const SizedBox(width: 10),
        FilledButton(
          onPressed: _submit,
          child: Text(_saveLabel(widget.config.entity, editing)),
        ),
      ],
      child: Form(
        key: _formKey,
        child: _FormSections(config: widget.config, fieldBuilder: _buildField),
      ),
    );
  }

  Widget _buildField(FieldSpec field) {
    if (field.key == 'color') {
      return LabeledField(
        label: widget.config.entity == 'Supply' ? 'Cor do Insumo' : field.label,
        child: LegacyColorPicker(
          value: _colors[field.key] ?? '#3b82f6',
          onChanged: (value) => setState(() => _colors[field.key] = value),
        ),
      );
    }
    if (field.kind == FieldKind.boolean) {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(
          _booleanLabel(widget.config.entity, field),
          style: const TextStyle(fontSize: 13),
        ),
        subtitle: field.helper == null ? null : Text(field.helper!),
        value: _booleans[field.key] ?? false,
        onChanged: (value) =>
            setState(() => _booleans[field.key] = value ?? false),
      );
    }
    if (field.kind == FieldKind.select) {
      return LabeledField(
        label: field.label,
        required: field.required,
        helper: field.helper,
        child: DropdownButtonFormField<String>(
          initialValue: _selections[field.key],
          isExpanded: true,
          decoration: const InputDecoration(),
          hint: Text(_selectHint(field)),
          items: field.options.entries
              .map(
                (option) => DropdownMenuItem(
                  value: option.key,
                  child: Text(option.value),
                ),
              )
              .toList(),
          onChanged: (value) => _selections[field.key] = value,
          validator: (value) =>
              field.required && (value == null || value.isEmpty)
              ? 'Campo obrigatório.'
              : null,
        ),
      );
    }
    final controller = _controllers[field.key]!;
    final isDate = field.kind == FieldKind.date;
    final isCep = field.key == 'zip_code' && _hasViaCepFields;
    final money = _isMoneyField(widget.config.entity, field.key);
    return LabeledField(
      label: field.label,
      required: field.required,
      helper: isCep
          ? _cepMessage ?? 'Digite o CEP para preencher o endereço.'
          : field.helper ?? _helperFor(widget.config.entity, field.key),
      child: TextFormField(
        controller: controller,
        minLines: field.kind == FieldKind.multiline
            ? 3
            : field.kind == FieldKind.json
            ? 5
            : 1,
        maxLines: field.kind == FieldKind.multiline
            ? 5
            : field.kind == FieldKind.json
            ? 10
            : 1,
        readOnly: isDate,
        keyboardType: _keyboardFor(field),
        inputFormatters: _isPhoneField(field.key)
            ? const [PhoneInputFormatter()]
            : isCep
            ? const [CepInputFormatter()]
            : money
            ? const [MoneyInputFormatter()]
            : _shouldUseUpperCase(field)
            ? const [UpperCaseTextFormatter()]
            : null,
        decoration: InputDecoration(
          hintText: _placeholderFor(widget.config.entity, field.key),
          prefixText: money ? 'R\$ ' : null,
          suffixText: _suffixFor(field.key),
          suffixIcon: isDate
              ? const Icon(Icons.calendar_today_outlined, size: 18)
              : isCep
              ? _CepLookupButton(
                  loading: _lookingUpCep,
                  succeeded: _cepLookupSucceeded,
                  onPressed: _lookingUpCep
                      ? null
                      : () => _lookupCep(force: true),
                )
              : null,
        ),
        onTap: isDate ? () => _pickDate(controller) : null,
        onChanged: isCep ? _scheduleCepLookup : null,
        validator: (value) {
          if (field.required && (value == null || value.trim().isEmpty)) {
            return 'Campo obrigatório.';
          }
          if (field.kind == FieldKind.number &&
              value?.trim().isNotEmpty == true &&
              tryParseLocalizedNumber(value) == null) {
            return 'Informe um número válido.';
          }
          if (isCep &&
              value?.trim().isNotEmpty == true &&
              cepDigits(value).length != 8) {
            return 'Informe um CEP com 8 dígitos.';
          }
          if (_isPercentageField(field.key) &&
              value?.trim().isNotEmpty == true) {
            final number = tryParseLocalizedNumber(value);
            if (number != null && (number < 0 || number > 100)) {
              return 'Informe um percentual entre 0 e 100.';
            }
          }
          if (field.kind == FieldKind.json &&
              value?.trim().isNotEmpty == true) {
            try {
              jsonDecode(value!);
            } on FormatException {
              return 'Confira a lista informada.';
            }
          }
          return null;
        },
      ),
    );
  }

  bool _shouldUseUpperCase(FieldSpec field) {
    if (field.kind != FieldKind.text && field.kind != FieldKind.multiline) {
      return false;
    }
    final key = field.key.toLowerCase();
    // Credenciais e endereços técnicos não podem ser modificados pelo app.
    return !key.contains('email') &&
        !key.contains('password') &&
        !key.contains('url') &&
        !key.contains('token');
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final initial = parseDate(controller.text) ?? DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      controller.text = formatDateInput(selected);
    }
  }
}

class _FormSections extends StatelessWidget {
  const _FormSections({required this.config, required this.fieldBuilder});

  final EntityConfig config;
  final Widget Function(FieldSpec) fieldBuilder;

  @override
  Widget build(BuildContext context) {
    final sections = _sectionsFor(config.entity, config.fields);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections.indexed.map((entry) {
        final section = entry.$2;
        final content = LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 580;
            return Wrap(
              spacing: 14,
              runSpacing: 16,
              children: section.fields.map((field) {
                return SizedBox(
                  width: _fieldWidth(
                    config.entity,
                    field,
                    constraints.maxWidth,
                    wide,
                  ),
                  child: fieldBuilder(field),
                );
              }).toList(),
            );
          },
        );
        if (section.title.isEmpty) {
          return Padding(
            padding: EdgeInsets.only(top: entry.$1 == 0 ? 0 : 24),
            child: content,
          );
        }
        return FormSection(
          title: section.title,
          description: section.description,
          icon: section.icon,
          topPadding: entry.$1 == 0 ? 0 : 24,
          child: content,
        );
      }).toList(),
    );
  }
}

class _SectionSpec {
  const _SectionSpec(this.title, this.fields, {this.description, this.icon});

  final String title;
  final List<FieldSpec> fields;
  final String? description;
  final IconData? icon;
}

List<_SectionSpec> _sectionsFor(String entity, List<FieldSpec> fields) {
  List<FieldSpec> pick(List<String> keys) =>
      fields.where((field) => keys.contains(field.key)).toList();
  if (entity == 'Client') {
    return [
      _SectionSpec(
        'Dados Pessoais',
        pick(['name', 'phone', 'email', 'cpf_cnpj']),
      ),
      _SectionSpec(
        'Endereço',
        pick([
          'zip_code',
          'street',
          'street_number',
          'complement',
          'neighborhood',
          'city',
          'state',
        ]),
      ),
      _SectionSpec('', pick(['notes'])),
    ];
  }
  if (entity == 'Equipment') {
    return [
      _SectionSpec(
        '',
        pick([
          'equipment_type',
          'name',
          'model',
          'power_watts',
          'energy_cost_per_kwh',
          'status',
        ]),
      ),
      _SectionSpec(
        'Depreciação (Opcional)',
        pick([
          'purchase_value',
          'estimated_lifespan_hours',
          'operational_cost_per_hour',
        ]),
        description:
            'Configure para incluir o custo de depreciação no cálculo das ordens de produção.',
        icon: Icons.content_paste_outlined,
      ),
    ];
  }
  if (entity == 'Supply') {
    return [_SectionSpec('', fields)];
  }
  if (entity == 'CustomerOrder') {
    return [
      _SectionSpec(
        'Identificação',
        pick(['order_number', 'title', 'client_name', 'contact', 'source']),
      ),
      _SectionSpec(
        'Acompanhamento',
        pick([
          'quantity',
          'status',
          'priority',
          'received_date',
          'deadline',
          'total_value',
          'payment_status',
        ]),
      ),
      _SectionSpec('Detalhes', pick(['description', 'notes'])),
    ];
  }
  if (entity == 'Vendor' || entity == 'InventoryItem') {
    return [_SectionSpec('', fields)];
  }
  return [_SectionSpec(_genericSectionTitle(entity), fields)];
}

String _genericSectionTitle(String entity) => switch (entity) {
  'Vendor' => 'Dados do Vendedor',
  'InventoryItem' => 'Dados do Item',
  'Printer' => 'Dados da Impressora',
  'Filament' => 'Dados do Filamento',
  'MaintenanceTask' => 'Dados da Manutenção',
  _ => 'Dados Gerais',
};

String _dialogTitle(String entity, String singular, bool editing) {
  if (editing) return 'Editar ${_capitalize(singular)}';
  return switch (entity) {
    'Equipment' => 'Criar Equipamento',
    'InventoryItem' => 'Novo item de estoque',
    'Vendor' => 'Novo Vendedor',
    'Supply' => 'Novo Insumo',
    'Client' => 'Novo Cliente',
    'CustomerOrder' => 'Novo Pedido',
    _ => 'Novo ${_capitalize(singular)}',
  };
}

String _saveLabel(String entity, bool editing) {
  if (editing) return 'Salvar';
  return entity == 'Vendor' ? 'Cadastrar' : 'Salvar';
}

double _dialogWidth(String entity) => switch (entity) {
  'Client' => 760,
  'Equipment' => 720,
  'Supply' => 760,
  'CustomerOrder' => 780,
  _ => 680,
};

String _booleanLabel(String entity, FieldSpec field) =>
    switch ((entity, field.key)) {
      ('Vendor', 'active') => 'Vendedor ativo',
      ('MarketplaceFee', 'active') => 'Taxa ativa',
      _ => field.label,
    };

String _selectHint(FieldSpec field) => 'Selecione ${field.label.toLowerCase()}';

String? _placeholderFor(String entity, String key) => switch ((entity, key)) {
  ('Client', 'name') => 'Nome completo',
  ('Client', 'phone') => '99 9.9999-9999',
  ('Client', 'email') => 'email@exemplo.com',
  ('Vendor', 'name') => 'Nome do vendedor',
  ('Vendor', 'phone') => '99 9.9999-9999',
  ('Vendor', 'whatsapp') => '99 9.9999-9999',
  ('Vendor', 'email') => 'vendedor@email.com',
  ('Vendor', 'notes') => 'Observações sobre o vendedor',
  ('Supply', 'name') => 'Ex: Filamento PLA Branco',
  ('Supply', 'purchase_link') => 'https://...',
  ('Equipment', 'name') => 'Ex: A1 001',
  ('Equipment', 'model') => 'Ex: Bambu Lab A1',
  ('Equipment', 'power_watts') => 'Ex: 350',
  ('Equipment', 'estimated_lifespan_hours') => 'Ex: 10000',
  ('Equipment', 'operational_cost_per_hour') => 'Ex: 1,50',
  ('CustomerOrder', 'title') => 'Ex: 50 chaveiros personalizados',
  ('CustomerOrder', 'contact') => '99 9.9999-9999',
  ('CustomerOrder', 'description') =>
    'Descreva peças, cores, medidas e acabamento esperado',
  _ => null,
};

String? _helperFor(String entity, String key) => switch ((entity, key)) {
  ('Equipment', 'operational_cost_per_hour') =>
    'Ocupação, supervisão, desgaste e manutenção preventiva da impressora',
  _ => null,
};

String? _suffixFor(String key) => switch (key) {
  'estimated_lifespan_hours' => 'horas',
  'commission_percent' || 'margin_percent' || 'percentage' => '%',
  _ => null,
};

double _fieldWidth(
  String entity,
  FieldSpec field,
  double available,
  bool wide,
) {
  if (!wide) return available;
  if (field.kind == FieldKind.multiline ||
      field.kind == FieldKind.json ||
      field.kind == FieldKind.boolean ||
      field.key == 'color') {
    return available;
  }

  final fraction = switch ((entity, field.key)) {
    ('Client', 'name') || ('Client', 'cpf_cnpj') => 1.0,
    ('Client', 'street') => 2 / 3,
    ('Client', 'street_number') => 1 / 3,
    ('Client', 'city') ||
    ('Client', 'state') ||
    ('Client', 'zip_code') => 1 / 3,
    ('Equipment', 'purchase_value') ||
    ('Equipment', 'estimated_lifespan_hours') => .5,
    ('Equipment', _) => 1.0,
    ('Vendor', 'phone') || ('Vendor', 'whatsapp') => .5,
    ('Vendor', _) => 1.0,
    ('InventoryItem', 'name') => 1.0,
    _ => .5,
  };
  if (fraction == 1) return available;
  if (fraction == .5) return (available - 14) / 2;
  final third = (available - 28) / 3;
  return fraction > .5 ? third * 2 + 14 : third;
}

bool _isPercentageField(String key) =>
    key == 'commission_percent' ||
    key == 'margin_percent' ||
    key == 'percentage';

bool _isMoneyField(String entity, String key) {
  if (entity == 'Equipment' || entity == 'InventoryItem') return false;
  return key == 'value' ||
      key.endsWith('_value') ||
      key == 'cost' ||
      key.contains('price') ||
      key.contains('cost_per') ||
      key == 'purchase_value' ||
      key == 'fixed_value';
}

TextInputType _keyboardFor(FieldSpec field) {
  if (field.kind == FieldKind.number) {
    return const TextInputType.numberWithOptions(decimal: true);
  }
  if (field.key == 'email') return TextInputType.emailAddress;
  if (field.key == 'zip_code') return TextInputType.number;
  if (field.key == 'phone' || field.key == 'whatsapp') {
    return TextInputType.phone;
  }
  return TextInputType.text;
}

class _CepLookupButton extends StatelessWidget {
  const _CepLookupButton({
    required this.loading,
    required this.succeeded,
    required this.onPressed,
  });

  final bool loading;
  final bool succeeded;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.all(13),
        child: SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return IconButton(
      tooltip: 'Consultar CEP',
      onPressed: onPressed,
      icon: Icon(
        succeeded ? Icons.check_circle_outline : Icons.search,
        size: 20,
      ),
    );
  }
}

bool _isPhoneField(String key) =>
    key == 'phone' || key == 'whatsapp' || key == 'contact';

String _capitalize(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

String? _normalizeSelection(String entity, String key, String? value) {
  if (entity != 'Equipment' || key != 'equipment_type') return value;
  return switch (value) {
    'printer' => 'Impressora',
    'scanner' => 'Scanner',
    'post_processing' => 'Pós-processamento',
    'other' => 'Outro',
    _ => value,
  };
}
