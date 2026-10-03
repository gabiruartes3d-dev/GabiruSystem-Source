import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/screens/quotes_screen.dart';

void main() {
  testWidgets('tela de orçamentos renderiza sem exceção', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: QuotesScreen(api: _FakeApiClient())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Orçamentos'), findsOneWidget);
    expect(find.text('ORC-003 - Cliente de Exemplo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _FakeApiClient extends ApiClient {
  @override
  Future<List<Map<String, dynamic>>> list(
    String entity, {
    String sort = '-created_date',
    int limit = 500,
    bool forceRefresh = false,
  }) async => switch (entity) {
    'Quote' => [
      {
        'id': 'quote-1',
        'code': 'ORC-003',
        'client_id': 'client-1',
        'client_name': 'Cliente de Exemplo',
        'vendor_name': 'Vendedor de Exemplo',
        'quote_date': '2026-08-08',
        'status': 'draft',
        'subtotal': 150,
        'total': 142.5,
        'final_total': 142.5,
        'items': [
          {'product_name': 'Produto 3D', 'quantity': 2, 'unit_price': 75},
        ],
      },
    ],
    'Client' => [
      {'id': 'client-1', 'name': 'Cliente de Exemplo'},
    ],
    'Company' => [
      {'id': 'company-1', 'name': 'Gabiru Artes 3D'},
    ],
    _ => [],
  };
}
