import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../services/production_deadline_service.dart';
import 'app_search_field.dart';
import 'feedback.dart';
import 'legacy_form.dart';

class CustomerOrderDialog extends StatefulWidget {
  const CustomerOrderDialog({
    super.key,
    required this.api,
    required this.clients,
    this.initial,
  });

  final ApiClient api;
  final List<Map<String, dynamic>> clients;
  final Map<String, dynamic>? initial;

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required ApiClient api,
    required List<Map<String, dynamic>> clients,
    Map<String, dynamic>? initial,
  }) => showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        CustomerOrderDialog(api: api, clients: clients, initial: initial),
  );

  @override
  State<CustomerOrderDialog> createState() => _CustomerOrderDialogState();
}

class _CustomerOrderDialogState extends State<CustomerOrderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _guestName = TextEditingController();
  final _phone = TextEditingController();
  final _description = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _receivedDate = TextEditingController();
  final _deadline = TextEditingController();
  final _deadlineTime = TextEditingController(text: '18:00');
  final _estimatedProductionHours = TextEditingController();
  final _estimatedProductionMinutes = TextEditingController();
  final _safetyMarginHours = TextEditingController(text: '3');
  final _total = TextEditingController(text: '0');
  final _notes = TextEditingController();
  String _clientMode = 'registered';
  String _clientId = '';
  String _clientName = '';
  String _status = 'received';
  String _priority = 'normal';
  String _paymentStatus = 'pending';
  String _source = 'whatsapp';
  bool _saveGuest = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial ?? const <String, dynamic>{};
    _title.text = initial['title']?.toString() ?? '';
    _clientId = initial['client_id']?.toString() ?? '';
    _clientName = initial['client_name']?.toString() ?? '';
    _clientMode =
        initial['client_type']?.toString() ??
        (widget.initial == null
            ? 'registered'
            : _clientId.isNotEmpty
            ? 'registered'
            : 'guest');
    _guestName.text = _clientMode == 'guest' ? _clientName : '';
    _phone.text = formatPhone(initial['contact']);
    _description.text = initial['description']?.toString() ?? '';
    _quantity.text = initial['quantity']?.toString() ?? '1';
    _status = initial['status']?.toString() ?? 'received';
    _priority = initial['priority']?.toString() ?? 'normal';
    _paymentStatus = initial['payment_status']?.toString() ?? 'pending';
    _source = initial['source']?.toString() ?? 'whatsapp';
    _receivedDate.text =
        initial['received_date']?.toString() ??
        DateTime.now().toIso8601String().substring(0, 10);
    _deadline.text = initial['deadline']?.toString() ?? '';
    _deadlineTime.text = initial['deadline_time']?.toString() ?? '18:00';
    final estimated = asDouble(
      initial['estimated_production_minutes_manual'],
    ).round();
    _estimatedProductionHours.text = estimated > 0 ? '${estimated ~/ 60}' : '';
    _estimatedProductionMinutes.text = estimated > 0
        ? '${estimated.remainder(60)}'
        : '';
    _safetyMarginHours.text =
        (asDouble(initial['safety_margin_minutes']) > 0
                ? asDouble(initial['safety_margin_minutes']) / 60
                : 3)
            .toStringAsFixed(0);
    _total.text = initial['total_value']?.toString() ?? '0';
    _notes.text = initial['notes']?.toString() ?? '';
  }

  @override
  void dispose() {
    for (final controller in [
      _title,
      _guestName,
      _phone,
      _description,
      _quantity,
      _receivedDate,
      _deadline,
      _deadlineTime,
      _estimatedProductionHours,
      _estimatedProductionMinutes,
      _safetyMarginHours,
      _total,
      _notes,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate(TextEditingController controller) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(controller.text) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      controller.text = selected.toIso8601String().substring(0, 10);
    }
  }

  Future<void> _pickTime(TextEditingController controller) async {
    final parts = controller.text.split(':');
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 18,
        minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      ),
    );
    if (selected != null) {
      controller.text =
          '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_clientMode == 'registered' && _clientId.isEmpty) {
      showError(context, 'Selecione um cliente cadastrado.');
      return;
    }
    setState(() => _saving = true);
    try {
      var clientId = _clientMode == 'registered' ? _clientId : '';
      final clientName = _clientMode == 'registered'
          ? _clientName
          : _guestName.text.trim();
      final normalizedPhone = phoneDigits(_phone.text);
      if (_clientMode == 'guest' && _saveGuest) {
        final created = await widget.api.createEntity('Client', {
          'name': clientName,
          'phone': normalizedPhone,
        });
        clientId = created['id']?.toString() ?? '';
      }
      if (!mounted) return;
      final estimatedMinutes =
          (asDouble(_estimatedProductionHours.text) * 60 +
                  asDouble(_estimatedProductionMinutes.text))
              .round();
      final values = <String, dynamic>{
        if (widget.initial?['order_number'] != null)
          'order_number': widget.initial!['order_number'],
        'title': _title.text.trim(),
        'client_type': _clientMode == 'registered' || clientId.isNotEmpty
            ? 'registered'
            : 'guest',
        'client_id': clientId,
        'client_name': clientName,
        'contact': normalizedPhone,
        'description': _description.text.trim(),
        'quantity': asDouble(_quantity.text),
        'status': _status,
        'priority': _priority,
        'received_date': _receivedDate.text,
        'deadline': _deadline.text,
        'deadline_time': _deadlineTime.text,
        'estimated_production_minutes_manual': estimatedMinutes,
        'safety_margin_minutes': (asDouble(_safetyMarginHours.text) * 60)
            .round(),
        'total_value': asDouble(_total.text),
        'payment_status': _paymentStatus,
        'source': _source,
        'notes': _notes.text.trim(),
        if (_status == 'ready' || _status == 'delivered')
          'actual_completion_at':
              widget.initial?['actual_completion_at'] ??
              DateTime.now().toIso8601String(),
        if (_status == 'delivered')
          'actual_delivery_at':
              widget.initial?['actual_delivery_at'] ??
              DateTime.now().toIso8601String(),
      };
      final planning = const ProductionDeadlineService().calculate(values);
      if (planning.startBy != null) {
        values['production_start_deadline'] = planning.startBy!
            .toIso8601String();
      }
      Navigator.pop(context, values);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null ? 'Novo Pedido' : 'Editar Pedido',
    maxWidth: 760,
    onSubmit: _saving ? null : _submit,
    actions: [
      OutlinedButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      const SizedBox(width: 10),
      FilledButton(
        onPressed: _saving ? null : _submit,
        child: Text(_saving ? 'Salvando...' : 'Salvar pedido'),
      ),
    ],
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormSection(
            title: 'Cliente',
            description:
                'Escolha um cliente cadastrado ou informe apenas quem fez o pedido.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'registered',
                      icon: Icon(Icons.people_outline, size: 18),
                      label: Text('Cliente cadastrado'),
                    ),
                    ButtonSegment(
                      value: 'guest',
                      icon: Icon(Icons.person_add_alt_outlined, size: 18),
                      label: Text('Cliente avulso'),
                    ),
                  ],
                  selected: {_clientMode},
                  onSelectionChanged: (selection) => setState(() {
                    _clientMode = selection.first;
                    if (_clientMode == 'guest') {
                      _clientId = '';
                      _clientName = '';
                    }
                  }),
                ),
                const SizedBox(height: 14),
                if (_clientMode == 'registered')
                  AppSearchAutocomplete<Map<String, dynamic>>(
                    options: widget.clients,
                    displayStringForOption: (client) =>
                        client['name']?.toString() ?? 'Cliente',
                    searchTextForOption: (client) =>
                        '${client['name'] ?? ''} ${formatPhone(client['phone'])}',
                    initialValue: _clientName.isEmpty
                        ? null
                        : TextEditingValue(text: _clientName),
                    hintText: 'Buscar cliente por nome ou telefone...',
                    labelText: 'Cliente',
                    onSelected: (client) => setState(() {
                      _clientId = client['id']?.toString() ?? '';
                      _clientName = client['name']?.toString() ?? '';
                      _phone.text = formatPhone(client['phone']);
                    }),
                    onCleared: () => setState(() {
                      _clientId = '';
                      _clientName = '';
                      _phone.clear();
                    }),
                  )
                else ...[
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final name = TextFormField(
                        controller: _guestName,
                        decoration: const InputDecoration(
                          labelText: 'Nome',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: (value) => value?.trim().isEmpty == true
                            ? 'Informe o nome.'
                            : null,
                      );
                      final phone = TextFormField(
                        controller: _phone,
                        keyboardType: TextInputType.phone,
                        inputFormatters: const [PhoneInputFormatter()],
                        decoration: const InputDecoration(
                          labelText: 'Telefone',
                          hintText: '99 9.9999-9999',
                          prefixIcon: Icon(Icons.phone_outlined),
                        ),
                      );
                      return constraints.maxWidth >= 520
                          ? Row(
                              children: [
                                Expanded(child: name),
                                const SizedBox(width: 12),
                                Expanded(child: phone),
                              ],
                            )
                          : Column(
                              children: [
                                name,
                                const SizedBox(height: 12),
                                phone,
                              ],
                            );
                    },
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _saveGuest,
                    onChanged: (value) =>
                        setState(() => _saveGuest = value ?? false),
                    title: const Text(
                      'Salvar este cliente no cadastro de clientes',
                    ),
                    subtitle: const Text(
                      'O cliente será criado e vinculado a este pedido.',
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 22),
          FormSection(
            title: 'Identificação',
            child: Column(
              children: [
                TextFormField(
                  controller: _title,
                  decoration: const InputDecoration(
                    labelText: 'Título do pedido',
                    hintText: 'Ex: 50 chaveiros personalizados',
                  ),
                  validator: (value) => value?.trim().isEmpty == true
                      ? 'Informe o pedido.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _description,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Descrição',
                    hintText: 'Peças, cores, medidas e acabamento...',
                  ),
                  validator: (value) => value?.trim().isEmpty == true
                      ? 'Descreva o pedido.'
                      : null,
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth >= 620
                        ? (constraints.maxWidth - 24) / 3
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: width,
                          child: TextFormField(
                            controller: _quantity,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Quantidade',
                            ),
                            validator: (value) => asDouble(value) <= 0
                                ? 'Informe a quantidade.'
                                : null,
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: MoneyField(
                            controller: _total,
                            labelText: 'Valor total',
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _source,
                            decoration: const InputDecoration(
                              labelText: 'Origem',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'whatsapp',
                                child: Text('WhatsApp'),
                              ),
                              DropdownMenuItem(
                                value: 'instagram',
                                child: Text('Instagram'),
                              ),
                              DropdownMenuItem(
                                value: 'marketplace',
                                child: Text('Marketplace'),
                              ),
                              DropdownMenuItem(
                                value: 'website',
                                child: Text('Site'),
                              ),
                              DropdownMenuItem(
                                value: 'referral',
                                child: Text('Indicação'),
                              ),
                              DropdownMenuItem(
                                value: 'other',
                                child: Text('Outro'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _source = value ?? 'other'),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          FormSection(
            title: 'Acompanhamento',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth >= 620
                    ? (constraints.maxWidth - 24) / 3
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: width,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _status,
                        decoration: const InputDecoration(labelText: 'Status'),
                        items: const [
                          DropdownMenuItem(
                            value: 'received',
                            child: Text('Recebido'),
                          ),
                          DropdownMenuItem(
                            value: 'waiting_quote',
                            child: Text('Aguardando orçamento'),
                          ),
                          DropdownMenuItem(
                            value: 'approved',
                            child: Text('Aprovado'),
                          ),
                          DropdownMenuItem(
                            value: 'in_production',
                            child: Text('Em produção'),
                          ),
                          DropdownMenuItem(
                            value: 'ready',
                            child: Text('Pronto para entrega'),
                          ),
                          DropdownMenuItem(
                            value: 'delivered',
                            child: Text('Entregue'),
                          ),
                          DropdownMenuItem(
                            value: 'cancelled',
                            child: Text('Cancelado'),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _status = value ?? 'received'),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: TextFormField(
                        controller: _deadlineTime,
                        readOnly: true,
                        onTap: () => _pickTime(_deadlineTime),
                        decoration: const InputDecoration(
                          labelText: 'Hora da entrega',
                          suffixIcon: Icon(Icons.schedule, size: 18),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _estimatedProductionHours,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Produção estimada',
                                suffixText: 'h',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextFormField(
                              controller: _estimatedProductionMinutes,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                suffixText: 'min',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: TextFormField(
                        controller: _safetyMarginHours,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Margem de segurança',
                          suffixText: 'h',
                        ),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _priority,
                        decoration: const InputDecoration(
                          labelText: 'Prioridade',
                        ),
                        items: const [
                          DropdownMenuItem(value: 'low', child: Text('Baixa')),
                          DropdownMenuItem(
                            value: 'normal',
                            child: Text('Normal'),
                          ),
                          DropdownMenuItem(value: 'high', child: Text('Alta')),
                          DropdownMenuItem(
                            value: 'urgent',
                            child: Text('Urgente'),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _priority = value ?? 'normal'),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _paymentStatus,
                        decoration: const InputDecoration(
                          labelText: 'Pagamento',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'pending',
                            child: Text('Pendente'),
                          ),
                          DropdownMenuItem(
                            value: 'partial',
                            child: Text('Parcial'),
                          ),
                          DropdownMenuItem(value: 'paid', child: Text('Pago')),
                          DropdownMenuItem(
                            value: 'refunded',
                            child: Text('Estornado'),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _paymentStatus = value ?? 'pending'),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: TextFormField(
                        controller: _receivedDate,
                        readOnly: true,
                        onTap: () => _pickDate(_receivedDate),
                        decoration: const InputDecoration(
                          labelText: 'Recebido em',
                          suffixIcon: Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: TextFormField(
                        controller: _deadline,
                        readOnly: true,
                        onTap: () => _pickDate(_deadline),
                        decoration: const InputDecoration(
                          labelText: 'Prazo de entrega',
                          suffixIcon: Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: TextField(
                        controller: _notes,
                        decoration: const InputDecoration(
                          labelText: 'Observações',
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
