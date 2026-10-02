import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../offline/local_database.dart';
import 'local_notification_service.dart';
import 'production_deadline_service.dart';

const notificationCategories = <String, String>{
  'orders': 'Pedidos',
  'production': 'Produção',
  'clients': 'Clientes',
  'sales': 'Vendas',
  'quotes': 'Orçamentos',
  'stock': 'Estoque',
  'printers': 'Impressoras',
  'financial': 'Financeiro',
  'system': 'Sistema',
  'reminders': 'Lembretes',
};

const notificationPriorities = <String, String>{
  'low': 'Baixa',
  'normal': 'Normal',
  'high': 'Alta',
  'urgent': 'Urgente',
};

class NotificationPreferences {
  const NotificationPreferences({
    this.id,
    this.enabledCategories = const {
      'orders',
      'production',
      'clients',
      'sales',
      'quotes',
      'stock',
      'printers',
      'financial',
      'system',
      'reminders',
    },
    this.orderLeadDays = const [3, 1, 0],
    this.alertOverdue = true,
    this.quietEnabled = false,
    this.quietStart = '22:00',
    this.quietEnd = '07:00',
    this.urgentDuringQuiet = true,
    this.dailySummary = false,
    this.dailySummaryTime = '08:00',
    this.productionSafetyMinutes = 180,
  });

  final String? id;
  final Set<String> enabledCategories;
  final List<int> orderLeadDays;
  final bool alertOverdue;
  final bool quietEnabled;
  final String quietStart;
  final String quietEnd;
  final bool urgentDuringQuiet;
  final bool dailySummary;
  final String dailySummaryTime;
  final int productionSafetyMinutes;

  factory NotificationPreferences.fromMap(Map<String, dynamic> map) =>
      NotificationPreferences(
        id: map['id']?.toString(),
        enabledCategories:
            (map['enabled_categories'] as List?)
                ?.map((item) => item.toString())
                .toSet() ??
            notificationCategories.keys.toSet(),
        orderLeadDays:
            (map['order_lead_days'] as List?)
                ?.map((item) => int.tryParse('$item'))
                .whereType<int>()
                .toList() ??
            const [3, 1, 0],
        alertOverdue: map['alert_overdue'] != false,
        quietEnabled: map['quiet_enabled'] == true,
        quietStart: map['quiet_start']?.toString() ?? '22:00',
        quietEnd: map['quiet_end']?.toString() ?? '07:00',
        urgentDuringQuiet: map['urgent_during_quiet'] != false,
        dailySummary: map['daily_summary'] == true,
        dailySummaryTime: map['daily_summary_time']?.toString() ?? '08:00',
        productionSafetyMinutes:
            int.tryParse('${map['production_safety_minutes']}') ?? 180,
      );

  Map<String, dynamic> toMap(String userId) => {
    'user_id': userId,
    'enabled_categories': enabledCategories.toList()..sort(),
    'order_lead_days': orderLeadDays,
    'alert_overdue': alertOverdue,
    'quiet_enabled': quietEnabled,
    'quiet_start': quietStart,
    'quiet_end': quietEnd,
    'urgent_during_quiet': urgentDuringQuiet,
    'daily_summary': dailySummary,
    'daily_summary_time': dailySummaryTime,
    'production_safety_minutes': productionSafetyMinutes,
  };

  NotificationPreferences copyWith({
    Set<String>? enabledCategories,
    List<int>? orderLeadDays,
    bool? alertOverdue,
    bool? quietEnabled,
    String? quietStart,
    String? quietEnd,
    bool? urgentDuringQuiet,
    bool? dailySummary,
    String? dailySummaryTime,
    int? productionSafetyMinutes,
  }) => NotificationPreferences(
    id: id,
    enabledCategories: enabledCategories ?? this.enabledCategories,
    orderLeadDays: orderLeadDays ?? this.orderLeadDays,
    alertOverdue: alertOverdue ?? this.alertOverdue,
    quietEnabled: quietEnabled ?? this.quietEnabled,
    quietStart: quietStart ?? this.quietStart,
    quietEnd: quietEnd ?? this.quietEnd,
    urgentDuringQuiet: urgentDuringQuiet ?? this.urgentDuringQuiet,
    dailySummary: dailySummary ?? this.dailySummary,
    dailySummaryTime: dailySummaryTime ?? this.dailySummaryTime,
    productionSafetyMinutes:
        productionSafetyMinutes ?? this.productionSafetyMinutes,
  );
}

class NotificationService extends ChangeNotifier {
  static const _refreshInterval = Duration(hours: 1);

  NotificationService(
    this.api, {
    LocalNotificationService? localNotifications,
    ProductionDeadlineService? deadlines,
  }) : _local = localNotifications ?? LocalNotificationService(),
       _deadlines = deadlines ?? const ProductionDeadlineService();

  final ApiClient api;
  final LocalNotificationService _local;
  final ProductionDeadlineService _deadlines;
  final List<Map<String, dynamic>> _notifications = [];
  final List<Map<String, dynamic>> _reminders = [];
  NotificationPreferences _preferences = const NotificationPreferences();
  String _userId = '';
  bool _loading = false;
  Timer? _refreshTimer;
  String? _pendingPayload;
  final Set<String> _activeAutomaticEventKeys = {};

  List<Map<String, dynamic>> get notifications =>
      List.unmodifiable(_notifications);
  List<Map<String, dynamic>> get reminders => List.unmodifiable(_reminders);
  NotificationPreferences get preferences => _preferences;
  bool get loading => _loading;
  int get unreadCount => _notifications
      .where(
        (item) =>
            !const {'dismissed', 'resolved'}.contains(item['status']) &&
            item['read_at'] == null,
      )
      .length;
  String? takePendingPayload() {
    final value = _pendingPayload;
    _pendingPayload = null;
    return value;
  }

  Future<void> initialize() async {
    await _local.initialize(
      onSelected: (payload) {
        _pendingPayload = payload;
        notifyListeners();
      },
    );
  }

  Future<void> configureIdentity(String userId) async {
    if (_userId == userId && _refreshTimer != null) return;
    _userId = userId;
    await refresh();
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(
      _refreshInterval,
      (_) => unawaited(refresh(silent: true)),
    );
  }

  Future<bool> requestAndroidPermission() => _local.requestPermission();

  Future<void> resetForFirstUse() async {
    _refreshTimer?.cancel();
    _userId = '';
    _notifications.clear();
    _reminders.clear();
    _preferences = const NotificationPreferences();
    _activeAutomaticEventKeys.clear();
    _pendingPayload = null;
    await _local.cancelAll();
    notifyListeners();
  }

  Future<void> refresh({bool silent = false}) async {
    if (_userId.isEmpty || _loading) return;
    _loading = true;
    if (!silent) notifyListeners();
    try {
      final result = await Future.wait([
        api.list('Notification'),
        api.list('Reminder'),
        api.list('NotificationPreference'),
        api.list('CustomerOrder'),
        api.list('Order'),
        api.list('Product'),
        api.list('Supply'),
        api.list('Quote'),
        api.list('MaintenanceTask'),
        api.list('FinancialEntry'),
      ]);
      _notifications
        ..clear()
        ..addAll(_owned(result[0]));
      _reminders
        ..clear()
        ..addAll(_owned(result[1]));
      final preferences = _owned(result[2]);
      _preferences = preferences.isEmpty
          ? const NotificationPreferences()
          : NotificationPreferences.fromMap(preferences.first);
      await _generateAutomatic(
        customerOrders: result[3],
        productionOrders: result[4],
        products: result[5],
        supplies: result[6],
        quotes: result[7],
        maintenance: result[8],
        financialEntries: result[9],
      );
      await _resolveInactiveAutomaticNotifications();
      await _scheduleDailySummary(
        customerOrders: result[3],
        productionOrders: result[4],
        supplies: result[6],
        quotes: result[7],
        financialEntries: result[9],
      );
      await _scheduleReminders();
      _sort();
    } catch (_) {
      // A central nunca deve impedir o login. Enquanto a API estiver sendo
      // atualizada ou estiver indisponível, mantém os avisos já carregados.
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  List<Map<String, dynamic>> _owned(List<Map<String, dynamic>> items) => items
      .where(
        (item) =>
            item['user_id']?.toString().isEmpty != false ||
            item['user_id']?.toString() == _userId,
      )
      .toList();

  void _sort() {
    _notifications.sort(
      (a, b) => (b['created_date']?.toString() ?? '').compareTo(
        a['created_date']?.toString() ?? '',
      ),
    );
    _reminders.sort(
      (a, b) => (a['scheduled_at']?.toString() ?? '').compareTo(
        b['scheduled_at']?.toString() ?? '',
      ),
    );
  }

  Future<void> _generateAutomatic({
    required List<Map<String, dynamic>> customerOrders,
    required List<Map<String, dynamic>> productionOrders,
    required List<Map<String, dynamic>> products,
    required List<Map<String, dynamic>> supplies,
    required List<Map<String, dynamic>> quotes,
    required List<Map<String, dynamic>> maintenance,
    required List<Map<String, dynamic>> financialEntries,
  }) async {
    _activeAutomaticEventKeys.clear();
    final now = DateTime.now();
    if (_preferences.enabledCategories.contains('orders')) {
      for (final order in customerOrders) {
        final status = order['status']?.toString() ?? '';
        if (const {
          'completed',
          'delivered',
          'cancelled',
          'canceled',
        }.contains(status)) {
          continue;
        }
        final deadline = _deadline(order);
        if (deadline == null) continue;
        final difference = deadline.difference(now);
        late String stage;
        late String title;
        late String message;
        late String priority;
        if (difference.isNegative && _preferences.alertOverdue) {
          final days = difference.abs().inDays;
          stage = 'overdue';
          title = '${_orderLabel(order)} está atrasado';
          message = days == 0
              ? 'O prazo de entrega já passou hoje.'
              : 'O prazo venceu há $days dia(s).';
          priority = 'urgent';
        } else {
          final days = difference.inHours <= 24 ? 0 : difference.inDays;
          if (!_preferences.orderLeadDays.contains(days)) continue;
          stage = days == 0 ? 'today' : 'd$days';
          title = days == 0
              ? '${_orderLabel(order)} deve ser entregue hoje'
              : '${_orderLabel(order)} vence em $days dia(s)';
          message =
              'Entrega prevista para ${formatDate(deadline.toIso8601String())} às ${_time(deadline)}.';
          priority = days == 0 ? 'high' : 'normal';
        }
        await _ensure(
          eventKey: 'customer-order:${order['id']}:$stage',
          title: title,
          message: message,
          category: 'orders',
          priority: priority,
          entity: 'CustomerOrder',
          entityId: order['id']?.toString(),
          source: 'deadline_engine',
        );
      }
    }

    if (_preferences.enabledCategories.contains('production')) {
      for (final order in productionOrders) {
        final product = products
            .where(
              (item) =>
                  item['id']?.toString() == order['product_id']?.toString(),
            )
            .firstOrNull;
        final result = _deadlines.calculate(
          order,
          product: product,
          defaultSafetyMinutes: _preferences.productionSafetyMinutes,
          now: now,
        );
        if (!const {
          ProductionDeadlineLevel.approaching,
          ProductionDeadlineLevel.today,
          ProductionDeadlineLevel.now,
          ProductionDeadlineLevel.late,
        }.contains(result.level)) {
          continue;
        }
        final stage = result.level.name;
        final label = order['order_number']?.toString().isNotEmpty == true
            ? 'Pedido ${order['order_number']}'
            : order['product_name']?.toString() ?? 'Pedido de produção';
        final start = result.startBy;
        final message = start == null
            ? 'Revise o prazo desta produção.'
            : '$label precisa começar até ${formatDate(start.toIso8601String())} às ${_time(start)}.';
        await _ensure(
          eventKey: 'production:${order['id']}:$stage',
          title: switch (result.level) {
            ProductionDeadlineLevel.approaching => 'Produção próxima',
            ProductionDeadlineLevel.today => 'Produzir hoje',
            ProductionDeadlineLevel.now => 'Produzir agora',
            _ => 'Produção atrasada',
          },
          message: message,
          category: 'production',
          priority: result.level == ProductionDeadlineLevel.late
              ? 'urgent'
              : 'high',
          entity: 'Order',
          entityId: order['id']?.toString(),
          source: 'production_deadline_engine',
        );
      }
    }

    if (_preferences.enabledCategories.contains('stock')) {
      for (final supply in supplies) {
        final minimum = asDouble(supply['min_stock_alert']);
        final current = asDouble(supply['quantity_in_stock']);
        if (minimum <= 0 || current >= minimum) continue;
        await _ensure(
          eventKey: 'stock:${supply['id']}:low',
          title:
              'Estoque baixo — ${supply['name'] ?? supply['material'] ?? 'Insumo'}',
          message:
              'Estoque atual: ${current.toStringAsFixed(0)} ${supply['unit'] ?? ''}. Mínimo: ${minimum.toStringAsFixed(0)}.',
          category: 'stock',
          priority: current <= minimum * .25 ? 'urgent' : 'high',
          entity: 'Supply',
          entityId: supply['id']?.toString(),
          source: 'stock_engine',
        );
      }
    }

    if (_preferences.enabledCategories.contains('quotes')) {
      for (final quote in quotes) {
        final status = quote['status']?.toString() ?? '';
        if (const {'approved', 'rejected', 'expired'}.contains(status)) {
          continue;
        }
        final validity = DateTime.tryParse(
          quote['valid_until']?.toString() ??
              quote['validity_date']?.toString() ??
              '',
        );
        if (validity == null) continue;
        final difference = validity.difference(now);
        if (difference.inHours > 24) continue;
        final expired = difference.isNegative;
        await _ensure(
          eventKey: 'quote:${quote['id']}:${expired ? 'expired' : 'tomorrow'}',
          title: expired ? 'Orçamento expirado' : 'Orçamento vence em breve',
          message:
              'Orçamento ${quote['quote_number'] ?? quote['number'] ?? ''} ${expired ? 'expirou' : 'vence nas próximas 24 horas'}.',
          category: 'quotes',
          priority: expired ? 'high' : 'normal',
          entity: 'Quote',
          entityId: quote['id']?.toString(),
          source: 'quote_engine',
        );
      }
    }

    if (_preferences.enabledCategories.contains('printers')) {
      for (final task in maintenance) {
        if (task['completed'] == true || task['status'] == 'completed') {
          continue;
        }
        final due = DateTime.tryParse(task['due_date']?.toString() ?? '');
        if (due == null || due.difference(now).inDays > 7) continue;
        final overdue = due.isBefore(now);
        await _ensure(
          eventKey: 'maintenance:${task['id']}:${overdue ? 'overdue' : 'soon'}',
          title: overdue ? 'Manutenção atrasada' : 'Manutenção próxima',
          message:
              '${task['equipment_name'] ?? task['title'] ?? 'Equipamento'} — ${task['description'] ?? task['type'] ?? 'manutenção programada'}.',
          category: 'printers',
          priority: overdue ? 'urgent' : 'normal',
          entity: 'MaintenanceTask',
          entityId: task['id']?.toString(),
          source: 'maintenance_engine',
        );
      }
    }

    if (_preferences.enabledCategories.contains('financial')) {
      for (final entry in financialEntries) {
        final status = entry['status']?.toString() ?? 'pending';
        if (const {'paid', 'cancelled', 'canceled'}.contains(status)) continue;
        final due = DateTime.tryParse(entry['due_date']?.toString() ?? '');
        if (due == null) continue;
        final dueAt = DateTime(due.year, due.month, due.day, 23, 59);
        final difference = dueAt.difference(now);
        if (difference > const Duration(days: 3)) continue;
        final overdue = difference.isNegative || status == 'overdue';
        final type = entry['type']?.toString() == 'receivable'
            ? 'receber'
            : 'pagar';
        final description =
            entry['description']?.toString().trim().isNotEmpty == true
            ? entry['description'].toString()
            : 'Lançamento financeiro';
        final value = formatMoney(entry['value']);
        await _ensure(
          eventKey:
              'financial:${entry['id']}:${overdue ? 'overdue' : 'due-${due.toIso8601String().substring(0, 10)}'}',
          title: overdue
              ? 'Conta a $type vencida'
              : 'Conta a $type vence em breve',
          message:
              '$description — $value. Vencimento: ${formatDate(due.toIso8601String())}.',
          category: 'financial',
          priority: overdue ? 'urgent' : 'high',
          entity: 'FinancialEntry',
          entityId: entry['id']?.toString(),
          source: 'financial_engine',
        );
      }
    }
  }

  Future<Map<String, dynamic>> _ensure({
    required String eventKey,
    required String title,
    required String message,
    required String category,
    required String priority,
    required String entity,
    required String? entityId,
    required String source,
  }) async {
    _activeAutomaticEventKeys.add(eventKey);
    final existing = _notifications
        .where((item) => item['event_key']?.toString() == eventKey)
        .firstOrNull;
    if (existing != null) {
      if (existing['status'] == 'resolved') {
        final updated = await api
            .updateEntity('Notification', existing['id'].toString(), {
              'title': title,
              'message': message,
              'category': category,
              'priority': priority,
              'status': 'active',
              'read_at': null,
              'resolved_at': null,
              'reactivated_at': DateTime.now().toUtc().toIso8601String(),
              'recurrence_count':
                  asDouble(existing['recurrence_count']).round() + 1,
            });
        final index = _notifications.indexWhere(
          (item) => item['id'] == existing['id'],
        );
        if (index >= 0) _notifications[index] = updated;
        if (!_insideQuietHours(priority)) {
          await _local.show(
            id: _notificationId(updated['id']?.toString() ?? eventKey),
            title: title,
            body: message,
            payload: jsonEncode({'entity': entity, 'id': entityId}),
            urgent: priority == 'urgent',
          );
        }
        return updated;
      }
      return existing;
    }
    final created = await api.createEntity('Notification', {
      'user_id': _userId,
      'event_key': eventKey,
      'title': title,
      'message': message,
      'category': category,
      'priority': priority,
      'status': 'active',
      'related_entity_type': entity,
      'related_entity_id': entityId,
      'source': source,
      'is_local': api.dataMode == DataMode.localOnly,
      'sync_status': api.dataMode == DataMode.localOnly ? 'local' : 'pending',
    });
    _notifications.add(created);
    if (!_insideQuietHours(priority)) {
      await _local.show(
        id: _notificationId(created['id']?.toString() ?? eventKey),
        title: title,
        body: message,
        payload: jsonEncode({'entity': entity, 'id': entityId}),
        urgent: priority == 'urgent',
      );
    }
    return created;
  }

  Future<void> _resolveInactiveAutomaticNotifications() async {
    final automatic = _notifications.where((item) {
      final source = item['source']?.toString() ?? '';
      return source.endsWith('_engine') && item['status'] != 'resolved';
    }).toList();
    for (final item in automatic) {
      final eventKey = item['event_key']?.toString() ?? '';
      if (eventKey.isEmpty || _activeAutomaticEventKeys.contains(eventKey)) {
        continue;
      }
      final updated = await api
          .updateEntity('Notification', item['id'].toString(), {
            'status': 'resolved',
            'resolved_at': DateTime.now().toUtc().toIso8601String(),
          });
      final index = _notifications.indexWhere(
        (candidate) => candidate['id'] == item['id'],
      );
      if (index >= 0) _notifications[index] = updated;
      await _local.cancel(_notificationId(item['id'].toString()));
    }
  }

  bool _insideQuietHours(String priority) {
    if (!_preferences.quietEnabled ||
        (priority == 'urgent' && _preferences.urgentDuringQuiet)) {
      return false;
    }
    final now = DateTime.now();
    int minutes(String value) {
      final parts = value.split(':');
      return (int.tryParse(parts.first) ?? 0) * 60 +
          (parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
    }

    final current = now.hour * 60 + now.minute;
    final start = minutes(_preferences.quietStart);
    final end = minutes(_preferences.quietEnd);
    return start <= end
        ? current >= start && current < end
        : current >= start || current < end;
  }

  Future<void> _scheduleReminders() async {
    for (final reminder in _reminders) {
      if (reminder['status'] == 'dismissed' || reminder['enabled'] == false) {
        continue;
      }
      final scheduled = DateTime.tryParse(
        reminder['scheduled_at']?.toString() ?? '',
      );
      if (scheduled == null) continue;
      final id = _notificationId(reminder['id']?.toString() ?? 'reminder');
      await _local.schedule(
        id: id,
        title: reminder['title']?.toString() ?? 'Lembrete',
        body: reminder['description']?.toString() ?? '',
        scheduledAt: scheduled.toLocal(),
        repeat: reminder['repeat']?.toString() ?? 'none',
        urgent: reminder['priority'] == 'urgent',
        payload: jsonEncode({
          'entity': reminder['related_entity_type'],
          'id': reminder['related_entity_id'],
          'reminder': reminder['id'],
        }),
      );
    }
  }

  Future<void> _scheduleDailySummary({
    required List<Map<String, dynamic>> customerOrders,
    required List<Map<String, dynamic>> productionOrders,
    required List<Map<String, dynamic>> supplies,
    required List<Map<String, dynamic>> quotes,
    required List<Map<String, dynamic>> financialEntries,
  }) async {
    const notificationId = 19481723;
    if (!_preferences.dailySummary) {
      await _local.cancel(notificationId);
      return;
    }
    final now = DateTime.now();
    final parts = _preferences.dailySummaryTime.split(':');
    final hour = int.tryParse(parts.first) ?? 8;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    var next = DateTime(now.year, now.month, now.day, hour, minute);
    if (!next.isAfter(now)) next = next.add(const Duration(days: 1));

    final openOrders = customerOrders.where((order) {
      final status = order['status']?.toString() ?? '';
      return !const {
        'delivered',
        'completed',
        'cancelled',
        'canceled',
      }.contains(status);
    }).toList();
    final today = openOrders.where((order) {
      final date = _deadline(order);
      return date != null &&
          date.year == now.year &&
          date.month == now.month &&
          date.day == now.day;
    }).length;
    final overdue = openOrders.where((order) {
      final date = _deadline(order);
      return date != null && date.isBefore(now);
    }).length;
    final productionNow = productionOrders.where((order) {
      final level = _deadlines
          .calculate(
            order,
            defaultSafetyMinutes: _preferences.productionSafetyMinutes,
            now: now,
          )
          .level;
      return level == ProductionDeadlineLevel.now ||
          level == ProductionDeadlineLevel.late;
    }).length;
    final lowStock = supplies.where((supply) {
      final minimum = asDouble(supply['min_stock_alert']);
      return minimum > 0 && asDouble(supply['quantity_in_stock']) < minimum;
    }).length;
    final expiringQuotes = quotes.where((quote) {
      if (const {'approved', 'rejected', 'expired'}.contains(quote['status'])) {
        return false;
      }
      final validity = DateTime.tryParse(
        quote['valid_until']?.toString() ?? '',
      );
      if (validity == null) return false;
      final difference = validity.difference(now);
      return difference <= const Duration(days: 1);
    }).length;
    final financialDue = financialEntries.where((entry) {
      if (const {'paid', 'cancelled', 'canceled'}.contains(entry['status'])) {
        return false;
      }
      final due = DateTime.tryParse(entry['due_date']?.toString() ?? '');
      return due != null && due.difference(now) <= const Duration(days: 1);
    }).length;
    final message =
        '$productionNow produção(ões) para iniciar, $today entrega(s) hoje, '
        '$overdue pedido(s) atrasado(s), $lowStock estoque(s) baixo(s), '
        '$expiringQuotes orçamento(s) vencendo e $financialDue conta(s) próxima(s).';
    await _local.schedule(
      id: notificationId,
      title: 'Resumo do dia',
      body: message,
      scheduledAt: next,
      repeat: 'daily',
      payload: jsonEncode({'entity': 'Notification'}),
    );

    final summaryTime = DateTime(now.year, now.month, now.day, hour, minute);
    if (!now.isBefore(summaryTime)) {
      await _ensure(
        eventKey:
            'daily-summary:${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}',
        title: 'Resumo de hoje',
        message: message,
        category: 'system',
        priority: overdue > 0 ? 'high' : 'normal',
        entity: 'Notification',
        entityId: null,
        source: 'daily_summary',
      );
    }
  }

  Future<void> savePreferences(NotificationPreferences value) async {
    final values = value.toMap(_userId);
    final saved = _preferences.id == null
        ? await api.createEntity('NotificationPreference', values)
        : await api.updateEntity(
            'NotificationPreference',
            _preferences.id!,
            values,
          );
    _preferences = NotificationPreferences.fromMap(saved);
    notifyListeners();
  }

  Future<Map<String, dynamic>> createReminder(
    Map<String, dynamic> values,
  ) async {
    final created = await api.createEntity('Reminder', {
      ...values,
      'user_id': _userId,
      'status': 'active',
      'enabled': true,
      'is_local': api.dataMode == DataMode.localOnly,
      'sync_status': api.dataMode == DataMode.localOnly ? 'local' : 'pending',
    });
    _reminders.add(created);
    await _scheduleReminders();
    _sort();
    notifyListeners();
    return created;
  }

  Future<void> updateReminder(String id, Map<String, dynamic> values) async {
    final updated = await api.updateEntity('Reminder', id, values);
    final index = _reminders.indexWhere((item) => item['id'] == id);
    if (index >= 0) _reminders[index] = updated;
    await _local.cancel(_notificationId(id));
    await _scheduleReminders();
    _sort();
    notifyListeners();
  }

  Future<void> deleteReminder(String id) async {
    await api.deleteEntity('Reminder', id);
    _reminders.removeWhere((item) => item['id'] == id);
    await _local.cancel(_notificationId(id));
    notifyListeners();
  }

  Future<void> snoozeReminder(String id, Duration duration) => updateReminder(
    id,
    {'scheduled_at': DateTime.now().add(duration).toIso8601String()},
  );

  Future<void> setRead(Map<String, dynamic> item, bool read) async {
    final id = item['id']?.toString();
    if (id == null) return;
    final updated = await api.updateEntity('Notification', id, {
      'read_at': read ? DateTime.now().toUtc().toIso8601String() : null,
    });
    final index = _notifications.indexWhere((value) => value['id'] == id);
    if (index >= 0) _notifications[index] = updated;
    notifyListeners();
  }

  Future<void> markAllRead() async {
    final unread = _notifications
        .where((item) => item['read_at'] == null)
        .toList();
    await Future.wait(unread.map((item) => setRead(item, true)));
  }

  Future<void> dismiss(Map<String, dynamic> item) async {
    final id = item['id']?.toString();
    if (id == null) return;
    await api.updateEntity('Notification', id, {'status': 'dismissed'});
    _notifications.removeWhere((value) => value['id'] == id);
    await _local.cancel(_notificationId(id));
    notifyListeners();
  }

  DateTime? _deadline(Map<String, dynamic> order) {
    final parsed = DateTime.tryParse(order['deadline']?.toString() ?? '');
    if (parsed == null) return null;
    final time = order['deadline_time']?.toString() ?? '18:00';
    final parts = time.split(':');
    return DateTime(
      parsed.year,
      parsed.month,
      parsed.day,
      int.tryParse(parts.first) ?? 18,
      parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
    );
  }

  String _orderLabel(Map<String, dynamic> order) =>
      order['order_number']?.toString().isNotEmpty == true
      ? 'Pedido ${order['order_number']}'
      : order['title']?.toString() ?? 'Pedido';

  String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  int _notificationId(String value) => value.hashCode & 0x7fffffff;

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }
}
