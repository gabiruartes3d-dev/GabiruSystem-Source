import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/plan_catalog.dart';

void main() {
  test('os quatro planos têm preços e capacidades progressivas', () {
    final free = PlanCatalog.get('free');
    final starter = PlanCatalog.get('starter');
    final pro = PlanCatalog.get('pro');
    final enterprise = PlanCatalog.get('enterprise');

    expect(PlanCatalog.all.keys, ['free', 'starter', 'pro', 'enterprise']);
    expect(free.monthlyPrice, lessThan(starter.monthlyPrice));
    expect(starter.monthlyPrice, lessThan(pro.monthlyPrice));
    expect(pro.monthlyPrice, lessThan(enterprise.monthlyPrice));
    expect(free.has(PlanFeature.orders), isFalse);
    expect(starter.has(PlanFeature.orders), isTrue);
    expect(starter.has(PlanFeature.kits), isFalse);
    expect(pro.has(PlanFeature.kits), isTrue);
    expect(pro.has(PlanFeature.localOfflineMode), isTrue);
    expect(enterprise.maxUsers, isNull);
    expect(enterprise.entityLimits, isEmpty);
  });

  test('alias premium continua compatível com clientes antigos', () {
    expect(PlanCatalog.normalize('premium'), 'pro');
    expect(PlanCatalog.get('premium').name, 'Profissional');
    expect(PlanCatalog.normalize('plano-desconhecido'), 'free');
  });
}
