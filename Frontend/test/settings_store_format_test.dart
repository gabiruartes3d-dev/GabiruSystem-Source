import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/core/app_controller.dart';
import 'package:gabiru_app/screens/settings_screen.dart';

void main() {
  testWidgets('criador da loja confirma FORMATAR antes da exclusão', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = _FormatController()
      ..user = {
        'id': 'owner-1',
        'email': 'owner@gabiru.test',
        'company_id': 'company-1',
      }
      ..company = {
        'id': 'company-1',
        'name': 'Loja de teste',
        'created_by_id': 'owner-1',
      };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SettingsScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Formatar sistema'),
      350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -180));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Formatar sistema'));
    await tester.pumpAndSettle();
    expect(find.text('Formatar todo o sistema?'), findsOneWidget);
    expect(find.textContaining('arquivos salvos no servidor'), findsOneWidget);

    final destructiveButton = find.widgetWithText(
      FilledButton,
      'Apagar tudo e formatar',
    );
    expect(tester.widget<FilledButton>(destructiveButton).onPressed, isNull);
    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogField, 'FORMATAR');
    await tester.pump();
    expect(tester.widget<FilledButton>(destructiveButton).onPressed, isNotNull);

    await tester.tap(destructiveButton);
    await tester.pumpAndSettle();
    expect(controller.formatCalled, isTrue);
  });

  testWidgets('membro que não criou a loja não vê a área de formatação', (
    tester,
  ) async {
    final controller = _FormatController()
      ..user = {
        'id': 'member-1',
        'email': 'member@gabiru.test',
        'company_id': 'company-1',
      }
      ..company = {
        'id': 'company-1',
        'name': 'Loja de teste',
        'created_by_id': 'owner-1',
      };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SettingsScreen(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Área de risco da loja'), findsNothing);
    expect(find.text('Formatar sistema'), findsNothing);
  });
}

class _FormatController extends AppController {
  _FormatController() : super(ApiClient());

  bool formatCalled = false;

  @override
  Future<Map<String, dynamic>> formatStore() async {
    formatCalled = true;
    company = null;
    user = {...?user, 'company_id': null};
    notifyListeners();
    return {'success': true, 'failedFiles': 0, 'user': user};
  }
}
