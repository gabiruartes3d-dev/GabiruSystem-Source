import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../services/production_deadline_service.dart';
import '../widgets/app_search_field.dart';
import '../widgets/feedback.dart';
import '../widgets/record_action_menu.dart';
import '../widgets/order_wizard_dialog.dart';

class ProductionScreen extends StatefulWidget {
  const ProductionScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<ProductionScreen> createState() => _ProductionScreenState();
}

class _ProductionScreenState extends State<ProductionScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _equipments = [];
  List<Map<String, dynamic>> _clients = [];
  bool _loading = true;
  bool _hasLoaded = false;
  String _client = '';
  String _status = '';
  String _deadline = '';
  String _sort = 'recent';

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final result = await Future.wait([
        widget.api.list('Order'),
        widget.api.list('Product'),
        widget.api.list('Equipment'),
        widget.api.list('Client'),
      ]);
      if (mounted) {
        setState(() {
          _items = result[0];
          _products = result[1];
          _equipments = result[2];
          _clients = result[3];
        });
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _hasLoaded = true;
        });
      }
    }
  }

  List<Map<String, dynamic>> get _visible {
    final query = _search.text.trim();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final visible = _items.where((item) {
      final searchable =
          '${item['product_name'] ?? ''} ${item['client_name'] ?? ''} ${item['order_number'] ?? ''}';
      if (!searchableTextMatches(searchable, query)) return false;
      if (_client.isNotEmpty && item['client_name']?.toString() != _client) {
        return false;
      }
      if (_status.isNotEmpty && item['status']?.toString() != _status) {
        return false;
      }
      if (_deadline.isNotEmpty) {
        final parsed = DateTime.tryParse(item['deadline']?.toString() ?? '');
        if (parsed == null) return false;
        final date = DateTime(parsed.year, parsed.month, parsed.day);
        if (_deadline == 'overdue' &&
            (!date.isBefore(today) || item['status'] == 'finished')) {
          return false;
        }
        if (_deadline == 'today' && date != today) return false;
        if (_deadline == 'week' &&
            (date.isBefore(today) ||
                date.isAfter(today.add(const Duration(days: 7))))) {
          return false;
        }
        if (_deadline == 'month' &&
            (date.isBefore(today) ||
                date.isAfter(today.add(const Duration(days: 30))))) {
          return false;
        }
      }
      return true;
    }).toList();
    if (_sort == 'production') {
      visible.sort((a, b) {
        final productA = _products
            .where(
              (item) => item['id']?.toString() == a['product_id']?.toString(),
            )
            .firstOrNull;
        final productB = _products
            .where(
              (item) => item['id']?.toString() == b['product_id']?.toString(),
            )
            .firstOrNull;
        final service = const ProductionDeadlineService();
        final planA = service.calculate(a, product: productA);
        final planB = service.calculate(b, product: productB);
        final level = planA.sortWeight.compareTo(planB.sortWeight);
        if (level != 0) return level;
        return (planA.startBy ?? DateTime(9999)).compareTo(
          planB.startBy ?? DateTime(9999),
        );
      });
    } else if (_sort == 'delivery') {
      visible.sort(
        (a, b) => (a['deadline']?.toString() ?? '9999').compareTo(
          b['deadline']?.toString() ?? '9999',
        ),
      );
    }
    return visible;
  }

  Future<void> _create() async {
    final values = await OrderWizardDialog.show(
      context,
      products: _products,
      equipments: _equipments,
      clients: _clients,
    );
    if (values == null || !mounted) return;
    try {
      await widget.api.createEntity('Order', values);
      if (mounted) showSuccess(context, 'Ordem cadastrada com sucesso.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _edit(Map<String, dynamic> item) async {
    final values = await OrderWizardDialog.show(
      context,
      products: _products,
      equipments: _equipments,
      clients: _clients,
      initial: item,
    );
    if (values == null || !mounted) return;
    try {
      await widget.api.updateEntity('Order', item['id'].toString(), values);
      if (mounted) showSuccess(context, 'Alterações salvas.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _move(Map<String, dynamic> item, String status) async {
    if (item['status'] == status) return;
    try {
      await widget.api.updateEntity('Order', item['id'].toString(), {
        'status': status,
      });
      if (!mounted) return;
      setState(() {
        final index = _items.indexWhere(
          (candidate) => candidate['id'] == item['id'],
        );
        if (index >= 0) _items[index] = {..._items[index], 'status': status};
      });
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir ordem de produção?'),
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
      await widget.api.deleteEntity('Order', item['id'].toString());
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  String _clientPhone(Map<String, dynamic> order) {
    final client = _clients
        .where((c) => c['id']?.toString() == order['client_id']?.toString())
        .firstOrNull;
    return client?['whatsapp']?.toString() ??
        client?['phone']?.toString() ??
        '';
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final schedule = const ProductionDeadlineService().buildSchedule(
      orders: visible,
      products: _products,
      equipments: _equipments,
    );
    final clients =
        _items
            .map((item) => item['client_name']?.toString() ?? '')
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
          ..sort();

    return LayoutBuilder(
      builder: (context, constraints) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            constraints.maxWidth < 600 ? 16 : 24,
            24,
            constraints.maxWidth < 600 ? 16 : 24,
            28,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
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
                              child: const Icon(
                                Icons.factory_outlined,
                                size: 21,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Ordens de Produção',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Arraste os cards entre as colunas para alterar o status.',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        FilledButton.icon(
                          onPressed: _create,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Nova Ordem'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 220,
                          child: AppSearchField(
                            controller: _search,
                            hintText: 'Buscar ordem...',
                          ),
                        ),
                        SizedBox(
                          width: 190,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _client,
                            decoration: const InputDecoration(),
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Todos os clientes'),
                              ),
                              ...clients.map(
                                (value) => DropdownMenuItem(
                                  value: value,
                                  child: Text(value),
                                ),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _client = value ?? ''),
                          ),
                        ),
                        SizedBox(
                          width: 175,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _status,
                            decoration: const InputDecoration(),
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Todos os status'),
                              ),
                              ..._columns.map(
                                (column) => DropdownMenuItem(
                                  value: column.key,
                                  child: Text(column.label),
                                ),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _status = value ?? ''),
                          ),
                        ),
                        SizedBox(
                          width: 205,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _sort,
                            decoration: const InputDecoration(),
                            items: const [
                              DropdownMenuItem(
                                value: 'recent',
                                child: Text('Mais recentes'),
                              ),
                              DropdownMenuItem(
                                value: 'production',
                                child: Text('Prioridade de produção'),
                              ),
                              DropdownMenuItem(
                                value: 'delivery',
                                child: Text('Prazo de entrega'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _sort = value ?? 'recent'),
                          ),
                        ),
                        SizedBox(
                          width: 175,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _deadline,
                            decoration: const InputDecoration(),
                            items: const [
                              DropdownMenuItem(
                                value: '',
                                child: Text('Todos os prazos'),
                              ),
                              DropdownMenuItem(
                                value: 'today',
                                child: Text('Entrega hoje'),
                              ),
                              DropdownMenuItem(
                                value: 'week',
                                child: Text('Esta semana'),
                              ),
                              DropdownMenuItem(
                                value: 'month',
                                child: Text('Este mês'),
                              ),
                              DropdownMenuItem(
                                value: 'overdue',
                                child: Text('Atrasados'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _deadline = value ?? ''),
                          ),
                        ),
                        Text(
                          '${visible.length} ordens',
                          style: TextStyle(
                            fontSize: 14,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (!_loading) ...[
                      _CapacityPlannerPanel(schedule: schedule),
                      const SizedBox(height: 18),
                    ],
                    if (_loading)
                      const SizedBox(
                        height: 420,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else
                      SizedBox(
                        height: 520,
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: _columns.map((column) {
                              final columnItems = visible
                                  .where(
                                    (item) =>
                                        (item['status']?.toString() ?? 'new') ==
                                        column.key,
                                  )
                                  .toList();
                              return Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: SizedBox(
                                  width: 256,
                                  child: _KanbanColumn(
                                    column: column,
                                    items: columnItems,
                                    onMove: _move,
                                    onEdit: _edit,
                                    onDelete: _delete,
                                    clientPhoneFor: _clientPhone,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CapacityPlannerPanel extends StatelessWidget {
  const _CapacityPlannerPanel({required this.schedule});

  final ProductionSchedule schedule;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final capacityText = schedule.capacities.isEmpty
        ? 'Cadastre uma impressora disponível para calcular a capacidade.'
        : schedule.canAcceptMore
        ? 'Há capacidade para aceitar novos trabalhos nesta janela.'
        : 'Revise a fila antes de prometer um novo prazo.';
    return Card(
      child: ExpansionTile(
        initiallyExpanded: schedule.atRisk > 0 || schedule.unassigned > 0,
        leading: Icon(
          schedule.canAcceptMore
              ? Icons.event_available_outlined
              : Icons.warning_amber_outlined,
          color: schedule.canAcceptMore ? Colors.green : Colors.orange,
        ),
        title: const Text(
          'Planejamento de capacidade — próximos 7 dias',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          '$capacityText ${schedule.atRisk} em risco • ${schedule.unassigned} sem impressora.',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        children: [
          if (schedule.capacities.isNotEmpty)
            LayoutBuilder(
              builder: (context, constraints) => Wrap(
                spacing: 12,
                runSpacing: 12,
                children: schedule.capacities.map((capacity) {
                  final percent = capacity.utilization * 100;
                  final width = constraints.maxWidth >= 760
                      ? (constraints.maxWidth - 12) / 2
                      : constraints.maxWidth;
                  return SizedBox(
                    width: width,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: scheme.outlineVariant),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.print_outlined, size: 19),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    capacity.equipment['name']?.toString() ??
                                        'Impressora',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text('${percent.toStringAsFixed(0)}%'),
                              ],
                            ),
                            const SizedBox(height: 10),
                            LinearProgressIndicator(
                              value: capacity.utilization.clamp(0, 1),
                              color: percent >= 100
                                  ? scheme.error
                                  : percent >= 85
                                  ? Colors.orange
                                  : Colors.green,
                            ),
                            const SizedBox(height: 7),
                            Text(
                              '${(capacity.scheduledMinutes / 60).toStringAsFixed(1)} h programadas • livre em ${_scheduleDate(capacity.availableAt)}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          if (schedule.items.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Sequência calculada',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 6),
            ...schedule.items.take(12).map((item) {
              final color = switch (item.risk) {
                ProductionScheduleRisk.onTime => Colors.green,
                ProductionScheduleRisk.late => scheme.error,
                ProductionScheduleRisk.capacity => Colors.orange,
                ProductionScheduleRisk.unassigned => Colors.blueGrey,
              };
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: color.withValues(alpha: .12),
                  foregroundColor: color,
                  child: Icon(
                    item.risk == ProductionScheduleRisk.onTime
                        ? Icons.check
                        : Icons.priority_high,
                    size: 18,
                  ),
                ),
                title: Text(
                  item.order['order_number']?.toString().isNotEmpty == true
                      ? 'Pedido ${item.order['order_number']}'
                      : item.order['product_name']?.toString() ?? 'Produção',
                ),
                subtitle: Text(
                  '${item.equipment?['name'] ?? 'Sem impressora'} • ${item.estimatedMinutes} min • ${item.reason}',
                ),
                trailing: item.scheduledStart == null
                    ? const Text('Não agendado')
                    : Text(_scheduleDate(item.scheduledStart!)),
              );
            }),
          ],
        ],
      ),
    );
  }
}

String _scheduleDate(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')} '
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

class _KanbanColumn extends StatelessWidget {
  const _KanbanColumn({
    required this.column,
    required this.items,
    required this.onMove,
    required this.onEdit,
    required this.onDelete,
    required this.clientPhoneFor,
  });

  final _ColumnSpec column;
  final List<Map<String, dynamic>> items;
  final Future<void> Function(Map<String, dynamic>, String) onMove;
  final ValueChanged<Map<String, dynamic>> onEdit;
  final ValueChanged<Map<String, dynamic>> onDelete;
  final String Function(Map<String, dynamic>) clientPhoneFor;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: column.color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              column.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: column.color,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${items.length}',
                style: const TextStyle(fontSize: 11),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: DragTarget<Map<String, dynamic>>(
          onAcceptWithDetails: (details) => onMove(details.data, column.key),
          builder: (context, candidates, rejected) => AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: candidates.isEmpty
                  ? Colors.transparent
                  : column.color.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: items.isEmpty
                ? Center(
                    child: Text(
                      'Arraste aqui',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurfaceVariant.withValues(alpha: .45),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.zero,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      return Draggable<Map<String, dynamic>>(
                        data: item,
                        feedback: Material(
                          color: Colors.transparent,
                          child: SizedBox(
                            width: 244,
                            child: Opacity(
                              opacity: .9,
                              child: _OrderCard(
                                item: item,
                                onEdit: () {},
                                onDelete: () {},
                                clientPhone: '',
                              ),
                            ),
                          ),
                        ),
                        childWhenDragging: Opacity(
                          opacity: .35,
                          child: _OrderCard(
                            item: item,
                            onEdit: () => onEdit(item),
                            onDelete: () => onDelete(item),
                            clientPhone: clientPhoneFor(item),
                          ),
                        ),
                        child: _OrderCard(
                          item: item,
                          onEdit: () => onEdit(item),
                          onDelete: () => onDelete(item),
                          clientPhone: clientPhoneFor(item),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    ],
  );
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.item,
    required this.onEdit,
    required this.onDelete,
    required this.clientPhone,
  });

  final Map<String, dynamic> item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final String clientPhone;

  @override
  Widget build(BuildContext context) {
    final planning = const ProductionDeadlineService().calculate(item);
    final planningColor = switch (planning.level) {
      ProductionDeadlineLevel.late => Colors.red,
      ProductionDeadlineLevel.now => Colors.deepOrange,
      ProductionDeadlineLevel.today => Colors.orange,
      ProductionDeadlineLevel.approaching => Colors.amber.shade700,
      ProductionDeadlineLevel.running => Colors.blue,
      ProductionDeadlineLevel.completed => Colors.green,
      _ => Theme.of(context).colorScheme.primary,
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item['product_image']?.toString().isNotEmpty == true)
            SizedBox(
              height: 80,
              width: double.infinity,
              child: Image.network(
                item['product_image'].toString(),
                fit: BoxFit.contain,
                cacheWidth: 320,
                filterQuality: FilterQuality.low,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.drag_indicator,
                      size: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        item['product_name']?.toString() ?? 'Sem produto',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 17,
                      onSelected: (value) =>
                          value == 'edit' ? onEdit() : onDelete(),
                      itemBuilder: (_) => const [
                        EditRecordMenuItem(),
                        DeleteRecordMenuItem(),
                      ],
                    ),
                  ],
                ),
                if (item['order_number']?.toString().isNotEmpty == true)
                  Text(
                    item['order_number'].toString(),
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (_overdue(item))
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      '⚠ Prazo vencido',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.red,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (planning.level != ProductionDeadlineLevel.unscheduled) ...[
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: planningColor.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      planning.label,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: planningColor,
                      ),
                    ),
                  ),
                  if (planning.startBy != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Iniciar até ${formatDate(planning.startBy!.toIso8601String())} '
                        '${planning.startBy!.hour.toString().padLeft(2, '0')}:${planning.startBy!.minute.toString().padLeft(2, '0')}',
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                ],
                if (item['client_name']?.toString().isNotEmpty == true) ...[
                  const SizedBox(height: 6),
                  Text(
                    item['client_name'].toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  children: [
                    if (item['deadline'] != null)
                      Text(
                        '📅 ${formatDate(item['deadline'])}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    if (asDouble(item['quantity']) > 0)
                      Text(
                        '📦 Qtd: ${item['quantity']}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    if (asDouble(item['total_price']) > 0)
                      Text(
                        '💰 ${formatMoney(item['total_price'])}',
                        style: const TextStyle(fontSize: 11),
                      ),
                  ],
                ),
                if (item['custom_fields'] is List &&
                    (item['custom_fields'] as List).isNotEmpty) ...[
                  const Divider(height: 14),
                  ...(item['custom_fields'] as List).whereType<Map>().map(
                    (field) => Text(
                      '${field['key']}: ${field['value']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
                ],
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 32,
                        child: OutlinedButton(
                          onPressed: onEdit,
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 32),
                          ),
                          child: const Text(
                            'Detalhes',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    ),
                    if (clientPhone.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        onPressed: _whatsApp,
                        tooltip: 'Enviar status via WhatsApp',
                        icon: const Icon(Icons.chat_outlined, size: 16),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _overdue(Map<String, dynamic> order) {
    final date = DateTime.tryParse(order['deadline']?.toString() ?? '');
    return date != null &&
        date.isBefore(DateTime.now()) &&
        order['status'] != 'finished';
  }

  Future<void> _whatsApp() async {
    final phone = clientPhone.replaceAll(RegExp(r'\D'), '');
    final status =
        _columns.where((c) => c.key == item['status']).firstOrNull?.label ??
        item['status'] ??
        '';
    final message =
        'Olá! A ordem ${item['order_number'] ?? ''} de ${item['product_name'] ?? 'seu produto'} está com status: $status.';
    await launchUrl(
      Uri.parse(
        'https://wa.me/55$phone?text=${Uri.encodeQueryComponent(message)}',
      ),
      mode: LaunchMode.externalApplication,
    );
  }
}

class _ColumnSpec {
  const _ColumnSpec(this.key, this.label, this.color);

  final String key;
  final String label;
  final Color color;
}

const _columns = [
  _ColumnSpec('new', 'Novo', Color(0xFF6B7280)),
  _ColumnSpec('preparing', 'Preparando', Color(0xFFF59E0B)),
  _ColumnSpec('queued', 'Na fila', Color(0xFFF97316)),
  _ColumnSpec('in_production', 'Em produção', Color(0xFF3B82F6)),
  _ColumnSpec('post_production', 'Pós-produção', Color(0xFF6366F1)),
  _ColumnSpec('ready', 'Pronto', Color(0xFF22C55E)),
  _ColumnSpec('finished', 'Finalizado', Color(0xFF16A34A)),
];
