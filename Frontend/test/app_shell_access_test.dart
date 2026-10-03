import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/core/app_controller.dart';
import 'package:gabiru_app/offline/local_database.dart';
import 'package:gabiru_app/screens/shell/app_shell.dart';

void main() {
  Future<void> renderShell(
    WidgetTester tester, {
    required bool saasOwner,
    ApiClient? api,
    String planTier = 'starter',
  }) async {
    await tester.binding.setSurfaceSize(const Size(1440, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = AppController(api ?? _EmptyApi())
      ..initializing = false
      ..user = {
        'id': 'user-1',
        'email': 'usuario@gabiru.test',
        'role': 'admin',
        'donoDoSAAS': saasOwner,
        'company_id': 'company-1',
      }
      ..company = {'id': 'company-1', 'name': 'Gabiru', 'plan_tier': planTier};

    await tester.pumpWidget(
      MaterialApp(home: AppShell(controller: controller)),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('administrador de cliente vê Pedidos e Configurações sem SaaS', (
    tester,
  ) async {
    await renderShell(tester, saasOwner: false);
    await tester.tap(find.text('Produção'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sistema'));
    await tester.pumpAndSettle();

    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Configurações'), findsOneWidget);
    expect(find.text('Dashboard SaaS'), findsNothing);
    expect(find.text('Painel SaaS'), findsNothing);
  });

  testWidgets('dono do SaaS recebe as páginas globais separadas', (
    tester,
  ) async {
    await renderShell(tester, saasOwner: true);
    await tester.tap(find.text('Produção'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sistema'));
    await tester.pumpAndSettle();

    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Configurações'), findsOneWidget);
    expect(find.text('Dashboard SaaS'), findsOneWidget);
    expect(find.text('Painel SaaS'), findsOneWidget);
  });

  testWidgets(
    'plano gratuito mantém recursos básicos e esconde módulos pagos',
    (tester) async {
      await renderShell(tester, saasOwner: false, planTier: 'free');
      await tester.tap(find.text('Produção'));
      await tester.pumpAndSettle();

      expect(find.text('Produtos'), findsOneWidget);
      expect(find.text('Orçamentos'), findsOneWidget);
      expect(find.text('Pedidos'), findsNothing);
      expect(find.text('Financeiro'), findsNothing);
      expect(find.text('Kits'), findsNothing);
    },
  );

  testWidgets('plano profissional libera todos os módulos avançados', (
    tester,
  ) async {
    await renderShell(tester, saasOwner: false, planTier: 'pro');
    await tester.tap(find.text('Produção'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gestão'));
    await tester.pumpAndSettle();

    expect(find.text('Pedidos'), findsOneWidget);
    expect(find.text('Financeiro'), findsOneWidget);
    expect(find.text('Kits'), findsOneWidget);
    expect(find.text('Relatórios'), findsOneWidget);
  });

  testWidgets('clique no ícone exibe as modificações da fila', (tester) async {
    await renderShell(tester, saasOwner: false, api: _QueueApi());

    await tester.tap(
      find.byTooltip('1 alteração(ões) aguardando sincronização'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Fila de sincronização'), findsOneWidget);
    expect(find.text('Impressora Dragão'), findsOneWidget);
    expect(find.textContaining('Criar · Produto'), findsOneWidget);
    expect(find.text('Pendente'), findsOneWidget);

    await tester.tap(find.text('Impressora Dragão'));
    await tester.pumpAndSettle();

    expect(find.text('Dados que serão cadastrados'), findsOneWidget);
    expect(find.text('Nome'), findsOneWidget);
    expect(find.textContaining('49,90'), findsOneWidget);
  });
}

class _EmptyApi extends ApiClient {
  @override
  Future<List<Map<String, dynamic>>> list(
    String entity, {
    String sort = '-created_date',
    int limit = 500,
    bool forceRefresh = false,
  }) async => [];
}

class _QueueApi extends _EmptyApi {
  @override
  SyncSnapshot get sync => const SyncSnapshot(pending: 1);

  @override
  List<Map<String, dynamic>> syncQueueOperations() => [
    {
      'operation_id': 'op-1',
      'operation': 'create',
      'entity': 'Product',
      'record_id': 'product-1',
      'status': 'pending',
      'created_at': '2026-08-14T14:35:00Z',
      'values': {
        'name': 'Impressora Dragão',
        'sale_price': 49.9,
        '_client_mutation_id': 'hidden',
      },
    },
  ];
}
