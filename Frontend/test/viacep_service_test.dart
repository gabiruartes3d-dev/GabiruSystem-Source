import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/models/entity_catalog.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:gabiru_app/services/viacep_service.dart';
import 'package:gabiru_app/widgets/entity_form_dialog.dart';

void main() {
  test('consulta o CEP e converte os campos do ViaCEP', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://viacep.com.br/ws/01001000/json/');
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'cep': '01001-000',
            'logradouro': 'Praça da Sé',
            'bairro': 'Sé',
            'localidade': 'São Paulo',
            'uf': 'SP',
          }),
        ),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final address = await ViaCepService(
      client: client,
    ).findAddress('01001-000');

    expect(address.cep, '01001-000');
    expect(address.street, 'Praça da Sé');
    expect(address.neighborhood, 'Sé');
    expect(address.city, 'São Paulo');
    expect(address.state, 'SP');
  });

  test('não consulta CEP com quantidade inválida de dígitos', () async {
    var requested = false;
    final service = ViaCepService(
      client: MockClient((_) async {
        requested = true;
        return http.Response('{}', 200);
      }),
    );

    await expectLater(
      service.findAddress('1234'),
      throwsA(
        isA<ViaCepException>().having(
          (error) => error.message,
          'message',
          contains('8 dígitos'),
        ),
      ),
    );
    expect(requested, isFalse);
  });

  test('trata CEP inexistente sem impedir preenchimento manual', () async {
    final service = ViaCepService(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'erro': 'true'}), 200),
      ),
    );

    await expectLater(
      service.findAddress('99999999'),
      throwsA(
        isA<ViaCepException>().having(
          (error) => error.message,
          'message',
          contains('não encontrado'),
        ),
      ),
    );
  });

  test('trata indisponibilidade do serviço', () async {
    final service = ViaCepService(
      client: MockClient((_) async => http.Response('indisponível', 503)),
    );

    await expectLater(
      service.findAddress('01001000'),
      throwsA(
        isA<ViaCepException>().having(
          (error) => error.message,
          'message',
          contains('manualmente'),
        ),
      ),
    );
  });

  testWidgets('preenche automaticamente o endereço no cadastro do cliente', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 900));
    final service = ViaCepService(
      client: MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'cep': '01001-000',
              'logradouro': 'Praça da Sé',
              'bairro': 'Sé',
              'localidade': 'São Paulo',
              'uf': 'SP',
            }),
          ),
          200,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EntityFormDialog(
            config: EntityCatalog.clients,
            viaCepService: service,
          ),
        ),
      ),
    );

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(4), '01001000');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    final forms = tester.widgetList<TextFormField>(fields).toList();
    expect(forms[4].controller!.text, '01001-000');
    expect(forms[5].controller!.text, 'Praça da Sé');
    expect(forms[8].controller!.text, 'Sé');
    expect(forms[9].controller!.text, 'São Paulo');
    expect(forms[10].controller!.text, 'SP');
    expect(find.text('Endereço preenchido pelo ViaCEP.'), findsOneWidget);

    service.close();
  });
}
