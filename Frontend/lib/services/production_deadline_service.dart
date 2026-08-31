import '../core/formatters.dart';

enum ProductionDeadlineLevel {
  waiting,
  approaching,
  today,
  now,
  late,
  running,
  completed,
  unscheduled,
}

class ProductionDeadline {
  const ProductionDeadline({
    required this.level,
    required this.estimatedMinutes,
    required this.safetyMinutes,
    this.deliveryAt,
    this.startBy,
  });

  final ProductionDeadlineLevel level;
  final int estimatedMinutes;
  final int safetyMinutes;
  final DateTime? deliveryAt;
  final DateTime? startBy;

  String get label => switch (level) {
    ProductionDeadlineLevel.waiting => 'Pode aguardar',
    ProductionDeadlineLevel.approaching => 'Produção próxima',
    ProductionDeadlineLevel.today => 'Produzir hoje',
    ProductionDeadlineLevel.now => 'Produzir agora',
    ProductionDeadlineLevel.late => 'Início atrasado',
    ProductionDeadlineLevel.running => 'Em produção',
    ProductionDeadlineLevel.completed => 'Concluído',
    ProductionDeadlineLevel.unscheduled => 'Sem prazo calculado',
  };

  int get sortWeight => switch (level) {
    ProductionDeadlineLevel.late => 0,
    ProductionDeadlineLevel.now => 1,
    ProductionDeadlineLevel.today => 2,
    ProductionDeadlineLevel.approaching => 3,
    ProductionDeadlineLevel.waiting => 4,
    ProductionDeadlineLevel.running => 5,
    ProductionDeadlineLevel.unscheduled => 6,
    ProductionDeadlineLevel.completed => 7,
  };
}

class ProductionDeadlineService {
  const ProductionDeadlineService();

  ProductionDeadline calculate(
    Map<String, dynamic> order, {
    Map<String, dynamic>? product,
    int defaultSafetyMinutes = 180,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final status = order['status']?.toString() ?? 'new';
    final estimated = estimateMinutes(order, product: product);
    final safety =
        _positiveInt(order['safety_margin_minutes']) ??
        defaultSafetyMinutes.clamp(0, 43200);
    final delivery = deliveryDateTime(order);
    final startBy = delivery?.subtract(Duration(minutes: estimated + safety));

    if (const {
      'finished',
      'delivered',
      'cancelled',
      'canceled',
    }.contains(status)) {
      return ProductionDeadline(
        level: ProductionDeadlineLevel.completed,
        estimatedMinutes: estimated,
        safetyMinutes: safety,
        deliveryAt: delivery,
        startBy: startBy,
      );
    }
    if (const {'in_production', 'post_production', 'ready'}.contains(status)) {
      return ProductionDeadline(
        level: ProductionDeadlineLevel.running,
        estimatedMinutes: estimated,
        safetyMinutes: safety,
        deliveryAt: delivery,
        startBy: startBy,
      );
    }
    if (startBy == null) {
      return ProductionDeadline(
        level: ProductionDeadlineLevel.unscheduled,
        estimatedMinutes: estimated,
        safetyMinutes: safety,
        deliveryAt: delivery,
      );
    }

    final difference = startBy.difference(current);
    final startDay = DateTime(startBy.year, startBy.month, startBy.day);
    final currentDay = DateTime(current.year, current.month, current.day);
    final level = difference.isNegative
        ? difference.abs() <= const Duration(minutes: 30)
              ? ProductionDeadlineLevel.now
              : ProductionDeadlineLevel.late
        : startDay == currentDay
        ? difference <= const Duration(hours: 1)
              ? ProductionDeadlineLevel.now
              : ProductionDeadlineLevel.today
        : difference <= const Duration(hours: 48)
        ? ProductionDeadlineLevel.approaching
        : ProductionDeadlineLevel.waiting;
    return ProductionDeadline(
      level: level,
      estimatedMinutes: estimated,
      safetyMinutes: safety,
      deliveryAt: delivery,
      startBy: startBy,
    );
  }

  int estimateMinutes(
    Map<String, dynamic> order, {
    Map<String, dynamic>? product,
  }) {
    final manual = _positiveInt(order['estimated_production_minutes_manual']);
    if (manual != null) return manual;

    final quantity = asDouble(order['quantity']).clamp(1, 100000).ceil();
    final mode =
        order['production_time_mode']?.toString() ??
        product?['production_time_mode']?.toString() ??
        'unit';
    final baseMinutes =
        _positiveInt(order['production_time_minutes']) ??
        _positiveInt(product?['production_time_minutes']) ??
        ((asDouble(order['print_time_hours']) > 0
                    ? asDouble(order['print_time_hours'])
                    : asDouble(product?['print_time_hours'])) *
                60)
            .round();
    if (mode == 'batch') {
      final batchQuantity =
          _positiveInt(order['batch_quantity']) ??
          _positiveInt(product?['batch_quantity']) ??
          1;
      final batchMinutes =
          _positiveInt(order['batch_time_minutes']) ??
          _positiveInt(product?['batch_time_minutes']) ??
          baseMinutes;
      if (batchMinutes <= 0) return 0;
      return ((quantity / batchQuantity).ceil() * batchMinutes).clamp(
        0,
        525600,
      );
    }
    if (baseMinutes <= 0) return 0;
    if (mode == 'manual' || mode == 'order') return baseMinutes;
    return (baseMinutes * quantity).clamp(0, 525600);
  }

  int estimateOrderMinutes(
    Map<String, dynamic> order, {
    required List<Map<String, dynamic>> products,
  }) {
    final items = order['items'];
    if (items is! List || items.isEmpty) {
      final product = products
          .where(
            (candidate) =>
                candidate['id']?.toString() == order['product_id']?.toString(),
          )
          .firstOrNull;
      return estimateMinutes(order, product: product);
    }
    return items
        .whereType<Map>()
        .fold<int>(0, (total, raw) {
          final item = Map<String, dynamic>.from(raw);
          final product = products
              .where(
                (candidate) =>
                    candidate['id']?.toString() ==
                    item['product_id']?.toString(),
              )
              .firstOrNull;
          return total + estimateMinutes({...order, ...item}, product: product);
        })
        .clamp(0, 525600);
  }

  ProductionSchedule buildSchedule({
    required List<Map<String, dynamic>> orders,
    required List<Map<String, dynamic>> products,
    required List<Map<String, dynamic>> equipments,
    DateTime? now,
    int horizonDays = 7,
    int defaultSafetyMinutes = 180,
  }) {
    final current = now ?? DateTime.now();
    final horizonMinutes = Duration(days: horizonDays).inMinutes;
    final availableAt = <String, DateTime>{};
    final activeEquipments = equipments.where((equipment) {
      final status = equipment['status']?.toString() ?? 'available';
      return !const {'maintenance', 'offline', 'inactive'}.contains(status);
    }).toList();
    for (final equipment in activeEquipments) {
      final id = equipment['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final explicit = DateTime.tryParse(
        equipment['available_at']?.toString() ?? '',
      )?.toLocal();
      final remaining = asDouble(
        equipment['remaining_minutes'],
      ).round().clamp(0, 525600);
      availableAt[id] = explicit?.isAfter(current) == true
          ? explicit!
          : current.add(Duration(minutes: remaining));
    }

    final schedulable = orders.where((order) {
      final status = order['status']?.toString() ?? 'new';
      return !const {
        'in_production',
        'post_production',
        'ready',
        'finished',
        'delivered',
        'cancelled',
        'canceled',
      }.contains(status);
    }).toList();
    schedulable.sort((a, b) {
      final priority = _priorityWeight(
        b['priority'],
      ).compareTo(_priorityWeight(a['priority']));
      if (priority != 0) return priority;
      final aDeadline = deliveryDateTime(a) ?? DateTime(9999);
      final bDeadline = deliveryDateTime(b) ?? DateTime(9999);
      return aDeadline.compareTo(bDeadline);
    });

    final items = <ProductionScheduleItem>[];
    for (final order in schedulable) {
      final minutes = estimateOrderMinutes(order, products: products);
      final selectedId = order['equipment_id']?.toString() ?? '';
      Map<String, dynamic>? equipment;
      if (selectedId.isNotEmpty) {
        equipment = activeEquipments
            .where((candidate) => candidate['id']?.toString() == selectedId)
            .firstOrNull;
      } else if (availableAt.isNotEmpty) {
        final best = availableAt.entries.reduce(
          (a, b) => a.value.isBefore(b.value) ? a : b,
        );
        equipment = activeEquipments
            .where((candidate) => candidate['id']?.toString() == best.key)
            .firstOrNull;
      }
      final deadline = deliveryDateTime(order);
      final safety =
          _positiveInt(order['safety_margin_minutes']) ??
          defaultSafetyMinutes.clamp(0, 43200);
      final startBy = deadline?.subtract(Duration(minutes: minutes + safety));
      if (equipment == null || minutes <= 0) {
        items.add(
          ProductionScheduleItem(
            order: order,
            estimatedMinutes: minutes,
            startBy: startBy,
            risk: ProductionScheduleRisk.unassigned,
            reason: equipment == null
                ? 'Nenhuma impressora disponível para esta ordem.'
                : 'Tempo de produção não informado.',
          ),
        );
        continue;
      }
      final equipmentId = equipment['id'].toString();
      final start = availableAt[equipmentId] ?? current;
      final end = start.add(Duration(minutes: minutes));
      availableAt[equipmentId] = end;
      final risk = startBy != null && start.isAfter(startBy)
          ? ProductionScheduleRisk.late
          : end.isAfter(current.add(Duration(days: horizonDays)))
          ? ProductionScheduleRisk.capacity
          : ProductionScheduleRisk.onTime;
      items.add(
        ProductionScheduleItem(
          order: order,
          equipment: equipment,
          estimatedMinutes: minutes,
          scheduledStart: start,
          scheduledEnd: end,
          startBy: startBy,
          risk: risk,
          reason: switch (risk) {
            ProductionScheduleRisk.late =>
              'A fila atual começa depois do limite seguro.',
            ProductionScheduleRisk.capacity =>
              'A produção ultrapassa a janela de $horizonDays dias.',
            _ => 'Capacidade disponível.',
          },
        ),
      );
    }

    final capacities = activeEquipments.map((equipment) {
      final id = equipment['id']?.toString() ?? '';
      final scheduled = items
          .where((item) => item.equipment?['id']?.toString() == id)
          .fold<int>(0, (sum, item) => sum + item.estimatedMinutes);
      return EquipmentCapacity(
        equipment: equipment,
        scheduledMinutes: scheduled,
        horizonMinutes: horizonMinutes,
        availableAt: availableAt[id] ?? current,
      );
    }).toList();
    return ProductionSchedule(
      generatedAt: current,
      items: items,
      capacities: capacities,
    );
  }

  DateTime? deliveryDateTime(Map<String, dynamic> order) {
    final raw =
        order['deadline']?.toString() ??
        order['delivery_date']?.toString() ??
        '';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    final time = order['deadline_time']?.toString() ?? '18:00';
    final parts = time.split(':');
    final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 18 : 18;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return DateTime(parsed.year, parsed.month, parsed.day, hour, minute);
  }

  static int? _positiveInt(Object? value) {
    final parsed = value is num ? value.round() : int.tryParse('$value');
    return parsed != null && parsed >= 0 ? parsed : null;
  }

  static int _priorityWeight(Object? value) => switch ('$value') {
    'urgent' => 5,
    'high' => 4,
    'medium' || 'normal' => 3,
    'low' => 2,
    _ => 1,
  };
}

enum ProductionScheduleRisk { onTime, late, capacity, unassigned }

class ProductionScheduleItem {
  const ProductionScheduleItem({
    required this.order,
    required this.estimatedMinutes,
    required this.risk,
    required this.reason,
    this.equipment,
    this.scheduledStart,
    this.scheduledEnd,
    this.startBy,
  });

  final Map<String, dynamic> order;
  final Map<String, dynamic>? equipment;
  final int estimatedMinutes;
  final DateTime? scheduledStart;
  final DateTime? scheduledEnd;
  final DateTime? startBy;
  final ProductionScheduleRisk risk;
  final String reason;
}

class EquipmentCapacity {
  const EquipmentCapacity({
    required this.equipment,
    required this.scheduledMinutes,
    required this.horizonMinutes,
    required this.availableAt,
  });

  final Map<String, dynamic> equipment;
  final int scheduledMinutes;
  final int horizonMinutes;
  final DateTime availableAt;

  double get utilization => horizonMinutes <= 0
      ? 0
      : (scheduledMinutes / horizonMinutes).clamp(0, 9).toDouble();
}

class ProductionSchedule {
  const ProductionSchedule({
    required this.generatedAt,
    required this.items,
    required this.capacities,
  });

  final DateTime generatedAt;
  final List<ProductionScheduleItem> items;
  final List<EquipmentCapacity> capacities;

  int get atRisk => items
      .where(
        (item) =>
            item.risk == ProductionScheduleRisk.late ||
            item.risk == ProductionScheduleRisk.capacity,
      )
      .length;
  int get unassigned => items
      .where((item) => item.risk == ProductionScheduleRisk.unassigned)
      .length;
  bool get canAcceptMore =>
      unassigned == 0 &&
      atRisk == 0 &&
      capacities.any((capacity) => capacity.utilization < .85);
}
