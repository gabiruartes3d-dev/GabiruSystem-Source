import 'package:flutter/material.dart';
import '../core/app_controller.dart';

class EnergySettingsPanel extends StatefulWidget {
  const EnergySettingsPanel({super.key, required this.controller});
  final AppController controller;
  @override
  State<EnergySettingsPanel> createState() => _EnergySettingsPanelState();
}

class _EnergySettingsPanelState extends State<EnergySettingsPanel> {
  late final TextEditingController _cnpj;
  late final TextEditingController _manual;
  late final TextEditingController _city;
  late final TextEditingController _state;
  late final TextEditingController _gridShare;
  late final TextEditingController _ownCost;
  late final TextEditingController _group;
  late final TextEditingController _consumerClass;
  late final TextEditingController _subclass;
  late final TextEditingController _modality;
  bool _solar = false;
  bool _automatic = true;
  bool _busy = false;
  String? _message;

  Map<String, dynamic> get _config =>
      widget.controller.company?['energy_config'] is Map
      ? Map<String, dynamic>.from(
          widget.controller.company!['energy_config'] as Map,
        )
      : <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    final c = _config;
    _cnpj = TextEditingController(
      text: c['distributor_cnpj']?.toString() ?? '',
    );
    _manual = TextEditingController(
      text: c['manual_rate_per_kwh']?.toString() ?? '',
    );
    _city = TextEditingController(
      text:
          c['municipality']?.toString() ??
          widget.controller.company?['city']?.toString() ??
          '',
    );
    _state = TextEditingController(
      text:
          c['state']?.toString() ??
          widget.controller.company?['state']?.toString() ??
          '',
    );
    _gridShare = TextEditingController(
      text: c['grid_share_percent']?.toString() ?? '100',
    );
    _ownCost = TextEditingController(
      text: c['own_energy_cost_per_kwh']?.toString() ?? '',
    );
    _group = TextEditingController(text: c['tariff_group']?.toString() ?? 'B1');
    _consumerClass = TextEditingController(
      text: c['consumer_class']?.toString() ?? 'RESIDENCIAL',
    );
    _subclass = TextEditingController(
      text: c['consumer_subclass']?.toString() ?? 'RESIDENCIAL',
    );
    _modality = TextEditingController(
      text: c['tariff_modality']?.toString() ?? 'CONVENCIONAL',
    );
    _solar = c['has_solar'] == true;
    _automatic = c['tariff_mode']?.toString() != 'manual';
  }

  @override
  void dispose() {
    for (final c in [
      _cnpj,
      _manual,
      _city,
      _state,
      _gridShare,
      _ownCost,
      _group,
      _consumerClass,
      _subclass,
      _modality,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double _number(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;
  Future<void> _save({Map<String, dynamic>? extra}) async {
    setState(() => _busy = true);
    try {
      final values = <String, dynamic>{
        ..._config,
        'distributor_cnpj': _cnpj.text.replaceAll(RegExp(r'\D'), ''),
        'municipality': _city.text.trim(),
        'state': _state.text.trim().toUpperCase(),
        'consumer_class': _consumerClass.text.trim().toUpperCase(),
        'consumer_subclass': _subclass.text.trim().toUpperCase(),
        'tariff_group': _group.text.trim().toUpperCase(),
        'tariff_modality': _modality.text.trim().toUpperCase(),
        'tariff_mode': _automatic ? 'automatic' : 'manual',
        'manual_rate_per_kwh': _number(_manual),
        'has_solar': _solar,
        'grid_share_percent': _number(_gridShare).clamp(0, 100),
        'own_energy_cost_per_kwh': _ownCost.text.trim().isEmpty
            ? null
            : _number(_ownCost),
        ...?extra,
      };
      await widget.controller.updateCompany({'energy_config': values});
      if (mounted) setState(() => _message = 'Configuração salva.');
    } catch (e) {
      if (mounted) setState(() => _message = 'Falha ao salvar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshTariff({required bool import}) async {
    final cnpj = _cnpj.text.replaceAll(RegExp(r'\D'), '');
    if (cnpj.length != 14) {
      setState(
        () => _message = 'Informe o CNPJ de 14 dígitos da distribuidora.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (import) {
        await widget.controller.api.request(
          '/api/energy/tariffs/update',
          method: 'POST',
          body: {'cnpj': cnpj},
        );
      }
      final rows =
          await widget.controller.api.request(
                '/api/energy/tariffs/current?cnpj=$cnpj',
              )
              as List;
      final applicable = rows
          .whereType<Map>()
          .map((x) => Map<String, dynamic>.from(x))
          .where(
            (x) =>
                x['tariffGroup']?.toString().toUpperCase() ==
                    _group.text.trim().toUpperCase() &&
                x['class']?.toString().toUpperCase() ==
                    _consumerClass.text.trim().toUpperCase() &&
                x['subclass']?.toString().toUpperCase() ==
                    _subclass.text.trim().toUpperCase() &&
                x['modality']?.toString().toUpperCase() ==
                    _modality.text.trim().toUpperCase() &&
                (x['detail']?.toString().toUpperCase().contains(
                      'CONSUMO ATIVO',
                    ) ??
                    true) &&
                (x['timeSlot']?.toString().isEmpty ?? true),
          )
          .toList();
      applicable.sort(
        (a, b) => (b['validFrom']?.toString() ?? '').compareTo(
          a['validFrom']?.toString() ?? '',
        ),
      );
      if (applicable.isEmpty) {
        throw StateError(
          'Não há tarifa vigente correspondente aos dados selecionados para este CNPJ.',
        );
      }
      final tariff = applicable.first;
      await _save(
        extra: {
          'official_tariff': tariff,
          'official_tariff_checked_at': DateTime.now()
              .toUtc()
              .toIso8601String(),
        },
      );
      if (mounted) {
        setState(
          () => _message =
              '${tariff['distributor']}: tarifa R\$ ${tariff['totalPerKwh']} /kWh, vigência ${tariff['validFrom']} a ${tariff['validUntil'] ?? 'sem data final'}.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _message = 'Tarifa indisponível: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tariff = _config['official_tariff'] is Map
        ? Map<String, dynamic>.from(_config['official_tariff'] as Map)
        : null;
    final admin = widget.controller.isAdmin || widget.controller.isSaasOwner;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Energia elétrica',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Usar tarifa oficial da ANEEL'),
              value: _automatic,
              onChanged: (v) => setState(() => _automatic = v),
            ),
            if (_automatic) ...[
              const Text('Distribuidora e enquadramento ANEEL'),
              TextField(
                controller: _cnpj,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'CNPJ da distribuidora',
                  helperText:
                      'Usado apenas quando você consultar ou importar a tarifa oficial.',
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _state,
                      decoration: const InputDecoration(
                        labelText: 'Estado (UF)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _city,
                      decoration: const InputDecoration(labelText: 'Município'),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _group,
                      decoration: const InputDecoration(
                        labelText: 'Grupo tarifário (ex.: B1)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _consumerClass,
                      decoration: const InputDecoration(
                        labelText: 'Classe de consumo',
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _subclass,
                      decoration: const InputDecoration(labelText: 'Subclasse'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _modality,
                      decoration: const InputDecoration(
                        labelText: 'Modalidade',
                      ),
                    ),
                  ),
                ],
              ),
            ] else
              TextField(
                controller: _manual,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Sua tarifa de energia (R\$/kWh)',
                  helperText:
                      'Informe o valor total cobrado por kWh na sua conta.',
                ),
              ),
            const SizedBox(height: 8),
            if (_automatic && tariff != null)
              Text(
                '${tariff['distributor']} • ${tariff['tariffGroup']} / ${tariff['class']} / ${tariff['subclass']} • R\$ ${tariff['totalPerKwh']}/kWh\nVigência ${tariff['validFrom']} a ${tariff['validUntil'] ?? '—'} • ${tariff['source']}\nImportada ${tariff['importedAt'] ?? '—'}',
              ),
            if (_automatic && tariff == null)
              const Text(
                'Nenhuma tarifa oficial foi selecionada. Atualize a tarifa ou use um valor manual.',
              ),
            if (_automatic && admin)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _refreshTariff(import: true),
                icon: const Icon(Icons.sync),
                label: Text(
                  _busy
                      ? 'Consultando ANEEL…'
                      : 'Atualizar/importar tarifas oficiais',
                ),
              ),
            if (_automatic && !admin)
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _refreshTariff(import: false),
                icon: const Icon(Icons.search),
                label: const Text('Consultar tarifas já importadas'),
              ),
            const Divider(height: 28),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Possui energia solar'),
              value: _solar,
              onChanged: (v) => setState(() => _solar = v),
            ),
            if (_solar) ...[
              TextField(
                controller: _gridShare,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Percentual de energia da rede (%)',
                  helperText: 'A geração própria é o percentual restante.',
                ),
              ),
              TextField(
                controller: _ownCost,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Custo configurado da energia própria (R\$/kWh)',
                  helperText:
                      'Inclua o custo de oportunidade desejado; o sistema não presume custo zero.',
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              'Estimativa usada: consumo × (fração da rede × tarifa + fração própria × custo próprio). Tarifa ANEEL é componente tarifário, sem tributos e cobranças adicionais.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_message!),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : () => _save(),
              child: Text(_busy ? 'Salvando…' : 'Salvar configuração'),
            ),
          ],
        ),
      ),
    );
  }
}
