import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/api_client.dart';
import 'package:gabiru_app/core/app_controller.dart';
import 'package:gabiru_app/screens/landing_screen.dart';
import 'package:http/testing.dart';

void main() {
  testWidgets('landing page apresenta a proposta e ações principais', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = AppController(
      ApiClient(client: MockClient((_) async => throw UnimplementedError())),
    );
    await tester.pumpWidget(
      MaterialApp(home: LandingScreen(controller: controller)),
    );
    await tester.pump();

    expect(find.textContaining('Gestão completa para sua'), findsOneWidget);
    expect(find.text('Começar grátis'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
