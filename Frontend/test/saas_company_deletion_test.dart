import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/screens/saas_panel_screen.dart';

void main() {
  testWidgets(
    'exclusão definitiva informa a liberação dos e-mails e exige o nome',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(700, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _SaasDeletionApi();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SaasPanelScreen(api: api)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Excluir cliente'));
      await tester.pumpAndSettle();

      expect(find.text('Excluir cliente do SaaS?'), findsOneWidget);
      expect(find.textContaining('excluída definitivamente'), findsOneWidget);
      expect(
        find.textContaining('poderão ser cadastrados novamente'),
        findsOneWidget,
      );

      final destructiveButton = find.widgetWithText(
        FilledButton,
        'Excluir definitivamente',
      );
      expect(tester.widget<FilledButton>(destructiveButton).onPressed, isNull);

      final confirmationField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(confirmationField, 'Empresa Exemplo');
      await tester.pump();
      expect(
        tester.widget<FilledButton>(destructiveButton).onPressed,
        isNotNull,
      );

      await tester.tap(destructiveButton);
      await tester.pumpAndSettle();

      expect(api.deletedCompanyId, 'company-1');
      expect(find.text('Empresa Exemplo'), findsNothing);
      expect(
        find.textContaining('Os e-mails já podem ser reutilizados'),
        findsOneWidget,
      );
    },
  );
}

class _SaasDeletionApi extends ApiClient {
  String? deletedCompanyId;

  @override
  Future<List<Map<String, dynamic>>> list(
    String entity, {
    String sort = '-created_date',
    int limit = 500,
    bool forceRefresh = false,
  }) async => [
    {
      'id': 'company-1',
      'name': 'Empresa Exemplo',
      'city': 'Salvador',
      'state': 'BA',
      'plan_tier': 'pro',
      'access_status': 'active',
      'members': const [],
      'created_date': '2026-08-27T12:00:00Z',
    },
  ];

  @override
  Future<Map<String, dynamic>> deleteSaasCompany(String companyId) async {
    deletedCompanyId = companyId;
    return {'companyId': companyId, 'deletedUsers': 1, 'deletedFiles': 2};
  }
}
