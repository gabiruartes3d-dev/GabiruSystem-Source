import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../services/notification_service.dart';
import '../widgets/feedback.dart';

class NotificationCenterScreen extends StatefulWidget {
  const NotificationCenterScreen({
    super.key,
    required this.service,
    required this.onOpenRelated,
  });

  final NotificationService service;
  final void Function(String entity, String? id) onOpenRelated;

  @override
  State<NotificationCenterScreen> createState() =>
      _NotificationCenterScreenState();
}

class _NotificationCenterScreenState extends State<NotificationCenterScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  String _category = '';

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    widget.service.refresh(silent: true);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _newReminder([Map<String, dynamic>? initial]) async {
    final values = await _ReminderDialog.show(context, initial: initial);
    if (values == null || !mounted) return;
    try {
      if (initial == null) {
        await widget.service.createReminder(values);
      } else {
        await widget.service.updateReminder(initial['id'].toString(), values);
      }
      if (mounted) showSuccess(context, 'Lembrete salvo e agendado.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.service,
    builder: (context, _) {
      final items = widget.service.notifications
          .where(
            (item) =>
                !const {'dismissed', 'resolved'}.contains(item['status']) &&
                (_category.isEmpty || item['category'] == _category),
          )
          .toList();
      return LayoutBuilder(
        builder: (context, constraints) => RefreshIndicator(
          onRefresh: widget.service.refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.all(constraints.maxWidth < 600 ? 16 : 24),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 16,
                        runSpacing: 12,
                        children: [
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Central de Notificações',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Prazos, produção, estoque e lembretes em um só lugar.',
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: widget.service.unreadCount == 0
                                    ? null
                                    : widget.service.markAllRead,
                                icon: const Icon(Icons.done_all),
                                label: const Text('Marcar todas como lidas'),
                              ),
                              FilledButton.icon(
                                onPressed: _newReminder,
                                icon: const Icon(Icons.add_alert_outlined),
                                label: const Text('Novo lembrete'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      TabBar(
                        controller: _tabs,
                        tabs: [
                          Tab(text: 'Notificações (${items.length})'),
                          Tab(
                            text:
                                'Lembretes (${widget.service.reminders.length})',
                          ),
                        ],
                      ),
                      SizedBox(
                        height: 620,
                        child: TabBarView(
                          controller: _tabs,
                          children: [
                            _notifications(items),
                            _reminders(widget.service.reminders),
                          ],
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
    },
  );

  Widget _notifications(List<Map<String, dynamic>> items) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: DropdownButtonFormField<String>(
          initialValue: _category,
          decoration: const InputDecoration(
            labelText: 'Categoria',
            prefixIcon: Icon(Icons.filter_list),
          ),
          items: [
            const DropdownMenuItem(value: '', child: Text('Todas')),
            ...notificationCategories.entries.map(
              (entry) =>
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ),
          ],
          onChanged: (value) => setState(() => _category = value ?? ''),
        ),
      ),
      Expanded(
        child: items.isEmpty
            ? const _EmptyNotifications(
                icon: Icons.notifications_none,
                title: 'Nenhuma notificação',
                subtitle: 'Os alertas úteis aparecerão aqui.',
              )
            : ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = items[index];
                  final unread = item['read_at'] == null;
                  final priority = item['priority']?.toString() ?? 'normal';
                  final color = _priorityColor(context, priority);
                  return Card(
                    color: unread
                        ? color.withValues(alpha: .07)
                        : Theme.of(context).cardColor,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () async {
                        if (unread) await widget.service.setRead(item, true);
                        final entity = item['related_entity_type']?.toString();
                        if (entity?.isNotEmpty == true && mounted) {
                          widget.onOpenRelated(
                            entity!,
                            item['related_entity_id']?.toString(),
                          );
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: .12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                _categoryIcon(item['category']?.toString()),
                                color: color,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item['title']?.toString() ??
                                              'Notificação',
                                          style: TextStyle(
                                            fontWeight: unread
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (unread)
                                        Container(
                                          width: 8,
                                          height: 8,
                                          decoration: BoxDecoration(
                                            color: color,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(item['message']?.toString() ?? ''),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 5,
                                    children: [
                                      _Tag(
                                        text:
                                            notificationCategories[item['category']] ??
                                            'Sistema',
                                        color: color,
                                      ),
                                      _Tag(
                                        text:
                                            notificationPriorities[priority] ??
                                            'Normal',
                                        color: color,
                                      ),
                                      Text(
                                        _relativeDate(item['created_date']),
                                        style: Theme.of(
                                          context,
                                        ).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuButton<String>(
                              onSelected: (value) async {
                                try {
                                  if (value == 'read') {
                                    await widget.service.setRead(item, unread);
                                  } else {
                                    await widget.service.dismiss(item);
                                  }
                                } catch (error) {
                                  if (context.mounted) {
                                    showError(context, error);
                                  }
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'read',
                                  child: Text(
                                    unread
                                        ? 'Marcar como lida'
                                        : 'Marcar como não lida',
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'dismiss',
                                  child: Text('Dispensar'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    ],
  );

  Widget _reminders(List<Map<String, dynamic>> reminders) => reminders.isEmpty
      ? const _EmptyNotifications(
          icon: Icons.alarm_add_outlined,
          title: 'Nenhum lembrete',
          subtitle: 'Crie um lembrete para receber o aviso no horário certo.',
        )
      : ListView.separated(
          padding: const EdgeInsets.only(top: 14),
          itemCount: reminders.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final item = reminders[index];
            return Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.alarm_outlined)),
                title: Text(item['title']?.toString() ?? 'Lembrete'),
                subtitle: Text(
                  '${formatDate(item['scheduled_at'])} • ${item['repeat'] == 'none' ? 'Não repetir' : _repeatLabel(item['repeat'])}\n${item['description'] ?? ''}',
                ),
                isThreeLine: true,
                onTap: () => _newReminder(item),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) async {
                    try {
                      if (value == '15m') {
                        await widget.service.snoozeReminder(
                          item['id'].toString(),
                          const Duration(minutes: 15),
                        );
                      } else if (value == 'hour') {
                        await widget.service.snoozeReminder(
                          item['id'].toString(),
                          const Duration(hours: 1),
                        );
                      } else if (value == '3hours') {
                        await widget.service.snoozeReminder(
                          item['id'].toString(),
                          const Duration(hours: 3),
                        );
                      } else if (value == 'tomorrow') {
                        await widget.service.snoozeReminder(
                          item['id'].toString(),
                          const Duration(days: 1),
                        );
                      } else if (value == 'week') {
                        await widget.service.snoozeReminder(
                          item['id'].toString(),
                          const Duration(days: 7),
                        );
                      } else {
                        await widget.service.deleteReminder(
                          item['id'].toString(),
                        );
                      }
                    } catch (error) {
                      if (context.mounted) showError(context, error);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: '15m',
                      child: Text('Adiar 15 minutos'),
                    ),
                    PopupMenuItem(value: 'hour', child: Text('Adiar 1 hora')),
                    PopupMenuItem(
                      value: '3hours',
                      child: Text('Adiar 3 horas'),
                    ),
                    PopupMenuItem(
                      value: 'tomorrow',
                      child: Text('Adiar para amanhã'),
                    ),
                    PopupMenuItem(value: 'week', child: Text('Adiar 1 semana')),
                    PopupMenuItem(value: 'delete', child: Text('Excluir')),
                  ],
                ),
              ),
            );
          },
        );
}

class _ReminderDialog extends StatefulWidget {
  const _ReminderDialog({this.initial});
  final Map<String, dynamic>? initial;

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    Map<String, dynamic>? initial,
  }) => showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReminderDialog(initial: initial),
  );

  @override
  State<_ReminderDialog> createState() => _ReminderDialogState();
}

class _ReminderDialogState extends State<_ReminderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _date = TextEditingController();
  final _time = TextEditingController();
  final _relatedId = TextEditingController();
  String _priority = 'normal';
  String _repeat = 'none';
  String _relatedEntity = '';

  @override
  void initState() {
    super.initState();
    final item = widget.initial ?? const <String, dynamic>{};
    final scheduled =
        DateTime.tryParse(item['scheduled_at']?.toString() ?? '')?.toLocal() ??
        DateTime.now().add(const Duration(hours: 1));
    _title.text = item['title']?.toString() ?? '';
    _description.text = item['description']?.toString() ?? '';
    _date.text = scheduled.toIso8601String().substring(0, 10);
    _time.text =
        '${scheduled.hour.toString().padLeft(2, '0')}:${scheduled.minute.toString().padLeft(2, '0')}';
    _priority = item['priority']?.toString() ?? 'normal';
    _repeat = item['repeat']?.toString() ?? 'none';
    _relatedEntity = item['related_entity_type']?.toString() ?? '';
    _relatedId.text = item['related_entity_id']?.toString() ?? '';
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _date.dispose();
    _time.dispose();
    _relatedId.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date.text) ?? DateTime.now(),
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      _date.text = selected.toIso8601String().substring(0, 10);
    }
  }

  Future<void> _pickTime() async {
    final parts = _time.text.split(':');
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 9,
        minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
      ),
    );
    if (selected != null) {
      _time.text =
          '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final date = DateTime.parse(_date.text);
    final parts = _time.text.split(':');
    final scheduled = DateTime(
      date.year,
      date.month,
      date.day,
      int.tryParse(parts.first) ?? 0,
      parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
    Navigator.pop(context, {
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      'scheduled_at': scheduled.toIso8601String(),
      'priority': _priority,
      'repeat': _repeat,
      'related_entity_type': _relatedEntity,
      'related_entity_id': _relatedId.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.initial == null ? 'Novo lembrete' : 'Editar lembrete'),
    content: SizedBox(
      width: 560,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _title,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Título'),
                validator: (value) =>
                    value?.trim().isEmpty == true ? 'Informe o título.' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _description,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'Descrição'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _date,
                      readOnly: true,
                      onTap: _pickDate,
                      decoration: const InputDecoration(
                        labelText: 'Data',
                        suffixIcon: Icon(Icons.calendar_today_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _time,
                      readOnly: true,
                      onTap: _pickTime,
                      decoration: const InputDecoration(
                        labelText: 'Hora',
                        suffixIcon: Icon(Icons.schedule),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _priority,
                      decoration: const InputDecoration(
                        labelText: 'Prioridade',
                      ),
                      items: notificationPriorities.entries
                          .map(
                            (entry) => DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _priority = value ?? 'normal'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _repeat,
                      decoration: const InputDecoration(labelText: 'Repetição'),
                      items: const [
                        DropdownMenuItem(
                          value: 'none',
                          child: Text('Não repetir'),
                        ),
                        DropdownMenuItem(
                          value: 'daily',
                          child: Text('Diariamente'),
                        ),
                        DropdownMenuItem(
                          value: 'weekly',
                          child: Text('Semanalmente'),
                        ),
                        DropdownMenuItem(
                          value: 'monthly',
                          child: Text('Mensalmente'),
                        ),
                        DropdownMenuItem(
                          value: 'yearly',
                          child: Text('Anualmente'),
                        ),
                        DropdownMenuItem(
                          value: 'custom',
                          child: Text('Personalizado'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _repeat = value ?? 'none'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _relatedEntity,
                decoration: const InputDecoration(
                  labelText: 'Vincular a (opcional)',
                ),
                items: const [
                  DropdownMenuItem(value: '', child: Text('Nenhum registro')),
                  DropdownMenuItem(value: 'Client', child: Text('Cliente')),
                  DropdownMenuItem(
                    value: 'CustomerOrder',
                    child: Text('Pedido'),
                  ),
                  DropdownMenuItem(value: 'Order', child: Text('Produção')),
                  DropdownMenuItem(value: 'Product', child: Text('Produto')),
                  DropdownMenuItem(value: 'Quote', child: Text('Orçamento')),
                  DropdownMenuItem(
                    value: 'Equipment',
                    child: Text('Impressora'),
                  ),
                  DropdownMenuItem(value: 'Supply', child: Text('Insumo')),
                ],
                onChanged: (value) =>
                    setState(() => _relatedEntity = value ?? ''),
              ),
              if (_relatedEntity.isNotEmpty) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _relatedId,
                  decoration: const InputDecoration(
                    labelText: 'ID do registro relacionado',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Salvar lembrete')),
    ],
  );
}

class _EmptyNotifications extends StatelessWidget {
  const _EmptyNotifications({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 52, color: Theme.of(context).colorScheme.primary),
        const SizedBox(height: 12),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(subtitle, textAlign: TextAlign.center),
      ],
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(text, style: TextStyle(fontSize: 11, color: color)),
  );
}

Color _priorityColor(BuildContext context, String priority) =>
    switch (priority) {
      'urgent' => Theme.of(context).colorScheme.error,
      'high' => Colors.orange,
      'low' => Colors.blueGrey,
      _ => Theme.of(context).colorScheme.primary,
    };

IconData _categoryIcon(String? category) => switch (category) {
  'orders' => Icons.receipt_long_outlined,
  'production' => Icons.factory_outlined,
  'stock' => Icons.inventory_2_outlined,
  'quotes' => Icons.description_outlined,
  'printers' => Icons.print_outlined,
  'financial' => Icons.account_balance_wallet_outlined,
  'reminders' => Icons.alarm_outlined,
  _ => Icons.notifications_outlined,
};

String _relativeDate(Object? value) {
  final date = DateTime.tryParse('$value')?.toLocal();
  if (date == null) return '';
  final difference = DateTime.now().difference(date);
  if (difference.inMinutes < 1) return 'Agora';
  if (difference.inHours < 1) return 'Há ${difference.inMinutes} min';
  if (difference.inDays < 1) return 'Há ${difference.inHours} h';
  return 'Há ${difference.inDays} dia(s)';
}

String _repeatLabel(Object? value) => switch ('$value') {
  'daily' => 'Diariamente',
  'weekly' => 'Semanalmente',
  'monthly' => 'Mensalmente',
  'yearly' => 'Anualmente',
  'custom' => 'Personalizado',
  _ => 'Não repetir',
};
