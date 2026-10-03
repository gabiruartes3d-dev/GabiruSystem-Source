import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/widgets/legacy_form.dart';
import 'package:gabiru_app/widgets/product_wizard_dialog.dart';

Finder _label(String value) => find.byWidgetPredicate(
  (widget) => widget is LabeledField && widget.label == value,
);

void main() {
  testWidgets('tempo salvo reabre em horas e minutos sem duplicação', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductWizardDialog(
            api: ApiClient(),
            categories: const [],
            equipments: const [],
            supplies: const [],
            marketplaceFees: const [],
            company: const {},
            initial: const {
              'name': 'Produto salvo',
              'print_time_hours': .36,
              'print_time_minutes': 22,
            },
          ),
        ),
      ),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
    await tester.pump();

    final printTimeFields = find.descendant(
      of: find.byWidgetPredicate(
        (widget) =>
            widget is LabeledField && widget.label == 'Tempo de Impressão',
      ),
      matching: find.byType(TextFormField),
    );
    final hours = printTimeFields.at(0);
    final minutes = printTimeFields.at(1);
    expect(tester.widget<TextFormField>(hours).controller?.text, '0');
    expect(tester.widget<TextFormField>(minutes).controller?.text, '22');
  });

  testWidgets('sincroniza margem e preço de venda nos dois sentidos', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductWizardDialog(
            api: ApiClient(),
            categories: const [],
            equipments: const [],
            supplies: const [],
            marketplaceFees: const [],
            company: const {},
            initial: const {
              'name': 'Produto de teste',
              'materials': [
                {'quantity': 100, 'total_cost': 100},
              ],
              'margin_percent': 30,
            },
          ),
        ),
      ),
    );

    for (var step = 0; step < 5; step++) {
      await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
      await tester.pump();
    }
    expect(find.textContaining('Altere a margem'), findsOneWidget);

    final margin = find.descendant(
      of: find.byWidgetPredicate(
        (widget) =>
            widget is LabeledField && widget.label == 'Margem de Lucro (%)',
      ),
      matching: find.byType(TextFormField),
    );
    final price = find.descendant(
      of: find.byWidgetPredicate(
        (widget) =>
            widget is LabeledField && widget.label == 'Preço de Venda (R\$)',
      ),
      matching: find.byType(TextFormField),
    );
    expect(tester.widget<TextFormField>(margin).controller?.text, '30');
    expect(tester.widget<TextFormField>(price).controller?.text, '130.00');

    await tester.enterText(margin, '50');
    await tester.pump();
    expect(tester.widget<TextFormField>(price).controller?.text, '150.00');

    // MoneyInputFormatter receives digits as cents, so 125,00 is 12500.
    await tester.enterText(price, '12500');
    await tester.pump();
    expect(tester.widget<TextFormField>(margin).controller?.text, '25.00');
  });

  testWidgets('calcula custos e preço por peça e por mesa', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 1050));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductWizardDialog(
            api: ApiClient(),
            categories: const [],
            equipments: const [],
            supplies: const [],
            marketplaceFees: const [],
            company: const {},
            initial: const {
              'name': 'Dez peças por mesa',
              'production_time_mode': 'batch',
              'batch_quantity': 10,
              'batch_time_minutes': 10,
              'materials': [
                {
                  'supply_name': 'Filamento',
                  'quantity': 100,
                  'unit': 'g',
                  'cost_per_unit': .12,
                  'total_cost': 12,
                },
              ],
              'margin_percent': 30,
            },
          ),
        ),
      ),
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
    await tester.pump();

    expect(find.text('Por mesa (várias peças por impressão)'), findsOneWidget);
    expect(_label('Quantidade de peças produzidas por mesa'), findsOneWidget);
    expect(find.textContaining('tempo médio por peça é 1'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
    await tester.pump();
    expect(find.text('Custo de materiais por mesa'), findsOneWidget);
    expect(find.text('Custo de materiais por peça'), findsOneWidget);
    expect(find.textContaining('12,00'), findsWidgets);
    expect(find.textContaining('1,20'), findsWidgets);

    await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
    await tester.pump();

    expect(find.text('Custo total por peça'), findsOneWidget);
    expect(find.text('Custo total da mesa'), findsOneWidget);
    expect(find.text('Preço de venda por peça'), findsOneWidget);
    expect(find.textContaining('Preço de venda da mesa'), findsOneWidget);
    expect(find.textContaining('15,60'), findsWidgets);
  });

  testWidgets('salva valores unitários e totais da mesa', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 1050));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Map<String, dynamic>? saved;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                saved = await ProductWizardDialog.show(
                  context,
                  api: ApiClient(),
                  categories: const [],
                  equipments: const [],
                  supplies: const [],
                  marketplaceFees: const [],
                  company: const {'hourly_rate': 60},
                  initial: const {
                    'name': 'Mesa com dez peças',
                    'production_time_mode': 'batch',
                    'batch_quantity': 10,
                    'batch_time_minutes': 10,
                    'prep_time_min': 10,
                    'materials': [
                      {
                        'supply_name': 'Filamento',
                        'quantity': 100,
                        'unit': 'g',
                        'cost_per_unit': .12,
                        'total_cost': 12,
                      },
                    ],
                    'margin_percent': 30,
                  },
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    for (var step = 0; step < 5; step++) {
      await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
      await tester.pump();
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Salvar'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!['production_time_mode'], 'batch');
    expect(saved!['batch_quantity'], 10);
    expect(saved!['print_time_minutes'], 1);
    expect(saved!['batch_time_minutes'], 10);
    expect(saved!['weight_grams'], 10);
    expect(saved!['batch_weight_grams'], 100);
    expect(saved!['total_material_cost'], 1.2);
    expect(saved!['batch_total_material_cost'], 12);
    expect(saved!['total_labor_cost'], 1);
    expect(saved!['batch_total_labor_cost'], 10);
    expect(saved!['total_production_cost'], 2.2);
    expect(saved!['batch_total_production_cost'], 22);
    expect(saved!['suggested_price'], 2.86);
    expect(saved!['batch_suggested_price'], 28.6);

    final unitMaterial = (saved!['materials'] as List).single as Map;
    final tableMaterial = (saved!['batch_materials'] as List).single as Map;
    expect(unitMaterial['quantity'], 10);
    expect(unitMaterial['total_cost'], 1.2);
    expect(tableMaterial['quantity'], 100);
    expect(tableMaterial['total_cost'], 12);
  });

  testWidgets('usa tarifa oficial e preserva precisão no custo de energia', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1100, 1050));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Map<String, dynamic>? saved;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () async {
                saved = await ProductWizardDialog.show(
                  context,
                  api: ApiClient(),
                  categories: const [],
                  equipments: const [
                    {
                      'id': 'printer-1',
                      'name': 'Impressora teste',
                      'power_watts': 180,
                      'energy_cost_per_kwh': .10,
                    },
                  ],
                  supplies: const [],
                  marketplaceFees: const [],
                  company: const {
                    'energy_config': {
                      'tariff_mode': 'automatic',
                      'official_tariff': {
                        'totalPerKwh': .87773,
                        'validFrom': '2026-04-22',
                        'validUntil': '2027-04-21',
                      },
                    },
                  },
                  initial: const {
                    'name': 'Peça de teste',
                    'equipment_id': 'printer-1',
                    'print_time_hours': 1,
                    'margin_percent': 30,
                  },
                );
              },
              child: const Text('Abrir'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    for (var step = 0; step < 5; step++) {
      await tester.tap(find.widgetWithText(FilledButton, 'Próximo'));
      await tester.pump();
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Salvar'));
    await tester.pumpAndSettle();

    expect(saved!['energy_consumption_kwh'], closeTo(.180, 1e-12));
    expect(saved!['energy_rate_per_kwh'], .87773);
    expect(saved!['total_energy_cost'], closeTo(.1579914, 1e-12));
    expect(saved!['energy_source'], 'ANEEL');
  });
}
