import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/services/quote_naming.dart';

void main() {
  test('combina número e cliente no nome do orçamento', () {
    final quote = {'code': 'ORC-003', 'client_name': 'Cliente de Exemplo'};

    expect(quoteDisplayName(quote), 'ORC-003 - Cliente de Exemplo');
    expect(
      quotePdfFileName(quote),
      'Orçamento ORC-003 - Cliente de Exemplo.pdf',
    );
  });

  test('prioriza o nome atual do cadastro do cliente', () {
    final quote = {'code': 'ORC-010', 'client_name': 'Nome antigo'};

    expect(
      quoteDisplayName(quote, client: {'name': 'Nome atualizado'}),
      'ORC-010 - Nome atualizado',
    );
  });

  test('remove caracteres inválidos do nome do arquivo', () {
    final fileName = quotePdfFileName({
      'code': 'ORC/011',
      'client_name': 'Cliente: Teste * 3D',
    });

    expect(fileName, 'Orçamento ORC 011 - Cliente Teste 3D.pdf');
    expect(fileName, isNot(contains(RegExp(r'[<>:"/\\|?*]'))));
  });
}
