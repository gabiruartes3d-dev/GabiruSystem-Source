import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/services/quote_share_message.dart';

void main() {
  test('gera mensagem completa e direcionada para o WhatsApp do cliente', () {
    final message = buildWhatsAppQuoteMessage(
      quote: const {
        'code': 'ORC-010',
        'client_name': 'Maria Souza',
        'vendor_name': 'João',
        'quote_date': '2026-08-29',
        'delivery_date': '2026-09-05',
        'valid_until': '2026-09-02',
        'items': [
          {'product_name': 'Dragão 3D', 'quantity': 2, 'unit_price': 50},
        ],
        'subtotal': 100,
        'final_total': 95,
        'payment_method': 'pix',
        'payment_terms': '50% na aprovação.',
        'notes': 'Cor azul.',
      },
      client: const {
        'name': 'Maria Souza',
        'phone': '(71) 99999-0000',
        'email': 'maria@example.com',
        'cpf_cnpj': '000.000.000-00',
        'city': 'Salvador',
        'state': 'BA',
      },
      company: const {'name': 'Gabiru Artes 3D'},
    );

    expect(message, contains('*ORÇAMENTO ORC-010*'));
    expect(message, contains('2 x Dragão 3D'));
    expect(message, contains('Subtotal: R\$ 100,00'));
    expect(message, contains('*TOTAL: R\$ 95,00*'));
    expect(message, contains('*Válido até:* 02/09/2026'));
    expect(message, contains('*Previsão de entrega:* 05/09/2026'));
    expect(message, contains('*Condições:* 50% NA ENTRADA E 50% NA ENTREGA DO PEDIDO.'));
    expect(message, contains('50% na aprovação.'));
    expect(message, isNot(contains('unit_cost')));
    expect(
      whatsAppPhoneForClient(const {'phone': '(71) 99999-0000'}),
      '5571999990000',
    );
  });
}
