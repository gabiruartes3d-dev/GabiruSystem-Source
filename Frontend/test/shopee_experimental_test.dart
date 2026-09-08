import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/experimental/experimental_registry.dart';
import 'package:gabiru_app/experimental/shopee/shopee_screen.dart';

class _ExperimentalApi extends ApiClient {
  bool flag = true;
  final calls = <String>[];
  Map<String, dynamic>? savedDraft;
  final product = <String, dynamic>{
    'id': 'product-a',
    'name': 'PRODUTO INTERNO',
    'description': 'DESCRIÇÃO',
    'price': 19.50,
    'stock': 3,
    'weightGrams': 200,
  };
  @override
  bool get hasToken => true;
  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? body,
    Duration timeout = const Duration(seconds: 18),
  }) async {
    calls.add('$method $path');
    if (path == '/api/experimental/features') {
      return {'shopeeIntegration': flag};
    }
    if (path.endsWith('/settings')) {
      return {
        'status': 'configured',
        'partnerId': 123,
        'shopId': 456,
        'environment': 'sandbox',
        'canTest': false,
      };
    }
    if (path.contains('/products?')) {
      return {
        'items': [
          {
            'product': product,
            'status': savedDraft == null ? 'not_published' : 'pending',
          },
        ],
        'hasMore': false,
      };
    }
    if (path.endsWith('/products/product-a')) {
      return {
        'product': product,
        'status': 'not_published',
        'draft': savedDraft,
      };
    }
    if (path.endsWith('/products/product-a/draft') && method == 'POST') {
      savedDraft = Map<String, dynamic>.from(body as Map);
      return {};
    }
    if (path.contains('/logs?')) return [];
    throw StateError('Chamada não esperada: $method $path');
  }
}

void main() {
  test('flag desligada remove opção sem consultar endpoints Shopee', () async {
    final api = _ExperimentalApi()..flag = false;
    expect(await loadExperimentalOptions(api), isEmpty);
    expect(api.calls, ['GET /api/experimental/features']);
  });

  testWidgets('rota direta desativada não carrega dados da integração', (
    tester,
  ) async {
    final api = _ExperimentalApi()..flag = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ShopeeScreen(api: api, initialSection: 2)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Integração indisponível'), findsOneWidget);
    expect(api.calls, ['GET /api/experimental/features']);
  });

  for (var section = 0; section < 4; section++) {
    testWidgets('seção $section cabe em 360px com texto ampliado', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _ExperimentalApi();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Scaffold(
            body: ShopeeScreen(api: api, initialSection: section),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(api.calls.where((call) => call.startsWith('POST')), isEmpty);
    });
  }

  testWidgets(
    'preparar publicação salva somente rascunho, preservando produto interno',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _ExperimentalApi();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ShopeeScreen(api: api, initialSection: 2)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Publicar • preparar'));
      await tester.pumpAndSettle();
      final title = find.widgetWithText(TextFormField, 'Título na Shopee');
      await tester.enterText(title, 'TÍTULO EXCLUSIVO SHOPEE');
      await tester.tap(find.text('Salvar rascunho'));
      await tester.pumpAndSettle();
      expect(api.savedDraft?['title'], 'TÍTULO EXCLUSIVO SHOPEE');
      expect(api.savedDraft?['weightKg'], .2);
      expect(api.savedDraft?['price'], 19.50);
      expect(api.product['name'], 'PRODUTO INTERNO');
      expect(api.calls.where((call) => call.startsWith('POST')), [
        'POST /api/integrations/shopee/products/product-a/draft',
      ]);
      expect(find.text('Shopee: Pendente'), findsOneWidget);
    },
  );
}
