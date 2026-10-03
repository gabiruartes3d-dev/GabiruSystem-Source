import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/app_controller.dart';
import '../core/api_client.dart';
import '../core/calculations.dart';
import '../offline/local_database.dart';
import '../services/local_backup_service.dart';
import '../widgets/notification_settings_panel.dart';
import '../widgets/app_update_panel.dart';
import '../widgets/app_version_admin_panel.dart';
import '../widgets/saas_plan_pricing_panel.dart';
import '../widgets/feedback.dart';
import '../widgets/energy_settings_panel.dart';

bool isValidCpfCnpj(String value) {
  final digits = value.replaceAll(RegExp(r'\D'), '');
  if ((digits.length != 11 && digits.length != 14) ||
      RegExp(r'^(\d)\1+$').hasMatch(digits)) {
    return false;
  }
  final numbers = digits.split('').map(int.parse).toList();
  int check(List<int> weights) {
    final sum = List.generate(
      weights.length,
      (index) => numbers[index] * weights[index],
    ).reduce((left, right) => left + right);
    final rest = sum % 11;
    return rest < 2 ? 0 : 11 - rest;
  }

  if (digits.length == 11) {
    return numbers[9] == check([10, 9, 8, 7, 6, 5, 4, 3, 2]) &&
        numbers[10] == check([11, 10, 9, 8, 7, 6, 5, 4, 3, 2]);
  }
  return numbers[12] == check([5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]) &&
      numbers[13] == check([6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2]);
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _fullName;
  late final TextEditingController _companyName;
  late final TextEditingController _city;
  late final TextEditingController _state;
  late final TextEditingController _margin;
  late final TextEditingController _hourlyRate;
  bool _savingProfile = false;
  bool _savingCompany = false;
  bool _savingBiometrics = false;
  bool _formattingStore = false;
  bool _loadingAzureUsage = false;
  Map<String, dynamic>? _azureUsage;
  Object? _azureUsageError;

  @override
  void initState() {
    super.initState();
    _fullName = TextEditingController(
      text: widget.controller.user?['full_name']?.toString(),
    );
    _companyName = TextEditingController(
      text: widget.controller.company?['name']?.toString(),
    );
    _city = TextEditingController(
      text: widget.controller.company?['city']?.toString(),
    );
    _state = TextEditingController(
      text: widget.controller.company?['state']?.toString(),
    );
    _margin = TextEditingController(
      text: widget.controller.company?['default_margin']?.toString() ?? '30',
    );
    _hourlyRate = TextEditingController(
      text: companyHourlyRate(widget.controller.company).toStringAsFixed(2),
    );
    widget.controller.api.addListener(_apiChanged);
    if (widget.controller.isSaasOwner) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadAzureUsage());
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.controller.refreshBiometricAvailability(),
      );
    }
  }

  @override
  void dispose() {
    widget.controller.api.removeListener(_apiChanged);
    _fullName.dispose();
    _companyName.dispose();
    _city.dispose();
    _state.dispose();
    _margin.dispose();
    _hourlyRate.dispose();
    super.dispose();
  }

  void _apiChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _syncNow() async {
    await widget.controller.api.synchronize();
    if (!mounted) return;
    final sync = widget.controller.api.sync;
    if (sync.conflicts > 0) {
      showError(context, 'Há ${sync.conflicts} conflito(s) para revisar.');
    } else {
      showSuccess(context, 'Sincronização concluída.');
    }
  }

  Future<void> _reviewConflicts() async {
    final conflicts = widget.controller.api.syncConflicts();
    if (conflicts.isEmpty) {
      showSuccess(context, 'Não há conflitos pendentes.');
      return;
    }
    for (final conflict in conflicts) {
      if (!mounted) return;
      final entity = conflict['entity']?.toString() ?? 'registro';
      final id = conflict['record_id']?.toString() ?? '';
      final local =
          widget.controller.api.local.get(entity, id) ?? conflict['values'];
      final serverPayload = conflict['server_record'];
      final server = serverPayload is Map && serverPayload['record'] is Map
          ? serverPayload['record']
          : serverPayload;
      final choice = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Conflito de sincronização'),
          content: SizedBox(
            width: 680,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('$entity • $id'),
                  const SizedBox(height: 14),
                  const Text(
                    'Versão deste aparelho',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  SelectableText(
                    const JsonEncoder.withIndent('  ').convert(local),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Versão do servidor',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  SelectableText(
                    const JsonEncoder.withIndent('  ').convert(server),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Manter servidor'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Manter local'),
            ),
          ],
        ),
      );
      if (choice == null) return;
      await widget.controller.api.resolveConflict(
        conflict['operation_id'].toString(),
        keepLocal: choice,
      );
    }
    if (mounted) showSuccess(context, 'Conflitos revisados.');
  }

  Future<void> _changeDataMode(DataMode mode) async {
    if (mode == widget.controller.api.dataMode) return;
    final goingLocal = mode == DataMode.localOnly;
    DataMergeStrategy? mergeStrategy;
    if (!goingLocal) {
      final preview = widget.controller.api.previewLocalOnlyMigration();
      if (!preview.isEmpty) {
        mergeStrategy = await _chooseMergeStrategy(
          preview,
          title: 'Migrar dados locais para a nuvem',
          description:
              'Uma cópia automática será criada antes da migração. Revise os registros encontrados e escolha como tratar conflitos.',
        );
        if (mergeStrategy == null || !mounted) return;
      }
    }
    final confirmed = mergeStrategy != null
        ? true
        : await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(
                goingLocal
                    ? 'Ativar modo somente local?'
                    : 'Voltar ao modo sincronizado?',
              ),
              content: Text(
                goingLocal
                    ? 'Os dados desse modo ficam apenas neste aparelho e não são enviados automaticamente ao servidor. Os dados já armazenados serão copiados para uma área separada.'
                    : 'Os dados criados no modo somente local continuarão separados. Eles não serão enviados automaticamente para a nuvem.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(
                    goingLocal
                        ? 'Ativar e copiar dados'
                        : 'Voltar ao sincronizado',
                  ),
                ),
              ],
            ),
          );
    if (confirmed != true || !mounted) return;
    try {
      final copied = await widget.controller.changeDataMode(
        mode,
        copyCachedData: goingLocal,
        mergeStrategy: mergeStrategy,
      );
      if (mounted) {
        showSuccess(
          context,
          goingLocal
              ? 'Modo local ativado. $copied registro(s) copiado(s).'
              : copied > 0
              ? 'Modo sincronizado ativado. $copied registro(s) migrado(s) e colocado(s) na fila.'
              : 'Modo sincronizado ativado.',
        );
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<String?> _askBackupPassword({required String title}) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Senha do backup',
            helperText: 'Mínimo de 8 caracteres. Guarde esta senha.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Continuar'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _exportBackup() async {
    final password = await _askBackupPassword(
      title: 'Criar backup criptografado',
    );
    if (password == null || !mounted) return;
    try {
      final path = await LocalBackupService(
        widget.controller.api.local,
      ).exportEncrypted(password);
      if (mounted && path != null) {
        showSuccess(context, 'Backup salvo com segurança.');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _restoreBackup() async {
    final password = await _askBackupPassword(
      title: 'Restaurar backup criptografado',
    );
    if (password == null || !mounted) return;
    try {
      final service = LocalBackupService(widget.controller.api.local);
      final backup = await service.openEncrypted(password);
      if (backup == null || !mounted) return;
      final preview = service.preview(backup);
      final strategy = await _chooseMergeStrategy(
        preview,
        title: 'Prévia da restauração',
        description:
            'Nenhum dado foi alterado. Escolha como incorporar o conteúdo deste backup ao modo atual.',
      );
      if (strategy == null || !mounted) return;
      await widget.controller.api.local.createAutomaticSnapshot();
      final count = await service.importLoaded(backup, strategy);
      if (mounted) {
        showSuccess(context, '$count registro(s) restaurado(s).');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<DataMergeStrategy?> _chooseMergeStrategy(
    DataImportPreview preview, {
    required String title,
    required String description,
  }) => showDialog<DataMergeStrategy>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(description),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(label: Text('${preview.total} registro(s)')),
                  Chip(label: Text('${preview.newRecords} novo(s)')),
                  Chip(label: Text('${preview.duplicates} duplicado(s)')),
                  Chip(label: Text('${preview.conflicts} conflito(s)')),
                ],
              ),
              if (preview.entities.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  preview.entities.entries
                      .map((entry) => '${entry.key}: ${entry.value}')
                      .join(' • '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 18),
              const Text(
                'Se houver conflito de ID:',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              _MergeChoice(
                icon: Icons.phone_android_outlined,
                title: 'Manter este aparelho',
                subtitle: 'Substitui a versão existente pelo dado importado.',
                onTap: () =>
                    Navigator.pop(context, DataMergeStrategy.keepLocal),
              ),
              _MergeChoice(
                icon: Icons.cloud_outlined,
                title: 'Manter o que já existe',
                subtitle: 'Importa somente registros novos e ignora conflitos.',
                onTap: () =>
                    Navigator.pop(context, DataMergeStrategy.keepServer),
              ),
              _MergeChoice(
                icon: Icons.copy_all_outlined,
                title: 'Criar uma cópia',
                subtitle: 'Preserva as duas versões com IDs diferentes.',
                onTap: () =>
                    Navigator.pop(context, DataMergeStrategy.duplicateLocal),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
      ],
    ),
  );

  Future<void> _saveProfile() async {
    setState(() => _savingProfile = true);
    try {
      await widget.controller.updateProfile(_fullName.text);
      if (mounted) showSuccess(context, 'Perfil atualizado.');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _savingProfile = false);
    }
  }

  Future<void> _saveCompany() async {
    setState(() => _savingCompany = true);
    try {
      await widget.controller.updateCompany({
        'name': _companyName.text.trim(),
        'city': _city.text.trim(),
        'state': _state.text.trim(),
        'default_margin':
            double.tryParse(_margin.text.replaceAll(',', '.')) ?? 30,
        'hourly_rate': companyHourlyRate({'hourly_rate': _hourlyRate.text}),
      });
      if (mounted) showSuccess(context, 'Empresa atualizada.');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _savingCompany = false);
    }
  }

  Future<void> _formatStore() async {
    if (_formattingStore) return;
    final companyName =
        widget.controller.company?['name']?.toString() ?? 'esta loja';
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _FormatStoreDialog(companyName: companyName),
    );
    if (confirmed != true || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    setState(() => _formattingStore = true);
    try {
      final result = await widget.controller.formatStore();
      final failedFiles = int.tryParse('${result['failedFiles']}') ?? 0;
      final failedRemoteFolders =
          int.tryParse('${result['failedRemoteFolders']}') ?? 0;
      final cleanupFailures = failedFiles + failedRemoteFolders;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            cleanupFailures > 0
                ? 'Dados formatados. Parte dos arquivos exige limpeza manual no servidor.'
                : 'Sistema formatado. Faça o cadastro inicial da sua loja.',
          ),
          backgroundColor: cleanupFailures > 0 ? errorColor : null,
        ),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _formattingStore = false);
    }
  }

  Future<void> _loadAzureUsage() async {
    if (_loadingAzureUsage) return;
    setState(() {
      _loadingAzureUsage = true;
      _azureUsageError = null;
    });
    try {
      final usage = await widget.controller.api.systemUsage();
      if (mounted) setState(() => _azureUsage = usage);
    } catch (error) {
      if (mounted) setState(() => _azureUsageError = error);
    } finally {
      if (mounted) setState(() => _loadingAzureUsage = false);
    }
  }

  Future<void> _toggleBiometrics(bool enabled) async {
    if (_savingBiometrics) return;
    setState(() => _savingBiometrics = true);
    try {
      if (enabled) {
        final activated = await widget.controller.enableBiometricLogin();
        if (mounted && activated) {
          showSuccess(context, 'Entrada com digital ativada neste aparelho.');
        }
      } else {
        await widget.controller.disableBiometricLogin();
        if (mounted) showSuccess(context, 'Entrada com digital desativada.');
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _savingBiometrics = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    // Keeps the current scroll position when a setting changes and the
    // controller notifies the application tree.
    key: const PageStorageKey('settings-scroll'),
    padding: const EdgeInsets.all(24),
    children: [
      Text(
        'Configurações',
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 4),
      Text(
        'Gerencie seu perfil, sua empresa e as preferências do aplicativo.',
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 22),
      _PlanSummary(controller: widget.controller),
      const SizedBox(height: 16),
      _SubscriptionStatus(controller: widget.controller),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, constraints) {
          final profile = Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Meu perfil',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _fullName,
                    decoration: const InputDecoration(
                      labelText: 'Nome completo',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    enabled: false,
                    initialValue: widget.controller.user?['email']?.toString(),
                    decoration: const InputDecoration(
                      labelText: 'E-mail',
                      prefixIcon: Icon(Icons.mail_outline),
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _savingProfile ? null : _saveProfile,
                    child: Text(
                      _savingProfile ? 'Salvando...' : 'Salvar perfil',
                    ),
                  ),
                ],
              ),
            ),
          );
          final company = Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Minha empresa',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 18),
                  TextField(
                    controller: _companyName,
                    decoration: const InputDecoration(
                      labelText: 'Nome da empresa',
                      prefixIcon: Icon(Icons.business_outlined),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _city,
                          decoration: const InputDecoration(
                            labelText: 'Cidade',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _state,
                          maxLength: 2,
                          decoration: const InputDecoration(
                            labelText: 'UF',
                            counterText: '',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _margin,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Margem padrão (%)',
                      prefixIcon: Icon(Icons.percent),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _hourlyRate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Valor da hora de trabalho',
                      helperText:
                          'Ao salvar, os custos e preços dos produtos serão recalculados.',
                      prefixText: 'R\$ ',
                      suffixText: '/hora',
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _savingCompany ? null : _saveCompany,
                    child: Text(
                      _savingCompany ? 'Salvando...' : 'Salvar empresa',
                    ),
                  ),
                ],
              ),
            ),
          );
          return constraints.maxWidth >= 860
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: profile),
                    const SizedBox(width: 16),
                    Expanded(child: company),
                  ],
                )
              : Column(
                  children: [profile, const SizedBox(height: 16), company],
                );
        },
      ),
      const SizedBox(height: 16),
      if (widget.controller.isSaasOwner) ...[
        _AzureUsagePanel(
          usage: _azureUsage,
          error: _azureUsageError,
          loading: _loadingAzureUsage,
          onRefresh: _loadAzureUsage,
        ),
        const SizedBox(height: 16),
      ],
      EnergySettingsPanel(controller: widget.controller),
      const SizedBox(height: 16),
      NotificationSettingsPanel(service: widget.controller.notifications),
      const SizedBox(height: 16),
      AppUpdatePanel(service: widget.controller.updates),
      const SizedBox(height: 16),
      if (widget.controller.isSaasOwner) ...[
        AppVersionAdminPanel(
          api: widget.controller.api,
          currentVersionCode: 0,
        ),
        const SizedBox(height: 16),
        SaasPlanPricingPanel(api: widget.controller.api),
        const SizedBox(height: 16),
      ],
      _OfflineDataPanel(
        api: widget.controller.api,
        premium:
            widget.controller.hasPremiumFeatures ||
            widget.controller.canUseLocalDataMode,
        onSync: _syncNow,
        onConflicts: _reviewConflicts,
        onModeChanged: _changeDataMode,
        onExport: _exportBackup,
        onRestore: _restoreBackup,
      ),
      const SizedBox(height: 16),
      if (widget.controller.canFormatStore) ...[
        _StoreDangerPanel(
          formatting: _formattingStore,
          online: widget.controller.api.isOnline,
          synchronizing: widget.controller.api.synchronizing,
          onFormat: _formatStore,
        ),
        const SizedBox(height: 16),
      ],
      Card(
        child: Column(
          children: [
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
              SwitchListTile(
                secondary: _savingBiometrics
                    ? const SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.fingerprint),
                title: const Text('Entrar com digital'),
                subtitle: Text(
                  widget.controller.biometricAvailable
                      ? 'Proteja o acesso ao aplicativo com a biometria do aparelho.'
                      : 'Cadastre uma digital nas configurações do Android para ativar.',
                ),
                value: widget.controller.biometricEnabled,
                onChanged:
                    _savingBiometrics ||
                        (!widget.controller.biometricAvailable &&
                            !widget.controller.biometricEnabled)
                    ? null
                    : _toggleBiometrics,
              ),
              const Divider(height: 1),
            ],
            SwitchListTile(
              secondary: const Icon(Icons.dark_mode_outlined),
              title: const Text('Tema escuro'),
              subtitle: const Text(
                'Use cores mais confortáveis em ambientes com pouca luz.',
              ),
              value: widget.controller.darkMode,
              onChanged: widget.controller.toggleTheme,
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Servidor da API'),
              subtitle: Text(ApiClient.configuredBaseUrl),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(
                Icons.logout,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                'Sair da conta',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              onTap: widget.controller.logout,
            ),
          ],
        ),
      ),
    ],
  );
}

class _FormatStoreDialog extends StatefulWidget {
  const _FormatStoreDialog({required this.companyName});

  final String companyName;

  @override
  State<_FormatStoreDialog> createState() => _FormatStoreDialogState();
}

class _FormatStoreDialogState extends State<_FormatStoreDialog> {
  final _confirmation = TextEditingController();
  bool _matches = false;

  @override
  void dispose() {
    _confirmation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    icon: Icon(
      Icons.warning_amber_rounded,
      color: Theme.of(context).colorScheme.error,
      size: 34,
    ),
    title: const Text('Formatar todo o sistema?'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Esta ação apagará definitivamente todos os dados de “${widget.companyName}”.',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 14),
            const Text('Serão excluídos:'),
            const SizedBox(height: 8),
            const Text('• Produtos, insumos, equipamentos e estoque'),
            const Text('• Clientes, vendedores, pedidos e produção'),
            const Text('• Orçamentos, vendas e dados financeiros'),
            const Text('• Configurações, lembretes e histórico'),
            const Text('• Imagens e outros arquivos salvos no servidor'),
            const Text('• Cache, backup automático e fila offline local'),
            const SizedBox(height: 14),
            Text(
              'A conta de login será mantida. Depois da formatação, o aplicativo voltará ao cadastro inicial da loja. Esta ação não pode ser desfeita.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Digite FORMATAR para confirmar:',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 7),
            TextField(
              controller: _confirmation,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                hintText: 'FORMATAR',
                prefixIcon: Icon(Icons.delete_forever_outlined),
              ),
              onChanged: (value) =>
                  setState(() => _matches = value == 'FORMATAR'),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Cancelar'),
      ),
      FilledButton.icon(
        onPressed: _matches ? () => Navigator.pop(context, true) : null,
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.error,
          foregroundColor: Theme.of(context).colorScheme.onError,
        ),
        icon: const Icon(Icons.delete_forever_outlined),
        label: const Text('Apagar tudo e formatar'),
      ),
    ],
  );
}

class _StoreDangerPanel extends StatelessWidget {
  const _StoreDangerPanel({
    required this.formatting,
    required this.online,
    required this.synchronizing,
    required this.onFormat,
  });

  final bool formatting;
  final bool online;
  final bool synchronizing;
  final VoidCallback onFormat;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.errorContainer.withValues(alpha: .35),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.error.withValues(alpha: .65)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: scheme.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Área de risco da loja',
                    style: TextStyle(
                      color: scheme.onErrorContainer,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Formate o sistema para apagar todos os dados e arquivos desta loja e recomeçar pelo cadastro inicial. A conta de acesso será preservada.',
              style: TextStyle(color: scheme.onErrorContainer),
            ),
            if (!online) ...[
              const SizedBox(height: 8),
              Text(
                'Conecte-se à internet para apagar também os dados e arquivos do servidor.',
                style: TextStyle(
                  color: scheme.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: formatting || !online || synchronizing
                    ? null
                    : onFormat,
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                icon: formatting
                    ? const SizedBox.square(
                        dimension: 17,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.delete_forever_outlined),
                label: Text(formatting ? 'Formatando...' : 'Formatar sistema'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubscriptionStatus extends StatefulWidget {
  const _SubscriptionStatus({required this.controller});

  final AppController controller;

  @override
  State<_SubscriptionStatus> createState() => _SubscriptionStatusState();
}

class _SubscriptionStatusState extends State<_SubscriptionStatus> {
  Map<String, dynamic>? _status;
  bool _loading = true;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final status = await widget.controller.api.asaasPaymentStatus();
      if (mounted) setState(() => _status = status);
    } catch (_) {
      // A tela de planos continua utilizável mesmo sem o provedor.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cancel() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancelar renovação?'),
        content: const Text(
          'A renovação mensal será interrompida no Asaas. Se houver período já pago, o acesso permanece disponível até a data de validade.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancelar assinatura'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _cancelling = true);
    try {
      await widget.controller.api.cancelAsaasSubscription();
      await _load();
      if (mounted) showSuccess(context, 'Renovação cancelada.');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.controller.isSaasOwner) return const SizedBox.shrink();
    final payment = _status?['payment'] is Map
        ? Map<String, dynamic>.from(_status!['payment'] as Map)
        : null;
    final cancelled = payment?['status'] == 'CANCELLED';
    final recurring = payment?['willRenew'] == true;
    final expiresAt = DateTime.tryParse(
      payment?['planExpiresAt']?.toString() ?? '',
    );
    final dueDate = DateTime.tryParse(payment?['dueDate']?.toString() ?? '');
    final formatter = DateFormat('dd/MM/yyyy');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: _loading
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: CircularProgressIndicator(),
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.autorenew_outlined),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Assinatura e renovação',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _load,
                        tooltip: 'Atualizar situação',
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (payment == null)
                    const Text(
                      'Nenhuma assinatura recorrente foi encontrada para esta empresa.',
                    )
                  else ...[
                    Text(
                      cancelled
                          ? 'Assinatura cancelada'
                          : recurring
                          ? 'Renovação mensal ativa'
                          : 'Assinatura sem renovação ativa',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: cancelled
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (expiresAt != null)
                      Text(
                        'Acesso válido até: ${formatter.format(expiresAt.toLocal())}',
                      ),
                    if (dueDate != null && !cancelled)
                      Text(
                        'Próxima cobrança: ${formatter.format(dueDate.toLocal())}',
                      ),
                    if (cancelled)
                      const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Text('Não haverá novas cobranças.'),
                      ),
                    if (recurring) ...[
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: _cancelling ? null : _cancel,
                        icon: _cancelling
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.cancel_outlined),
                        label: Text(
                          _cancelling ? 'Cancelando...' : 'Cancelar renovação',
                        ),
                      ),
                    ],
                  ],
                ],
              ),
      ),
    );
  }
}

class _PlanSummary extends StatelessWidget {
  const _PlanSummary({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final plan = controller.currentPlan;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.primaryContainer.withValues(alpha: .45),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.workspace_premium_outlined, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Plano ${plan.name}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  plan.monthlyPrice == 0
                      ? 'Grátis'
                      : 'R\$ ${plan.monthlyPrice.toStringAsFixed(2).replaceAll('.', ',')}/mês',
                  style: TextStyle(
                    color: scheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              plan.description,
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: plan.highlights
                  .map(
                    (item) => Chip(
                      avatar: const Icon(Icons.check_circle_outline, size: 17),
                      label: Text(item),
                    ),
                  )
                  .toList(),
            ),
            if (!controller.isSaasOwner && plan.tier != 'enterprise') ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _showAsaasPixDialog(context, controller),
                icon: const Icon(Icons.pix_outlined),
                label: const Text('Assinar ou mudar plano por PIX'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _showAsaasPixDialog(
  BuildContext context,
  AppController controller,
) async {
  var selectedTier = controller.planTier == 'free'
      ? 'starter'
      : controller.planTier;
  final cpfCnpj = TextEditingController();
  var loading = false;
  Map<String, dynamic>? pix;
  String? error;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) {
        final selectedPlan = controller.planFor(selectedTier);
        final copyPaste = pix?['copyPaste']?.toString() ?? '';
        final image = pix?['encodedImage']?.toString() ?? '';
        final expiresAt = pix?['expiresAt']?.toString() ?? '';
        Uint8List? qrBytes;
        try {
          if (image.isNotEmpty) {
            qrBytes = base64Decode(
              image.contains(',') ? image.split(',').last : image,
            );
          }
        } catch (_) {}
        return AlertDialog(
          title: const Text('Assinar por PIX'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pix == null) ...[
                    const Text(
                      'Escolha o plano. O acesso é liberado automaticamente após a confirmação do PIX.',
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: selectedTier,
                      decoration: const InputDecoration(labelText: 'Plano'),
                      items: controller.availablePlans
                          .where((plan) => plan.tier != 'free')
                          .map(
                            (plan) => DropdownMenuItem(
                              value: plan.tier,
                              child: Text(
                                '${plan.name} — R\$ ${plan.monthlyPrice.toStringAsFixed(2).replaceAll('.', ',')}/mês',
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: loading
                          ? null
                          : (value) =>
                                setDialogState(() => selectedTier = value!),
                    ),
                    const SizedBox(height: 12),
                    Text(selectedPlan.description),
                    if ((controller.planDiscountLabel(selectedTier) ?? '')
                        .isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          controller.planDiscountLabel(selectedTier)!,
                          style: TextStyle(
                            color: Theme.of(dialogContext).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: cpfCnpj,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'CPF ou CNPJ do responsável',
                        helperText:
                            'Usado somente para criar a cobrança no Asaas.',
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Pague R\$ ${selectedPlan.monthlyPrice.toStringAsFixed(2).replaceAll('.', ',')} para ativar o plano ${selectedPlan.name}.',
                    ),
                    const SizedBox(height: 14),
                    if (qrBytes != null)
                      Center(
                        child: Image.memory(qrBytes, width: 220, height: 220),
                      ),
                    const SizedBox(height: 8),
                    if (expiresAt.isNotEmpty)
                      Text(
                        'QR PIX válido até $expiresAt.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(
                            dialogContext,
                          ).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    if (expiresAt.isNotEmpty) const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: copyPaste.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(
                                ClipboardData(text: copyPaste),
                              );
                              if (dialogContext.mounted) {
                                ScaffoldMessenger.of(
                                  dialogContext,
                                ).showSnackBar(
                                  const SnackBar(
                                    content: Text('Código PIX copiado.'),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.content_copy_outlined),
                      label: const Text('Copiar código PIX'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: loading
                          ? null
                          : () async {
                              setDialogState(() {
                                loading = true;
                                error = null;
                              });
                              try {
                                final document = cpfCnpj.text.replaceAll(
                                  RegExp(r'\D'),
                                  '',
                                );
                                final result = await controller.api
                                    .createAsaasPixPayment(
                                      selectedTier,
                                      cpfCnpj: document,
                                    );
                                setDialogState(
                                  () => pix = Map<String, dynamic>.from(
                                    result['pix'] as Map,
                                  ),
                                );
                              } catch (exception) {
                                setDialogState(
                                  () => error = exception
                                      .toString()
                                      .replaceFirst('Exception: ', ''),
                                );
                              } finally {
                                if (dialogContext.mounted) {
                                  setDialogState(() => loading = false);
                                }
                              }
                            },
                      icon: const Icon(Icons.refresh_outlined),
                      label: const Text('Atualizar QR PIX'),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Após o pagamento, mantenha o aplicativo aberto ou atualize esta tela. A confirmação é feita automaticamente.',
                      style: TextStyle(
                        color: Theme.of(
                          dialogContext,
                        ).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(dialogContext).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: loading ? null : () => Navigator.pop(dialogContext),
              child: const Text('Fechar'),
            ),
            if (pix == null)
              FilledButton.icon(
                onPressed: loading
                    ? null
                    : () async {
                        setDialogState(() {
                          loading = true;
                          error = null;
                        });
                        try {
                          final document = cpfCnpj.text.replaceAll(
                            RegExp(r'\D'),
                            '',
                          );
                          if (!isValidCpfCnpj(document)) {
                            setDialogState(
                              () => error =
                                  'CPF/CNPJ inválido. Confira os números antes de gerar o PIX.',
                            );
                            return;
                          }
                          final result = await controller.api
                              .createAsaasPixPayment(
                                selectedTier,
                                cpfCnpj: document,
                              );
                          setDialogState(
                            () => pix = Map<String, dynamic>.from(
                              result['pix'] as Map,
                            ),
                          );
                        } catch (exception) {
                          setDialogState(
                            () => error = exception.toString().replaceFirst(
                              'Exception: ',
                              '',
                            ),
                          );
                        } finally {
                          if (dialogContext.mounted) {
                            setDialogState(() => loading = false);
                          }
                        }
                      },
                icon: loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.qr_code_2_outlined),
                label: const Text('Gerar PIX'),
              ),
          ],
        );
      },
    ),
  );
  cpfCnpj.dispose();
}

class _OfflineDataPanel extends StatelessWidget {
  const _OfflineDataPanel({
    required this.api,
    required this.premium,
    required this.onSync,
    required this.onConflicts,
    required this.onModeChanged,
    required this.onExport,
    required this.onRestore,
  });

  final ApiClient api;
  final bool premium;
  final VoidCallback onSync;
  final VoidCallback onConflicts;
  final ValueChanged<DataMode> onModeChanged;
  final VoidCallback onExport;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final sync = api.sync;
    final localOnly = api.dataMode == DataMode.localOnly;
    final scheme = Theme.of(context).colorScheme;
    final color = sync.conflicts > 0
        ? scheme.error
        : !api.isOnline && !localOnly
        ? Colors.orange
        : Colors.green;
    final status = localOnly
        ? 'Somente local'
        : sync.phase == SyncPhase.syncing
        ? 'Sincronizando...'
        : !api.isOnline
        ? 'Sem internet — trabalhando offline'
        : sync.pending > 0
        ? '${sync.pending} alteração(ões) pendente(s)'
        : 'Sincronizado';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  localOnly ? Icons.smartphone_outlined : Icons.sync,
                  color: color,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Dados, modo offline e backup',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                Chip(
                  avatar: Icon(Icons.circle, size: 10, color: color),
                  label: Text(status),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              localOnly
                  ? 'Os dados estão em uma área local separada e não são enviados ao servidor.'
                  : 'O aplicativo salva primeiro neste aparelho e sincroniza automaticamente quando há internet.',
            ),
            if (sync.lastSync != null) ...[
              const SizedBox(height: 6),
              Text(
                'Última sincronização: ${sync.lastSync!.toLocal()}',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
            if (sync.conflicts > 0) ...[
              const SizedBox(height: 10),
              Text(
                '${sync.conflicts} conflito(s) aguardando revisão. Nenhum dado foi descartado.',
                style: TextStyle(
                  color: scheme.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final mode = DropdownButtonFormField<DataMode>(
                  isExpanded: true,
                  initialValue: api.dataMode,
                  decoration: const InputDecoration(
                    labelText: 'Modo dos dados',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: DataMode.onlineSync,
                      child: Text('Sincronizado com a nuvem'),
                    ),
                    DropdownMenuItem(
                      value: DataMode.localOnly,
                      enabled: premium,
                      child: Text(
                        premium
                            ? 'Somente local (Premium)'
                            : 'Somente local — requer Premium',
                      ),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) onModeChanged(value);
                  },
                );
                final actions = Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: localOnly || !api.isOnline || api.synchronizing
                          ? null
                          : onSync,
                      icon: api.synchronizing
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync),
                      label: const Text('Sincronizar agora'),
                    ),
                    if (sync.conflicts > 0)
                      FilledButton.icon(
                        onPressed: onConflicts,
                        icon: const Icon(Icons.sync_problem),
                        label: const Text('Revisar conflitos'),
                      ),
                    OutlinedButton.icon(
                      onPressed: onExport,
                      icon: const Icon(Icons.lock_outline),
                      label: const Text('Criar backup'),
                    ),
                    OutlinedButton.icon(
                      onPressed: onRestore,
                      icon: const Icon(Icons.restore),
                      label: const Text('Restaurar'),
                    ),
                  ],
                );
                return constraints.maxWidth >= 760
                    ? Row(
                        children: [
                          Expanded(child: mode),
                          const SizedBox(width: 14),
                          actions,
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [mode, const SizedBox(height: 12), actions],
                      );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MergeChoice extends StatelessWidget {
  const _MergeChoice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      leading: Icon(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}

class _AzureUsagePanel extends StatelessWidget {
  const _AzureUsagePanel({
    required this.usage,
    required this.error,
    required this.loading,
    required this.onRefresh,
  });

  final Map<String, dynamic>? usage;
  final Object? error;
  final bool loading;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final azure = _asMap(usage?['azure']);
    final storage = _asMap(usage?['storage']);
    final runtime = _asMap(usage?['runtime']);
    final official = _asMap(usage?['official']);
    final officialMetrics = _asMap(official['metrics']);
    final billing = _asMap(official['billing']);
    final scheme = Theme.of(context).colorScheme;
    final plan = azure['plan']?.toString() ?? '—';
    final region = azure['region']?.toString() ?? '—';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(
                      Icons.cloud_outlined,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Uso da Azure',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text('Recursos consumidos pela API e pelos uploads.'),
                    ],
                  ),
                ),
                if (usage != null)
                  Chip(
                    avatar: const Icon(Icons.layers_outlined, size: 17),
                    label: Text(plan),
                  ),
                IconButton(
                  tooltip: 'Atualizar métricas',
                  onPressed: loading ? null : onRefresh,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (loading) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
            ],
            if (error != null && usage == null) ...[
              const SizedBox(height: 18),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: scheme.onErrorContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          error.toString(),
                          style: TextStyle(color: scheme.onErrorContainer),
                        ),
                      ),
                      TextButton(
                        onPressed: onRefresh,
                        child: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (usage != null) ...[
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  _InfoPill(
                    icon: Icons.dns_outlined,
                    text: azure['site_name']?.toString() ?? '—',
                  ),
                  _InfoPill(icon: Icons.public, text: region),
                  _InfoPill(
                    icon: Icons.computer_outlined,
                    text: azure['operating_system']?.toString() ?? '—',
                  ),
                ],
              ),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 700;
                  final width = wide
                      ? (constraints.maxWidth - 14) / 2
                      : constraints.maxWidth;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      SizedBox(
                        width: width,
                        child: _UsageProgress(
                          icon: Icons.storage_outlined,
                          title: 'Armazenamento persistente',
                          used: _asNum(storage['used_bytes']),
                          limit: _asNum(storage['limit_bytes']),
                          percent: _asNum(storage['usage_percent']),
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _UsageProgress(
                          icon: Icons.memory_outlined,
                          title: 'Memória da API',
                          used: _asNum(runtime['memory_bytes']),
                          limit: _asNum(runtime['memory_limit_bytes']),
                          percent: _asNum(runtime['memory_usage_percent']),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth >= 900
                      ? 4
                      : constraints.maxWidth >= 520
                      ? 2
                      : 1;
                  final itemWidth =
                      (constraints.maxWidth - ((columns - 1) * 12)) / columns;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _MetricTile(
                        width: itemWidth,
                        icon: Icons.cloud_upload_outlined,
                        label: 'Uploads',
                        value: _formatBytes(_asNum(storage['uploads_bytes'])),
                        detail:
                            '${_asInt(storage['uploads_file_count'])} arquivo(s)',
                      ),
                      _MetricTile(
                        width: itemWidth,
                        icon: Icons.timer_outlined,
                        label: 'API ativa',
                        value: _formatDuration(
                          _asNum(runtime['uptime_seconds']),
                        ),
                        detail: 'desde a última reinicialização',
                      ),
                      _MetricTile(
                        width: itemWidth,
                        icon: Icons.sync_alt,
                        label: 'Requisições',
                        value: _asInt(runtime['request_count']).toString(),
                        detail:
                            '${_asNum(runtime['average_request_ms']).toStringAsFixed(1)} ms em média',
                      ),
                      _MetricTile(
                        width: itemWidth,
                        icon: Icons.warning_amber_outlined,
                        label: 'Erros do servidor',
                        value: _asInt(runtime['server_error_count']).toString(),
                        detail: 'desde a última reinicialização',
                        danger: _asInt(runtime['server_error_count']) > 0,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              Text(
                'CPU acumulada: ${_formatDuration(_asNum(runtime['cpu_seconds']))} • '
                '${_asInt(storage['file_count'])} arquivo(s) no armazenamento',
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const Divider(height: 30),
              Row(
                children: [
                  const Icon(Icons.verified_outlined, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Métricas e custo oficiais da Azure',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  Chip(
                    label: Text(
                      official['configured'] == true
                          ? 'Identidade conectada'
                          : 'Configuração pendente',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (official['configured'] != true)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Text(
                      official['message']?.toString() ??
                          'Ative a identidade gerenciada e as permissões de leitura da Azure.',
                      style: TextStyle(color: scheme.onSecondaryContainer),
                    ),
                  ),
                )
              else
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 900
                        ? 4
                        : constraints.maxWidth >= 520
                        ? 2
                        : 1;
                    final width =
                        (constraints.maxWidth - (columns - 1) * 12) / columns;
                    final requests = _asMap(officialMetrics['requests']);
                    final http5xx = _asMap(officialMetrics['http5xx']);
                    final dataIn = _asMap(officialMetrics['data_in']);
                    final dataOut = _asMap(officialMetrics['data_out']);
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _MetricTile(
                          width: width,
                          icon: Icons.currency_exchange_outlined,
                          label: 'Custo no mês',
                          value: billing['available'] == true
                              ? '${billing['currency'] ?? 'BRL'} ${_asNum(billing['actual_cost']).toStringAsFixed(2)}'
                              : 'Sem permissão',
                          detail:
                              billing['message']?.toString() ??
                              'custo real acumulado',
                        ),
                        _MetricTile(
                          width: width,
                          icon: Icons.http_outlined,
                          label: 'Requisições Azure (7d)',
                          value: _asInt(requests['total']).toString(),
                          detail: 'Azure Monitor',
                        ),
                        _MetricTile(
                          width: width,
                          icon: Icons.error_outline,
                          label: 'HTTP 5xx Azure (7d)',
                          value: _asInt(http5xx['total']).toString(),
                          detail: 'falhas oficiais do App Service',
                          danger: _asInt(http5xx['total']) > 0,
                        ),
                        _MetricTile(
                          width: width,
                          icon: Icons.swap_vert_outlined,
                          label: 'Tráfego Azure (7d)',
                          value:
                              '${_formatBytes(_asNum(dataIn['total']))} / ${_formatBytes(_asNum(dataOut['total']))}',
                          detail: 'entrada / saída',
                        ),
                      ],
                    );
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _UsageProgress extends StatelessWidget {
  const _UsageProgress({
    required this.icon,
    required this.title,
    required this.used,
    required this.limit,
    required this.percent,
  });

  final IconData icon;
  final String title;
  final num used;
  final num limit;
  final num percent;

  @override
  Widget build(BuildContext context) {
    final progress = (percent / 100).clamp(0, 1).toDouble();
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text('${percent.toStringAsFixed(1)}%'),
              ],
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 8),
            Text(
              '${_formatBytes(used)} de ${limit > 0 ? _formatBytes(limit) : 'limite não informado'}',
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    this.danger = false,
  });

  final double width;
  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = danger ? scheme.error : scheme.primary;
    return Container(
      width: width,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: scheme.onSurfaceVariant)),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [Icon(icon, size: 17), const SizedBox(width: 7), Text(text)],
    ),
  );
}

Map<String, dynamic> _asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

num _asNum(Object? value) => value is num ? value : num.tryParse('$value') ?? 0;

int _asInt(Object? value) => _asNum(value).round();

String _formatBytes(num bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
}

String _formatDuration(num seconds) {
  final duration = Duration(seconds: seconds.round());
  if (duration.inDays > 0) {
    return '${duration.inDays}d ${duration.inHours.remainder(24)}h';
  }
  if (duration.inHours > 0) {
    return '${duration.inHours}h ${duration.inMinutes.remainder(60)}min';
  }
  if (duration.inMinutes > 0) return '${duration.inMinutes}min';
  return '${duration.inSeconds}s';
}
