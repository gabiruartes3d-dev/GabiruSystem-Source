import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../offline/local_database.dart';

class SyncQueueDialog extends StatelessWidget {
  const SyncQueueDialog({super.key, required this.api});

  final ApiClient api;

  static Future<void> show(BuildContext context, ApiClient api) =>
      showDialog<void>(
        context: context,
        builder: (_) => SyncQueueDialog(api: api),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: api,
    builder: (context, _) {
      final operations = api.syncQueueOperations();
      final pending = operations
          .where((item) => item['status'] != 'conflict')
          .length;
      final conflicts = operations.length - pending;
      final syncing = api.sync.phase == SyncPhase.syncing;
      final localOnly = api.dataMode == DataMode.localOnly;
      final canSync = pending > 0 && api.isOnline && !syncing && !localOnly;

      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 680,
            maxHeight: MediaQuery.sizeOf(context).height * .86,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 12, 14),
                child: Row(
                  children: [
                    Icon(
                      conflicts > 0
                          ? Icons.sync_problem
                          : Icons.cloud_sync_outlined,
                      color: conflicts > 0
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Fila de sincronização',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text('Veja o que ainda será enviado ao servidor.'),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      tooltip: 'Fechar',
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              _QueueSummary(
                pending: pending,
                conflicts: conflicts,
                online: api.isOnline,
                localOnly: localOnly,
              ),
              Flexible(
                child: operations.isEmpty
                    ? const _EmptyQueue()
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        itemCount: operations.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, index) =>
                            _OperationCard(operation: operations[index]),
                      ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Fechar'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: canSync ? api.synchronize : null,
                      icon: syncing
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync, size: 18),
                      label: Text(
                        syncing ? 'Sincronizando...' : 'Sincronizar agora',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _QueueSummary extends StatelessWidget {
  const _QueueSummary({
    required this.pending,
    required this.conflicts,
    required this.online,
    required this.localOnly,
  });

  final int pending;
  final int conflicts;
  final bool online;
  final bool localOnly;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final (icon, message, color) = localOnly
        ? (
            Icons.smartphone_outlined,
            'Modo somente local: os dados ficam neste aparelho.',
            colorScheme.primary,
          )
        : !online
        ? (
            Icons.cloud_off_outlined,
            'Sem internet: os itens serão enviados quando a conexão voltar.',
            Colors.orange,
          )
        : conflicts > 0
        ? (
            Icons.warning_amber_rounded,
            '$conflicts conflito(s) precisam ser revisado(s) em Configurações.',
            colorScheme.error,
          )
        : (
            Icons.schedule_outlined,
            pending == 0
                ? 'Todos os dados estão sincronizados.'
                : '$pending alteração(ões) aguardando envio.',
            colorScheme.primary,
          );

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: .25)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

class _EmptyQueue extends StatelessWidget {
  const _EmptyQueue();

  @override
  Widget build(BuildContext context) => const SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(24, 28, 24, 40),
    child: Column(
      children: [
        Icon(Icons.cloud_done_outlined, size: 52),
        SizedBox(height: 14),
        Text(
          'Nenhuma alteração pendente',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        SizedBox(height: 6),
        Text(
          'As modificações realizadas neste aparelho já foram enviadas.',
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}

class _OperationCard extends StatelessWidget {
  const _OperationCard({required this.operation});

  final Map<String, dynamic> operation;

  @override
  Widget build(BuildContext context) {
    final type = operation['operation']?.toString() ?? 'update';
    final entity = operation['entity']?.toString() ?? '';
    final values = Map<String, dynamic>.from(
      operation['values'] as Map? ?? const {},
    );
    final record = Map<String, dynamic>.from(
      operation['_local_record'] as Map? ?? const {},
    );
    final conflict = operation['status'] == 'conflict';
    final color = conflict
        ? Theme.of(context).colorScheme.error
        : _operationColor(type);
    final fields = values.entries
        .where((entry) => _visibleField(entry.key))
        .take(10)
        .toList();

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: .12),
          foregroundColor: color,
          child: Icon(_operationIcon(type), size: 20),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                _recordTitle(values, record, operation['record_id']),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            _StatusBadge(conflict: conflict),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            '${_operationLabel(type)} · ${_entityLabel(entity)} · ${_formatTimestamp(operation['created_at'])}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Divider(),
          if (type == 'delete')
            const _ChangeLine(
              label: 'Ação',
              value: 'O registro será excluído do servidor.',
            )
          else if (fields.isEmpty)
            const Text('Nenhum campo visível foi alterado.')
          else ...[
            Text(
              type == 'create'
                  ? 'Dados que serão cadastrados'
                  : 'Campos que serão atualizados',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            for (final field in fields)
              _ChangeLine(
                label: _fieldLabel(field.key),
                value: _displayValue(field.key, field.value),
              ),
            if (values.entries
                    .where((entry) => _visibleField(entry.key))
                    .length >
                fields.length)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Outros campos também fazem parte desta alteração.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
          if (conflict && operation['last_error'] != null) ...[
            const SizedBox(height: 10),
            Text(
              operation['last_error'].toString(),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.conflict});

  final bool conflict;

  @override
  Widget build(BuildContext context) {
    final color = conflict
        ? Theme.of(context).colorScheme.error
        : Colors.orange.shade700;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        conflict ? 'Conflito' : 'Pendente',
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ChangeLine extends StatelessWidget {
  const _ChangeLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 132,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

bool _visibleField(String key) {
  final normalized = key.toLowerCase();
  if (normalized.startsWith('_')) return false;
  if (const {
    'id',
    'created_date',
    'updated_date',
    'version',
    'client_mutation_id',
  }.contains(normalized)) {
    return false;
  }
  return !normalized.contains('image') &&
      !normalized.contains('upload') &&
      !normalized.contains('file');
}

String _recordTitle(
  Map<String, dynamic> values,
  Map<String, dynamic> record,
  Object? id,
) {
  const candidates = [
    'name',
    'title',
    'customer_name',
    'client_name',
    'order_number',
    'quote_number',
    'code',
    'sku',
    'description',
  ];
  for (final key in candidates) {
    final value = values[key]?.toString().trim();
    if (value?.isNotEmpty == true) return value!;
    final cached = record[key]?.toString().trim();
    if (cached?.isNotEmpty == true) return cached!;
  }
  final rawId = id?.toString() ?? 'registro';
  return rawId.length > 12 ? 'Registro ${rawId.substring(0, 8)}' : rawId;
}

String _displayValue(String key, Object? value) {
  final formatted = friendlyValue(key, value);
  return formatted.length > 120
      ? '${formatted.substring(0, 117)}...'
      : formatted;
}

String _formatTimestamp(Object? value) {
  final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (date == null) return 'agora';
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '$day/$month às $hour:$minute';
}

IconData _operationIcon(String operation) => switch (operation) {
  'create' => Icons.add_circle_outline,
  'delete' => Icons.delete_outline,
  _ => Icons.edit_outlined,
};

Color _operationColor(String operation) => switch (operation) {
  'create' => Colors.green,
  'delete' => Colors.red,
  _ => Colors.blue,
};

String _operationLabel(String operation) => switch (operation) {
  'create' => 'Criar',
  'delete' => 'Excluir',
  _ => 'Atualizar',
};

String _entityLabel(String entity) =>
    const {
      'Client': 'Cliente',
      'Product': 'Produto',
      'Category': 'Categoria',
      'Equipment': 'Equipamento',
      'Supply': 'Insumo',
      'Order': 'Ordem de produção',
      'CustomerOrder': 'Pedido',
      'Quote': 'Orçamento',
      'Sale': 'Venda',
      'Vendor': 'Vendedor',
      'MarketplaceFee': 'Taxa de marketplace',
      'FinancialEntry': 'Lançamento financeiro',
      'Inventory': 'Estoque',
      'Maintenance': 'Manutenção',
    }[entity] ??
    entity;

String _fieldLabel(String key) =>
    const {
      'name': 'Nome',
      'title': 'Título',
      'description': 'Descrição',
      'status': 'Status',
      'quantity': 'Quantidade',
      'price': 'Preço',
      'sale_price': 'Preço de venda',
      'cost': 'Custo',
      'total': 'Total',
      'phone': 'Telefone',
      'email': 'E-mail',
      'deadline': 'Prazo',
      'due_date': 'Vencimento',
      'notes': 'Observações',
      'client_name': 'Cliente',
      'customer_name': 'Cliente',
      'sku': 'SKU',
      'category': 'Categoria',
    }[key] ??
    key.replaceAll('_', ' ');
