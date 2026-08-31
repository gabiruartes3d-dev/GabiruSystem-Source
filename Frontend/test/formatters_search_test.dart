import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/core/formatters.dart';

void main() {
  test('telefone é armazenado em dígitos e exibido no padrão brasileiro', () {
    expect(phoneDigits('73 9.9123-4567'), '73991234567');
    expect(formatPhone('73991234567'), '73 9.9123-4567');
  });

  test('busca ignora acentos, espaços, caixa e máscara de telefone', () {
    expect(searchableTextMatches('  João   da Silva ', 'JOAO DA'), isTrue);
    expect(searchableTextMatches('73 9.9123-4567', '73991234567'), isTrue);
    expect(searchableTextMatches('Maria', 'joao'), isFalse);
  });
}
