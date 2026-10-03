import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/models/entity_catalog.dart';
import 'package:gabiru_app/screens/categories_screen.dart';
import 'package:gabiru_app/screens/entity_screen.dart';
import 'package:gabiru_app/screens/financial_screen.dart';
import 'package:gabiru_app/screens/marketplace_fees_screen.dart';
import 'package:gabiru_app/screens/production_screen.dart';
import 'package:gabiru_app/screens/products_screen.dart';
import 'package:gabiru_app/screens/quotes_screen.dart';
import 'package:gabiru_app/screens/sales_screen.dart';
import 'package:gabiru_app/screens/supplies_screen.dart';

class _FakeApi extends ApiClient {
  final Map<String, List<Map<String, dynamic>>> data = {
    'Product': [
      {
        'id': 'p1',
        'name': 'Peça teste',
        'sku': 'PROD-001',
        'category': 'Decoração',
        'description': 'Produto para conferir os detalhes.',
        'weight_grams': 120,
        'print_time_hours': 2,
        'stock_quantity': 4,
        'suggested_price': 25,
        'total_production_cost': 10,
        'margin_percent': 150,
        'materials': [
          {
            'supply_name': 'PLA Branco',
            'quantity': 120,
            'unit': 'g',
            'total_cost': 12,
          },
        ],
      },
    ],
    'Category': [
      {'id': 'c1', 'name': 'Decoração', 'type': 'product', 'color': '#3b82f6'},
    ],
    'Equipment': [
      {'id': 'e1', 'name': 'A1 001', 'status': 'available'},
    ],
    'Supply': [
      {
        'id': 's1',
        'name': 'PLA Branco',
        'unit': 'g',
        'cost_per_unit': .1,
        'quantity_in_stock': 1000,
        'min_stock_alert': 100,
      },
    ],
    'Client': [
      {'id': 'cl1', 'name': 'Cliente teste'},
    ],
    'Vendor': [
      {'id': 'v1', 'name': 'Vendedor teste'},
    ],
    'MarketplaceFee': [
      {
        'id': 'm1',
        'name': 'Mercado Livre',
        'marketplace': 'Mercado Livre',
        'active': true,
        'percentage': 16,
      },
    ],
    'Order': [],
    'CustomerOrder': [],
    'Quote': [],
    'FinancialEntry': [],
    'InventoryItem': [],
  };

  @override
  Future<List<Map<String, dynamic>>> list(
    String entity, {
    String sort = '-created_date',
    int limit = 500,
    bool forceRefresh = false,
  }) async =>
      data[entity]?.map((item) => Map<String, dynamic>.from(item)).toList() ??
      [];
}

Future<void> _showScreen(
  WidgetTester tester,
  Widget screen, {
  Size size = const Size(1440, 1000),
}) async {
  await tester.binding.setSurfaceSize(size);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: screen),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _label(String value) => find.textContaining(value, findRichText: true);

void main() {
  late _FakeApi api;

  setUp(() => api = _FakeApi());

  tearDown(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  testWidgets('categorias abre o modal fiel de cadastro', (tester) async {
    await _showScreen(tester, CategoriesScreen(api: api));
    await tester.tap(find.text('Nova Categoria').first);
    await tester.pumpAndSettle();
    expect(_label('Nome'), findsWidgets);
    expect(_label('Tipo'), findsWidgets);
    expect(_label('Cor'), findsWidgets);
  });

  testWidgets('cliente abre dados pessoais, endereço e observações', (
    tester,
  ) async {
    await _showScreen(
      tester,
      EntityScreen(api: api, config: EntityCatalog.clients),
    );
    await tester.tap(find.text('Novo Cliente').first);
    await tester.pumpAndSettle();
    expect(find.text('Dados Pessoais'), findsOneWidget);
    expect(find.text('Endereço'), findsOneWidget);
    expect(_label('Telefone'), findsWidgets);
    expect(_label('CEP'), findsWidgets);
    expect(find.byTooltip('Consultar CEP'), findsOneWidget);
    expect(find.text('Observações'), findsWidgets);
  });

  testWidgets('equipamento abre depreciação e custos operacionais', (
    tester,
  ) async {
    await _showScreen(
      tester,
      EntityScreen(api: api, config: EntityCatalog.equipments),
    );
    await tester.tap(find.text('Novo Equipamento').first);
    await tester.pumpAndSettle();
    expect(_label('Tipo de Equipamento'), findsWidgets);
    expect(find.text('Depreciação (Opcional)'), findsOneWidget);
    expect(_label('Custo Operacional por Hora (R\$/h)'), findsWidgets);
  });

  testWidgets('vendedor abre contato, comissão e status ativo', (tester) async {
    await _showScreen(
      tester,
      EntityScreen(api: api, config: EntityCatalog.vendors),
    );
    await tester.tap(find.text('Novo Vendedor').first);
    await tester.pumpAndSettle();
    expect(_label('WhatsApp'), findsWidgets);
    expect(_label('Comissão'), findsWidgets);
    expect(find.text('Vendedor ativo'), findsOneWidget);
  });

  testWidgets('pedidos abre acompanhamento, prioridade e pagamento', (
    tester,
  ) async {
    await _showScreen(
      tester,
      EntityScreen(api: api, config: EntityCatalog.customerOrders),
    );
    await tester.tap(find.text('Novo Pedido').first);
    await tester.pumpAndSettle();

    expect(find.text('Identificação'), findsOneWidget);
    expect(find.text('Acompanhamento'), findsOneWidget);
    expect(_label('Cliente'), findsWidgets);
    expect(_label('Prioridade'), findsWidgets);
    expect(_label('Pagamento'), findsWidgets);
    expect(_label('Prazo de entrega'), findsWidgets);
  });

  testWidgets('estoque abre categoria, local e custo unitário', (tester) async {
    await _showScreen(
      tester,
      EntityScreen(api: api, config: EntityCatalog.inventory),
    );
    await tester.tap(find.text('Novo Item').first);
    await tester.pumpAndSettle();
    expect(_label('Categoria'), findsWidgets);
    expect(_label('Local'), findsWidgets);
    expect(_label('Custo unitário'), findsWidgets);
  });

  testWidgets('produto abre o assistente de seis etapas', (tester) async {
    await _showScreen(tester, ProductsScreen(api: api));
    await tester.tap(find.text('Novo Produto').first);
    await tester.pumpAndSettle();
    for (final label in [
      'Informações',
      'Uploads',
      'Equipamento',
      'Materiais',
      'Mão de Obra',
      'Preço',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(_label('Nome do Produto'), findsWidgets);
  });

  testWidgets('detalhes do produto abre visualização sem editar', (
    tester,
  ) async {
    await _showScreen(
      tester,
      ProductsScreen(api: api),
      size: const Size(412, 915),
    );
    await tester.tap(find.text('Ver detalhes').first);
    await tester.pumpAndSettle();

    expect(find.text('Detalhes do Produto'), findsOneWidget);
    expect(find.text('PROD-001'), findsOneWidget);
    expect(find.text('Custos'), findsOneWidget);
    expect(find.text('Materiais'), findsWidgets);
    expect(find.text('Editar Produto'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Editar'));
    await tester.pumpAndSettle();
    expect(find.text('Editar Produto'), findsOneWidget);
  });

  testWidgets('ordem abre o assistente de quatro etapas', (tester) async {
    await _showScreen(tester, ProductionScreen(api: api));
    await tester.tap(find.text('Nova Ordem').first);
    await tester.pumpAndSettle();
    for (final label in ['Básico', 'Campos', 'Arquivos', 'Resumo']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(_label('Produto'), findsWidgets);
  });

  testWidgets('orçamento abre cliente, produtos, valores e resumo', (
    tester,
  ) async {
    await _showScreen(tester, QuotesScreen(api: api));
    await tester.tap(find.text('Novo Orçamento').first);
    await tester.pumpAndSettle();
    for (final label in ['Cliente', 'Produtos', 'Valores', 'Resumo']) {
      expect(find.text(label), findsWidgets);
    }
    expect(find.text('Cadastrar novo cliente'), findsOneWidget);
    expect(find.text('Cadastrar novo vendedor'), findsOneWidget);
  });

  testWidgets('venda abre todos os campos necessários', (tester) async {
    await _showScreen(tester, SalesScreen(api: api));
    await tester.tap(find.text('Registrar Venda').first);
    await tester.pumpAndSettle();
    expect(_label('Produto'), findsWidgets);
    expect(_label('Cliente (opcional)'), findsWidgets);
    expect(_label('Quantidade'), findsWidgets);
    expect(_label('Preço Unitário'), findsWidgets);

    await tester.tap(find.text('Pix').last);
    await tester.pumpAndSettle();
    expect(find.text('Fiado (a receber)'), findsOneWidget);
    await tester.tap(find.text('Fiado (a receber)'));
    await tester.pumpAndSettle();
    expect(_label('Cliente devedor'), findsWidgets);
    expect(_label('Vencimento do fiado'), findsWidgets);
    expect(
      find.text('Ao registrar, será criada uma conta a receber no Financeiro.'),
      findsOneWidget,
    );
  });

  testWidgets('financeiro abre parcelamento e observações', (tester) async {
    await _showScreen(tester, FinancialScreen(api: api));
    await tester.tap(find.text('Nova Entrada').first);
    await tester.pumpAndSettle();
    expect(_label('Valor Total'), findsWidgets);
    expect(_label('Data de Vencimento'), findsWidgets);
    expect(_label('Cliente devedor (opcional)'), findsWidgets);
    expect(find.text('Conta parcelada'), findsOneWidget);
    expect(_label('Observações (Opcional)'), findsWidgets);
  });

  testWidgets('taxa abre faixas dinâmicas de marketplace', (tester) async {
    await _showScreen(tester, MarketplaceFeesScreen(api: api));
    await tester.tap(find.text('Nova Taxa').first);
    await tester.pumpAndSettle();
    expect(find.text('Taxa Padrão'), findsOneWidget);
    expect(find.text('Faixas de Taxa por Valor'), findsOneWidget);
    expect(find.text('Adicionar Faixa'), findsOneWidget);
  });

  testWidgets('insumo abre dados, fornecedor, link e cor', (tester) async {
    await _showScreen(tester, SuppliesScreen(api: api));
    await tester.tap(find.text('Novo Insumo').first);
    await tester.pumpAndSettle();
    expect(_label('Fornecedor'), findsWidgets);
    expect(_label('Link de Compra'), findsWidgets);
    expect(_label('Cor do Insumo'), findsWidgets);
  });
}
