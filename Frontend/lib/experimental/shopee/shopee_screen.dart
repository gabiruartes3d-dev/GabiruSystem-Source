import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../core/api_client.dart';
import '../../core/formatters.dart';
import '../../widgets/feedback.dart';
import '../../widgets/responsive_page_header.dart';
import 'shopee_api.dart';
import 'shopee_draft_dialog.dart';

class ShopeeScreen extends StatefulWidget {
  const ShopeeScreen({super.key, required this.api, this.initialSection = 0});
  final ApiClient api;
  final int initialSection;
  @override
  State<ShopeeScreen> createState() => _ShopeeScreenState();
}

class _ShopeeScreenState extends State<ShopeeScreen> {
  late final ShopeeApi _api = ShopeeApi(widget.api);
  late int _section = widget.initialSection;
  bool _loading = false, _acting = false, _enabled = true, _more = false;
  bool _productDialogOpen = false;
  String? _error;
  int _skip = 0;
  Map<String, dynamic>? _settings;
  List<Map<String, dynamic>> _products = [], _logs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final enabled = await _api.enabled();
      if (!mounted) return;
      setState(() => _enabled = enabled);
      if (!enabled) return;
      if (_section <= 1) {
        final settings = await _api.settings();
        if (mounted) setState(() => _settings = settings);
      } else if (_section == 2) {
        final page = await _api.products(_skip);
        if (mounted) {
          setState(() {
            _products = (page['items'] as List)
                .map((x) => Map<String, dynamic>.from(x as Map))
                .toList();
            _more = page['hasMore'] == true;
          });
        }
      } else {
        final logs = await _api.logs(_skip);
        if (mounted) {
          setState(() {
            _logs = logs;
            _more = logs.length == 50;
          });
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = shopeeError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _select(int section) {
    if (_loading || _acting || section == _section) return;
    setState(() {
      _section = section;
      _skip = 0;
      _more = false;
      _products = [];
      _logs = [];
    });
    _load();
  }

  Future<void> _testConnection() async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final result =
          await _api.request('/test-connection', method: 'POST') as Map;
      if (!mounted) return;
      if (result['success'] == true) {
        showSuccess(context, result['message'].toString());
      } else {
        setState(() => _error = result['message'].toString());
      }
      final settings = await _api.settings();
      if (mounted) setState(() => _settings = settings);
    } catch (error) {
      if (mounted) setState(() => _error = shopeeError(error));
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _openProduct(String id, {bool edit = false}) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final detail = await _api.detail(id);
      if (!mounted) return;
      setState(() => _productDialogOpen = true);
      if (edit) {
        final saved = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ShopeeDraftDialog(api: _api, detail: detail),
        );
        if (saved == true && mounted) {
          showSuccess(
            context,
            'Rascunho salvo na integração. Produto interno preservado.',
          );
          await _load();
        }
      } else {
        final product = detail['product'] as Map;
        final draft = detail['draft'] as Map?;
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(product['name']?.toString() ?? 'Produto'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Status Shopee: ${shopeeStatus(detail['status'])}'),
                    const SizedBox(height: 12),
                    Text('Preço interno: ${formatMoney(product['price'])}'),
                    Text(
                      'Estoque interno: ${formatNumber(product['stock'])} un.',
                    ),
                    Text(
                      'Peso interno: ${formatNumber(product['weightGrams'])} g',
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'ID externo: ${detail['externalProductId'] ?? 'Não publicado'}',
                    ),
                    Text(
                      'SKU externo: ${detail['externalSku'] ?? 'Não informado'}',
                    ),
                    Text(
                      'Última sincronização: ${_date(detail['lastSyncAt'])}',
                    ),
                    if (draft != null) ...[
                      const Divider(height: 28),
                      const Text(
                        'Rascunho exclusivo da Shopee',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text('Título: ${draft['title']}'),
                      Text('Preço: ${formatMoney(draft['price'])}'),
                      Text('Estoque: ${draft['stock']} un.'),
                      Text('Categoria: ${draft['categoryId']}'),
                      Text('Marca: ${draft['brand']}'),
                      Text('Atualizado em: ${_date(detail['updatedAt'])}'),
                    ] else
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text('Nenhum rascunho preparado.'),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Fechar'),
              ),
            ],
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = shopeeError(error));
    } finally {
      if (mounted) {
        setState(() {
          _acting = false;
          _productDialogOpen = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      key: const PageStorageKey('experimental-shopee'),
      padding: const EdgeInsets.all(20),
      children: [
        ResponsivePageHeader(
          icon: Icons.science_outlined,
          title: 'Integração Shopee',
          description: 'Opções em desenvolvimento • EXPERIMENTAL',
          actions: [
            OutlinedButton.icon(
              onPressed: _loading || _acting ? null : _load,
              icon: const Icon(Icons.refresh),
              label: const Text('Recarregar'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Card(
          color: colors.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Funcionalidade experimental',
                  style: TextStyle(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Esta integração ainda está em desenvolvimento e poderá sofrer alterações.',
                  style: TextStyle(color: colors.onPrimaryContainer),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (!_enabled)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Integração indisponível. Ela pode estar desativada, sem sessão válida ou no modo offline.',
              ),
            ),
          )
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in const [
                'Visão geral',
                'Configuração',
                'Produtos',
                'Logs',
              ].asMap().entries)
                ChoiceChip(
                  label: Text(entry.value),
                  selected: _section == entry.key,
                  onSelected: _loading || _acting
                      ? null
                      : (_) => _select(entry.key),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading || (_acting && !_productDialogOpen))
            const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 16),
              child: Card(
                color: colors.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _error!,
                    style: TextStyle(color: colors.onErrorContainer),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 12),
          if (_section == 0 && _settings != null) ..._overview(),
          if (_section == 1 && _settings != null)
            _ShopeeSettingsForm(
              api: _api,
              settings: _settings!,
              onSaved: _load,
            ),
          if (_section == 2) ..._productList(),
          if (_section == 3) ..._logList(),
        ],
      ],
    );
  }

  List<Widget> _overview() {
    final data = _settings!;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Status da integração: ${shopeeStatus(data['status'])}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              Text('Shop ID: ${data['shopId'] ?? 'Não informado'}'),
              Text('Partner ID: ${data['partnerId'] ?? 'Não informado'}'),
              Text(
                'Ambiente: ${data['environment'] == 'production' ? 'Produção' : 'Sandbox (testes)'}',
              ),
              Text('Último teste: ${_date(data['lastTestAt'])}'),
              Text('Última sincronização: ${_date(data['lastSyncAt'])}'),
              Text(
                'Validade do token: ${_date(data['tokenExpiresAt'], empty: 'Não informada')}',
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: _loading || _acting ? null : () => _select(1),
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Configurar integração'),
                  ),
                  const OutlinedButton(
                    onPressed: null,
                    child: Text('Conectar Shopee • em breve'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _loading || _acting || data['canTest'] != true
                        ? null
                        : _testConnection,
                    icon: const Icon(Icons.wifi_tethering),
                    label: const Text('Testar conexão'),
                  ),
                  const OutlinedButton(
                    onPressed: null,
                    child: Text('Sincronizar • em breve'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      const Text(
        'O teste de conexão consulta somente os dados da loja. Para habilitá-lo, configure as credenciais e um token válido no servidor. A conexão automática, publicação e sincronização ficam para uma próxima etapa.',
      ),
      const SizedBox(height: 12),
      const Text(
        'Produtos internos permanecem como fonte principal. Rascunhos da Shopee não alteram preços, estoque, vendas ou pedidos do GabiruSystem.',
      ),
    ];
  }

  List<Widget> _productList() => [
    const Text(
      'Publicação manual para testes',
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
    const SizedBox(height: 8),
    const Text(
      '“Publicar” prepara um rascunho. O envio real à Shopee ainda não está disponível. “Pendente” significa rascunho salvo, sem fila automática.',
    ),
    const SizedBox(height: 16),
    if (_products.isEmpty && !_loading)
      const Text('Nenhum produto disponível nesta página.'),
    for (final item in _products)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (item['product'] as Map)['name']?.toString() ?? 'Produto',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    Text(
                      'Preço: ${formatMoney((item['product'] as Map)['price'])}',
                    ),
                    Text(
                      'Estoque: ${formatNumber((item['product'] as Map)['stock'])} un.',
                    ),
                    Text('Shopee: ${shopeeStatus(item['status'])}'),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _acting || _loading
                          ? null
                          : () => _openProduct(
                              (item['product'] as Map)['id'].toString(),
                              edit: true,
                            ),
                      icon: const Icon(Icons.edit_note),
                      label: Text(
                        item['status'] == 'not_published'
                            ? 'Publicar • preparar'
                            : 'Atualizar rascunho',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: _acting || _loading
                          ? null
                          : () => _openProduct(
                              (item['product'] as Map)['id'].toString(),
                            ),
                      child: const Text('Ver detalhes'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    _pagination(),
  ];

  List<Widget> _logList() => [
    const Text(
      'Logs da integração',
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
    ),
    const SizedBox(height: 8),
    const Text(
      'Ações manuais, resultados e códigos de erro. Credenciais e respostas brutas não são exibidas.',
    ),
    const SizedBox(height: 16),
    if (_logs.isEmpty && !_loading)
      const Text('Nenhuma atividade registrada nesta página.'),
    for (final log in _logs)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_actionName(log['action'])} • ${log['result'] == 'success' ? 'Sucesso' : 'Erro'}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(_date(log['createdAt'])),
                const SizedBox(height: 8),
                Text(log['summary']?.toString() ?? ''),
                if (log['productId'] != null)
                  Text('Produto: ${log['productId']}'),
                if (log['errorCode'] != null)
                  SelectableText('Código: ${log['errorCode']}'),
              ],
            ),
          ),
        ),
      ),
    _pagination(),
  ];

  Widget _pagination() => Wrap(
    spacing: 12,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      OutlinedButton(
        onPressed: _skip == 0 || _loading || _acting
            ? null
            : () {
                setState(() => _skip -= 50);
                _load();
              },
        child: const Text('Anterior'),
      ),
      Text('Página ${_skip ~/ 50 + 1}'),
      OutlinedButton(
        onPressed: !_more || _loading || _acting
            ? null
            : () {
                setState(() => _skip += 50);
                _load();
              },
        child: const Text('Próxima'),
      ),
    ],
  );
}

String _date(Object? value, {String empty = 'Nunca'}) {
  final date = DateTime.tryParse(value?.toString() ?? '');
  return date == null
      ? empty
      : DateFormat('dd/MM/yyyy HH:mm').format(date.toLocal());
}

String _actionName(Object? value) => switch (value) {
  'save_settings' => 'Salvar configuração',
  'test_connection' => 'Testar conexão',
  'save_draft' => 'Salvar rascunho',
  'delete_draft' => 'Excluir rascunho',
  _ => 'Ação da integração',
};

class _ShopeeSettingsForm extends StatefulWidget {
  const _ShopeeSettingsForm({
    required this.api,
    required this.settings,
    required this.onSaved,
  });
  final ShopeeApi api;
  final Map<String, dynamic> settings;
  final Future<void> Function() onSaved;
  @override
  State<_ShopeeSettingsForm> createState() => _ShopeeSettingsFormState();
}

class _ShopeeSettingsFormState extends State<_ShopeeSettingsForm> {
  final _form = GlobalKey<FormState>();
  late final _partner = TextEditingController(
    text: widget.settings['partnerId']?.toString() ?? '',
  );
  late final _shop = TextEditingController(
    text: widget.settings['shopId']?.toString() ?? '',
  );
  late String _environment =
      widget.settings['environment']?.toString() ?? 'sandbox';
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _partner.dispose();
    _shop.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.saveSettings({
        'partnerId': int.parse(_partner.text),
        'shopId': int.parse(_shop.text),
        'environment': _environment,
      });
      if (mounted) {
        showSuccess(context, 'Configuração salva.');
        await widget.onSaved();
      }
    } catch (error) {
      if (mounted) setState(() => _error = shopeeError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _idField(TextEditingController controller, String label) =>
      TextFormField(
        controller: controller,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(15),
        ],
        decoration: InputDecoration(labelText: label),
        validator: (value) => (int.tryParse(value ?? '') ?? 0) <= 0
            ? 'Informe um identificador positivo.'
            : null,
      );

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Configuração da conta Shopee',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 20),
            _idField(_partner, 'Partner ID'),
            const SizedBox(height: 20),
            _idField(_shop, 'Shop ID'),
            const SizedBox(height: 20),
            DropdownButtonFormField<String>(
              initialValue: _environment,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Ambiente'),
              items: const [
                DropdownMenuItem(
                  value: 'sandbox',
                  child: Text('Sandbox (testes)'),
                ),
                DropdownMenuItem(value: 'production', child: Text('Produção')),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _environment = value!),
            ),
            const SizedBox(height: 24),
            const Text(
              'Credenciais protegidas no servidor',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'Partner Key, Access Token e Refresh Token são configurados pelo administrador no servidor. Nunca são enviados para esta tela. Os IDs e o ambiente precisam corresponder à loja autorizada.',
            ),
            const SizedBox(height: 12),
            Text(
              'Partner Key: ${widget.settings['hasPartnerKey'] == true ? 'Disponível' : 'Não configurada'}',
            ),
            Text(
              'Access Token: ${widget.settings['hasAccessToken'] == true ? 'Disponível' : 'Não configurado'}',
            ),
            Text(
              'Refresh Token: ${widget.settings['hasRefreshToken'] == true ? 'Disponível' : 'Não configurado'}',
            ),
            Text(
              'Expiração: ${_date(widget.settings['tokenExpiresAt'], empty: 'Não informada')}',
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 20),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Salvando...' : 'Salvar configuração'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
