import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/widgets/data_bar_chart.dart';
import 'package:gabiru_app/widgets/legacy_form.dart';
import 'package:gabiru_app/widgets/responsive_page_header.dart';

void main() {
  Future<void> usePhoneSurface(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  testWidgets('indicador de seis etapas não estoura no celular', (
    tester,
  ) async {
    await usePhoneSurface(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: LegacyStepIndicator(
              labels: [
                'Informações',
                'Uploads',
                'Equipamento',
                'Materiais',
                'Mão de Obra',
                'Preço',
              ],
              current: 1,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Preço'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rodapé do modal quebra ações sem overflow', (tester) async {
    await usePhoneSurface(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LegacyModalShell(
            title: 'Visualizar Orçamento',
            actions: [
              OutlinedButton(onPressed: () {}, child: const Text('Fechar')),
              const Spacer(),
              FilledButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.chat_outlined),
                label: const Text('WhatsApp'),
              ),
            ],
            child: const SizedBox(height: 900),
          ),
        ),
      ),
    );

    expect(find.text('WhatsApp'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cabeçalho longo e gráfico agrupado cabem no celular', (
    tester,
  ) async {
    await usePhoneSurface(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                ResponsivePageHeader(
                  icon: Icons.storefront_outlined,
                  title: 'Taxas de Marketplace',
                  description:
                      'Cadastre taxas e comissões por faixa de valor dos marketplaces.',
                  actions: [
                    FilledButton(
                      onPressed: () {},
                      child: const Text('Nova Taxa'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                DataBarChart(
                  labels: const [
                    '01/08',
                    '02/08',
                    '03/08',
                    '04/08',
                    '05/08',
                    '06/08',
                  ],
                  series: const [
                    DataBarSeries(
                      label: 'Receita',
                      values: [10, 20, 30, 40, 50, 60],
                      color: Colors.green,
                    ),
                    DataBarSeries(
                      label: 'Custo',
                      values: [5, 10, 12, 18, 22, 30],
                      color: Colors.orange,
                    ),
                    DataBarSeries(
                      label: 'Lucro',
                      values: [5, 10, 18, 22, 28, 30],
                      color: Colors.blue,
                    ),
                  ],
                  valueFormatter: _money,
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Nova Taxa'), findsOneWidget);
    expect(find.text('Lucro'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

String _money(double value) => 'R\$ ${value.toStringAsFixed(2)}';
