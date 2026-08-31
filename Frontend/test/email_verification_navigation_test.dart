import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/core/app_controller.dart';
import 'package:gabiru_app/screens/auth/register_screen.dart';
import 'package:gabiru_app/screens/company_setup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'confirmacao do email segue para a configuracao inicial da empresa',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(412, 915));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = _RegistrationController()..initializing = false;
      await tester.pumpWidget(
        MaterialApp(
          initialRoute: '/register',
          onGenerateInitialRoutes: (_) => [
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/register'),
              builder: (_) => RegisterScreen(controller: controller),
            ),
          ],
          routes: {
            '/': (_) => CompanySetupScreen(controller: controller),
            '/login': (_) => const SizedBox.shrink(),
          },
        ),
      );
      await tester.pump();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'E-mail'),
        'novo@gabiru.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Senha'),
        'senha-segura',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirmar senha'),
        'senha-segura',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Criar conta'));
      await tester.pumpAndSettle();

      expect(find.text('Verifique seu e-mail'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Código de verificação'),
        '123456',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Verificar'));
      await tester.pumpAndSettle();

      expect(controller.verified, isTrue);
      expect(find.byType(CompanySetupScreen), findsOneWidget);
      expect(find.text('Configure sua empresa'), findsOneWidget);
      expect(find.text('Verifique seu e-mail'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

class _RegistrationController extends AppController {
  _RegistrationController() : super(ApiClient());

  bool verified = false;

  @override
  Future<Map<String, dynamic>> register(String email, String password) async =>
      {'verification_required': true};

  @override
  Future<void> verifyOtp(String email, String code) async {
    verified = true;
    user = {
      'id': 'new-user',
      'email': email,
      'role': 'user',
      'company_id': null,
    };
    notifyListeners();
  }
}
