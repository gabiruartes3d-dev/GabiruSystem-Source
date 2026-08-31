import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/app.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/core/app_controller.dart';
import 'package:gabiru_app/screens/auth/login_screen.dart';
import 'package:gabiru_app/services/biometric_auth_service.dart';
import 'package:gabiru_app/widgets/brand_logo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('login Google do Android informa callback próprio do aplicativo', () {
    final uri = ApiClient().googleLoginUri(
      'gabirusystem://oauth/callback',
      android: true,
    );

    expect(uri.host, 'mongoloide.azurewebsites.net');
    expect(uri.queryParameters['client'], 'android');
    expect(uri.queryParameters['returnUrl'], 'gabirusystem://oauth/callback');
  });

  testWidgets('aplicativo sem sessão inicia diretamente no login', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final controller = AppController(
      _LoginApi(),
      biometricAuth: _UnavailableBiometricAuth(),
    )..initializing = false;

    await tester.pumpWidget(GabiruApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Bem-vindo de volta'), findsOneWidget);
  });

  test('sessão salva permanece bloqueada até confirmar a digital', () async {
    SharedPreferences.setMockInitialValues({
      'gabiru_biometric_enabled': true,
      'gabiru_biometric_email': 'usuario@gabiru.com',
    });
    final biometrics = _BiometricAuth();
    final controller = AppController(
      _StoredSessionApi(),
      biometricAuth: biometrics,
    );

    await controller.bootstrap();

    expect(controller.requiresBiometricUnlock, isTrue);
    expect(controller.isAuthenticated, isFalse);
    expect(controller.canLoginWithBiometrics, isTrue);

    expect(await controller.loginWithBiometrics(), isTrue);
    expect(controller.requiresBiometricUnlock, isFalse);
    expect(controller.isAuthenticated, isTrue);
    expect(biometrics.authenticationCount, 1);
  });

  testWidgets('login mobile permite ativar a entrada com digital', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final api = _LoginApi();
    final biometrics = _BiometricAuth();
    final controller = AppController(api, biometricAuth: biometrics);

    await tester.pumpWidget(
      MaterialApp(home: LoginScreen(controller: controller)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BrandLogo), findsOneWidget);
    expect(find.text('Bem-vindo de volta'), findsOneWidget);
    expect(find.text('Continuar com Google'), findsOneWidget);
    expect(find.text('Ativar entrada com digital'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'E-mail'),
      'usuario@gabiru.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Senha'),
      'senha-segura',
    );
    await tester.tap(find.text('Ativar entrada com digital'));
    await tester.pump();
    await tester.ensureVisible(find.text('Entrar no sistema'));
    await tester.tap(find.text('Entrar no sistema'));
    await tester.pumpAndSettle();

    expect(api.loginCalled, isTrue);
    expect(biometrics.authenticationCount, 1);
    expect(controller.biometricEnabled, isTrue);
    expect(controller.isAuthenticated, isTrue);
    expect(tester.takeException(), isNull);
  });
}

class _BiometricAuth extends BiometricAuthService {
  int authenticationCount = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<bool> authenticate({required String reason}) async {
    authenticationCount++;
    return true;
  }
}

class _UnavailableBiometricAuth extends BiometricAuthService {
  @override
  Future<bool> isAvailable() async => false;
}

class _LoginApi extends ApiClient {
  bool loginCalled = false;

  @override
  Future<Map<String, dynamic>> login(String email, String password) async {
    loginCalled = true;
    return {'access_token': 'token-local'};
  }

  @override
  Future<Map<String, dynamic>> me() async => {
    'id': 'user-1',
    'email': 'usuario@gabiru.com',
    'role': 'user',
    'company_id': null,
  };
}

class _StoredSessionApi extends _LoginApi {
  @override
  bool get hasToken => true;

  @override
  Future<void> restoreToken() async {}
}
