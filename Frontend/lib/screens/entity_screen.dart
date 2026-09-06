import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../models/entity_config.dart';
import '../widgets/app_search_field.dart';
import '../widgets/customer_order_dialog.dart';
import '../widgets/entity_form_dialog.dart';
import '../widgets/feedback.dart';
import '../widgets/record_action_menu.dart';

class EntityScreen extends StatefulWidget {
  const EntityScreen({
    super.key,
    required this.api,
    required this.config,
    this.recordFilter,
    this.overrideTitle,
  });

  final ApiClient api;
  final EntityConfig config;
  final bool Function(Map<String, dynamic>)? recordFilter;
  final String? overrideTitle;

  @override
  State<EntityScreen> createState() => _EntityScreenState();
}

class _EntityScreenState extends State<EntityScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _hasLoaded = false;

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _load();
  }

  @override
  void didUpdateWidget(covariant EntityScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.entity != widget.config.entity ||
        oldWidget.overrideTitle != widget.overrideTitle) {
      _search.clear();
      _load();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // Preserve the current list during background synchronization. Showing a
    // full-page loader after every save made the screen appear to restart.
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final items = await widget.api.list(
        widget.config.entity,
        sort: widget.config.defaultSort,
      );
      if (mounted) setState(() => _items = items);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  List<Map<String, dynamic>> get _visible {
    final query = _search.text.trim();
    final result = _items.where((item) {
      if (widget.recordFilter != null && !widget.recordFilter!(item)) {
        return false;
      }
      if (query.isEmpty) return true;
      return searchableTextMatches(item.values.join(' '), query);
    }).toList();
    return result;
  }

  Future<void> _create() async {
    List<Map<String, dynamic>>? clients;
    if (widget.config.entity == 'CustomerOrder') {
      clients = await widget.api.list('Client', sort: 'name');
      if (!mounted) return;
    }
    final values = widget.config.entity == 'CustomerOrder'
        ? await CustomerOrderDialog.show(
            context,
            api: widget.api,
            clients: clients!,
          )
        : await EntityFormDialog.show(context, widget.config);
    if (values == null || !mounted) return;
    try {
      await widget.api.createEntity(widget.config.entity, values);
      if (mounted) {
        showSuccess(
          context,
          '${_capitalize(widget.config.singular)} cadastrado com sucesso.',
        );
      }
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _edit(Map<String, dynamic> item) async {
    List<Map<String, dynamic>>? clients;
    if (widget.config.entity == 'CustomerOrder') {
      clients = await widget.api.list('Client', sort: 'name');
      if (!mounted) return;
    }
    final values = widget.config.entity == 'CustomerOrder'
        ? await CustomerOrderDialog.show(
            context,
            api: widget.api,
            clients: clients!,
            initial: item,
          )
        : await EntityFormDialog.show(context, widget.config, initial: item);
    if (values == null || !mounted) return;
    try {
      await widget.api.updateEntity(
        widget.config.entity,
        item['id'].toString(),
        values,
      );
      if (mounted) showSuccess(context, 'Alterações salvas.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Excluir ${widget.config.singular}?'),
        content: const Text('Esta ação não pode ser desfeita.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.deleteEntity(
        widget.config.entity,
        item['id'].toString(),
      );
      if (mounted) showSuccess(context, 'Registro excluído.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _showDetails(Map<String, dynamic> item) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          item[widget.config.primaryField]?.toString() ?? widget.config.title,
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: widget.config.fields
                  .where(
                    (field) => item[field.key]?.toString().isNotEmpty == true,
                  )
                  .map(
                    (field) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(field.label),
                      subtitle: Text(
                        _displayValue(
                          widget.config,
                          field.key,
                          item[field.key],
                        ),
                      ),
                    ),
                  )
                  .toList(),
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

  Future<void> _updateShoppingItem(
    Map<String, dynamic> item,
    String key,
    String value,
  ) async {
    try {
      await widget.api.updateEntity(
        widget.config.entity,
        item['id'].toString(),
        {key: value},
      );
      if (mounted) showSuccess(context, 'Item atualizado.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final title = widget.overrideTitle ?? widget.config.title;
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktopTable = constraints.maxWidth >= 760;
        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              constraints.maxWidth < 600 ? 16 : 24,
              24,
              constraints.maxWidth < 600 ? 16 : 24,
              32,
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _PageHeader(
                        title: title,
                        description:
                            widget.config.description ??
                            _descriptionFor(widget.config.entity),
                        icon: widget.config.icon,
                        action: widget.config.readOnly
                            ? null
                            : FilledButton.icon(
                                onPressed: _create,
                                icon: const Icon(Icons.add, size: 18),
                                label: Text(
                                  'Novo ${_capitalize(widget.config.singular)}',
                                ),
                              ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Flexible(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 320),
                              child: AppSearchField(
                                controller: _search,
                                hintText: _searchHint(
                                  widget.config.entity,
                                  title,
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${visible.length} ${visible.length == 1 ? widget.config.singular : title.toLowerCase()}',
                            style: TextStyle(
                              fontSize: 14,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_loading)
                        const SizedBox(
                          height: 300,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (visible.isEmpty)
                        _EmptyState(
                          icon: widget.config.icon,
                          hasSearch: _search.text.isNotEmpty,
                          onCreate: widget.config.readOnly ? null : _create,
                        )
                      else if (desktopTable)
                        _EntityTable(
                          items: visible,
                          config: widget.config,
                          onDetails: _showDetails,
                          onEdit: widget.config.readOnly ? null : _edit,
                          onDelete: widget.config.readOnly ? null : _delete,
                        )
                      else
                        ...visible.map(
                          (item) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _EntityCard(
                              item: item,
                              config: widget.config,
                              onEdit: widget.config.readOnly
                                  ? null
                                  : () => _edit(item),
                              onDelete: widget.config.readOnly
                                  ? null
                                  : () => _delete(item),
                              onDetails: () => _showDetails(item),
                              onShoppingUpdate:
                                  widget.config.entity == 'ShoppingListItem'
                                  ? (key, value) =>
                                        _updateShoppingItem(item, key, value)
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({
    required this.title,
    required this.description,
    required this.icon,
    this.action,
  });

  final String title;
  final String description;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 16,
    runSpacing: 14,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: .09),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              size: 21,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
      ?action,
    ],
  );
}

class _EntityTable extends StatelessWidget {
  const _EntityTable({
    required this.items,
    required this.config,
    this.onDetails,
    this.onEdit,
    this.onDelete,
  });

  final List<Map<String, dynamic>> items;
  final EntityConfig config;
  final ValueChanged<Map<String, dynamic>>? onDetails;
  final ValueChanged<Map<String, dynamic>>? onEdit;
  final ValueChanged<Map<String, dynamic>>? onDelete;

  @override
  Widget build(BuildContext context) {
    final fields = config.displayFields.take(5).toList();
    final headerColor = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF1B1D22)
        : const Color(0xFFFAFAFA);
    return LayoutBuilder(
      builder: (context, constraints) => ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: math.max(constraints.maxWidth, 760),
              child: DataTable(
                headingRowHeight: 44,
                dataRowMinHeight: 52,
                dataRowMaxHeight: 58,
                horizontalMargin: 16,
                columnSpacing: 22,
                dividerThickness: 1,
                headingRowColor: WidgetStatePropertyAll(headerColor),
                headingTextStyle: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                columns: [
                  DataColumn(label: Text(_primaryHeader(config.entity))),
                  ...fields.map(
                    (key) => DataColumn(label: Text(_fieldLabel(config, key))),
                  ),
                  const DataColumn(label: SizedBox(width: 32)),
                ],
                rows: items.map((item) {
                  final primary = item[config.primaryField]?.toString();
                  final primaryText = primary?.isNotEmpty == true
                      ? primary!
                      : config.singular;
                  return DataRow(
                    onSelectChanged: onDetails == null
                        ? null
                        : (_) => onDetails!(item),
                    cells: [
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.primaryContainer,
                              foregroundColor: Theme.of(
                                context,
                              ).colorScheme.onPrimaryContainer,
                              child: Text(
                                primaryText.substring(0, 1).toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                primaryText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ...fields.map(
                        (key) => DataCell(
                          Text(
                            _displayValue(config, key, item[key]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      DataCell(
                        onEdit == null && onDelete == null
                            ? const SizedBox.shrink()
                            : PopupMenuButton<String>(
                                tooltip: 'Ações',
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.more_vert, size: 18),
                                onSelected: (value) {
                                  if (value == 'edit') onEdit?.call(item);
                                  if (value == 'delete') onDelete?.call(item);
                                },
                                itemBuilder: (_) => [
                                  if (onEdit != null)
                                    const PopupMenuItem(
                                      value: 'edit',
                                      child: Row(
                                        children: [
                                          Icon(Icons.edit_outlined, size: 18),
                                          SizedBox(width: 10),
                                          Text('Editar'),
                                        ],
                                      ),
                                    ),
                                  if (onDelete != null)
                                    const PopupMenuItem(
                                      value: 'delete',
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.delete_outline,
                                            size: 18,
                                            color: Colors.red,
                                          ),
                                          SizedBox(width: 10),
                                          Text(
                                            'Excluir',
                                            style: TextStyle(color: Colors.red),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EntityCard extends StatelessWidget {
  const _EntityCard({
    required this.item,
    required this.config,
    this.onEdit,
    this.onDelete,
    this.onDetails,
    this.onShoppingUpdate,
  });

  final Map<String, dynamic> item;
  final EntityConfig config;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onDetails;
  final Future<void> Function(String key, String value)? onShoppingUpdate;

  @override
  Widget build(BuildContext context) {
    final primary = item[config.primaryField]?.toString();
    final primaryText = primary?.isNotEmpty == true
        ? primary!
        : config.singular;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onDetails,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.primaryContainer,
                    child: Text(
                      primaryText.substring(0, 1).toUpperCase(),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      primaryText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  if (onEdit != null || onDelete != null)
                    PopupMenuButton<String>(
                      onSelected: (value) =>
                          value == 'edit' ? onEdit?.call() : onDelete?.call(),
                      itemBuilder: (_) => [
                        if (onEdit != null) const EditRecordMenuItem(),
                        if (onDelete != null) const DeleteRecordMenuItem(),
                      ],
                    ),
                ],
              ),
              const Divider(height: 24),
              if (config.entity == 'CustomerOrder') ...[
                _CustomerOrderDeadlineIndicator(item: item),
                const SizedBox(height: 8),
              ],
              ...config.displayFields
                  .take(5)
                  .map(
                    (key) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _fieldLabel(config, key),
                              style: TextStyle(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              _displayValue(config, key, item[key]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontWeight: FontWeight.w500,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              if (config.entity == 'ShoppingListItem' &&
                  onShoppingUpdate != null) ...[
                const Divider(height: 26),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final status in const {
                      'pending': 'Pendente',
                      'purchased': 'Comprado',
                      'cancelled': 'Cancelado',
                    }.entries)
                      ActionChip(
                        avatar: Icon(
                          status.key == 'purchased'
                              ? Icons.check_circle_outline
                              : status.key == 'cancelled'
                              ? Icons.cancel_outlined
                              : Icons.schedule_outlined,
                          size: 17,
                        ),
                        label: Text(status.value),
                        onPressed: () =>
                            onShoppingUpdate!('status', status.key),
                      ),
                    PopupMenuButton<String>(
                      onSelected: (value) =>
                          onShoppingUpdate!('priority', value),
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'low',
                          child: Text('Prioridade baixa'),
                        ),
                        PopupMenuItem(
                          value: 'normal',
                          child: Text('Prioridade normal'),
                        ),
                        PopupMenuItem(
                          value: 'high',
                          child: Text('Prioridade alta'),
                        ),
                        PopupMenuItem(
                          value: 'urgent',
                          child: Text('Prioridade urgente'),
                        ),
                      ],
                      child: const Chip(
                        avatar: Icon(Icons.flag_outlined, size: 17),
                        label: Text('Prioridade'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerOrderDeadlineIndicator extends StatelessWidget {
  const _CustomerOrderDeadlineIndicator({required this.item});
  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final deadline = _customerOrderDeadline(item);
    if (deadline == null) return const SizedBox.shrink();
    final status = item['status']?.toString() ?? '';
    final done = const {'delivered', 'cancelled', 'completed'}.contains(status);
    final difference = deadline.difference(DateTime.now());
    final (text, color, icon) = done
        ? ('Concluído', Colors.green, Icons.check_circle_outline)
        : difference.isNegative
        ? (
            'Atrasado há ${difference.abs().inDays == 0 ? 'menos de 1 dia' : '${difference.abs().inDays} dia(s)'}',
            Theme.of(context).colorScheme.error,
            Icons.warning_amber_rounded,
          )
        : difference.inHours <= 24
        ? (
            difference.inHours <= 0 ? 'Entrega agora' : 'Entrega hoje',
            Colors.orange,
            Icons.today_outlined,
          )
        : (
            'Entrega em ${difference.inDays} dia(s)',
            Theme.of(context).colorScheme.primary,
            Icons.schedule_outlined,
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 7),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

DateTime? _customerOrderDeadline(Map<String, dynamic> item) {
  final date = DateTime.tryParse(item['deadline']?.toString() ?? '');
  if (date == null) return null;
  final time = item['deadline_time']?.toString().split(':') ?? const [];
  return DateTime(
    date.year,
    date.month,
    date.day,
    time.isNotEmpty ? int.tryParse(time.first) ?? 18 : 18,
    time.length > 1 ? int.tryParse(time[1]) ?? 0 : 0,
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.hasSearch,
    this.onCreate,
  });

  final IconData icon;
  final bool hasSearch;
  final VoidCallback? onCreate;

  @override
  Widget build(BuildContext context) => Container(
    height: 300,
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 36, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(
            hasSearch
                ? 'Nenhum resultado encontrado'
                : 'Nenhum registro cadastrado',
          ),
          if (!hasSearch && onCreate != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onCreate,
              icon: const Icon(Icons.add, size: 17),
              label: const Text('Cadastrar agora'),
            ),
          ],
        ],
      ),
    ),
  );
}

String _fieldLabel(EntityConfig config, String key) {
  for (final field in config.fields) {
    if (field.key == key) return field.label;
  }
  return switch (key) {
    'action' => 'Ação',
    'entity_id' => 'Registro',
    'user_email' => 'Usuário',
    'timestamp' => 'Data',
    'changes' => 'Alterações',
    _ => key.replaceAll('_', ' '),
  };
}

String _displayValue(EntityConfig config, String key, Object? value) {
  for (final field in config.fields) {
    if (field.key == key && field.kind == FieldKind.select) {
      return field.options[value?.toString()] ?? friendlyValue(key, value);
    }
  }
  return friendlyValue(key, value);
}

String _primaryHeader(String entity) => switch (entity) {
  'Client' => 'Nome',
  'Product' => 'Produto',
  'Order' => 'Ordem',
  'CustomerOrder' => 'Pedido',
  'FinancialEntry' => 'Descrição',
  _ => 'Nome',
};

String _descriptionFor(String entity) => switch (entity) {
  'Client' => 'Gerencie seus clientes e informações de contato.',
  'Product' => 'Gerencie seus produtos e peças para impressão 3D.',
  'Category' => 'Organize os produtos e insumos por categorias.',
  'Equipment' => 'Gerencie suas impressoras 3D e equipamentos.',
  'Supply' => 'Gerencie filamentos, peças e outras matérias-primas.',
  'Order' => 'Acompanhe suas ordens e vendas.',
  'CustomerOrder' =>
    'Registre os pedidos recebidos e acompanhe prazos, prioridades e pagamentos.',
  'Quote' => 'Crie e acompanhe orçamentos para seus clientes.',
  'Vendor' => 'Cadastre e gerencie os vendedores da sua empresa.',
  'FinancialEntry' => 'Controle contas a pagar, receber e o fluxo de caixa.',
  'InventoryItem' => 'Controle de insumos, peças e materiais',
  'AuditLog' => 'Histórico de alterações no sistema',
  _ => 'Gerencie os registros desta seção.',
};

String _searchHint(String entity, String title) => switch (entity) {
  'Client' => 'Buscar por nome, telefone, e-mail...',
  'Product' => 'Buscar produtos...',
  'Order' => 'Buscar ordem...',
  'CustomerOrder' => 'Buscar pedido, cliente ou número...',
  'Supply' => 'Buscar insumo...',
  'Vendor' => 'Buscar vendedor...',
  _ => 'Buscar em $title...',
};

String _capitalize(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
