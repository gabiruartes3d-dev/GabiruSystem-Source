import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/services/production_deadline_service.dart';

void main() {
  const service = ProductionDeadlineService();

  test('calcula tempo por unidade e margem de segurança', () {
    final result = service.calculate({
      'quantity': 20,
      'deadline': '2026-08-20',
      'deadline_time': '14:00',
      'print_time_hours': 35 / 60,
      'production_time_mode': 'unit',
      'safety_margin_minutes': 180,
      'status': 'new',
    }, now: DateTime(2026, 8, 18, 8));

    expect(result.estimatedMinutes, 700);
    expect(result.startBy, DateTime(2026, 8, 19, 23, 20));
  });

  test('tempo por lote não multiplica cada unidade', () {
    final minutes = service.estimateMinutes({
      'quantity': 40,
      'production_time_mode': 'batch',
      'batch_quantity': 10,
      'batch_time_minutes': 240,
    });

    expect(minutes, 960);
  });

  test('tempo manual do pedido prevalece sobre o produto', () {
    final minutes = service.estimateMinutes(
      {'quantity': 100, 'estimated_production_minutes_manual': 870},
      product: {'production_time_mode': 'unit', 'production_time_minutes': 60},
    );

    expect(minutes, 870);
  });

  test('classifica início atrasado sem alertar pedido concluído', () {
    final late = service.calculate({
      'quantity': 1,
      'deadline': '2026-08-20',
      'deadline_time': '14:00',
      'estimated_production_minutes_manual': 1080,
      'safety_margin_minutes': 180,
      'status': 'new',
    }, now: DateTime(2026, 8, 20, 12));
    final completed = service.calculate({
      'deadline': '2026-08-20',
      'deadline_time': '14:00',
      'status': 'finished',
    }, now: DateTime(2026, 8, 21));

    expect(late.level, ProductionDeadlineLevel.late);
    expect(completed.level, ProductionDeadlineLevel.completed);
  });

  test('agenda ordens em paralelo e respeita prioridade e disponibilidade', () {
    final schedule = service.buildSchedule(
      now: DateTime(2026, 8, 20, 8),
      products: const [
        {
          'id': 'p1',
          'production_time_mode': 'unit',
          'production_time_minutes': 60,
        },
      ],
      equipments: const [
        {'id': 'e1', 'name': 'A1', 'status': 'available'},
        {'id': 'e2', 'name': 'A2', 'status': 'available'},
        {'id': 'e3', 'name': 'Parada', 'status': 'maintenance'},
      ],
      orders: const [
        {
          'id': 'normal',
          'product_id': 'p1',
          'quantity': 2,
          'priority': 'normal',
          'deadline': '2026-08-22',
        },
        {
          'id': 'urgent',
          'product_id': 'p1',
          'quantity': 1,
          'priority': 'urgent',
          'deadline': '2026-08-22',
        },
      ],
    );

    expect(schedule.items.first.order['id'], 'urgent');
    expect(schedule.capacities, hasLength(2));
    expect(schedule.items.map((item) => item.equipment?['id']).toSet(), {
      'e1',
      'e2',
    });
    expect(schedule.unassigned, 0);
  });

  test('agrega vários produtos da mesma ordem', () {
    final minutes = service.estimateOrderMinutes(
      {
        'items': [
          {'product_id': 'p1', 'quantity': 2},
          {'product_id': 'p2', 'quantity': 3},
        ],
      },
      products: const [
        {
          'id': 'p1',
          'production_time_mode': 'unit',
          'production_time_minutes': 30,
        },
        {
          'id': 'p2',
          'production_time_mode': 'batch',
          'batch_quantity': 3,
          'batch_time_minutes': 90,
        },
      ],
    );

    expect(minutes, 150);
  });
}
