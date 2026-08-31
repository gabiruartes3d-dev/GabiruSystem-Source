import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/services/quote_pdf_builder.dart';

void main() {
  test('gera documento PDF válido com os dados do orçamento', () async {
    final bytes = await QuotePdfBuilder.build(
      quote: const {
        'code': 'ORC-003',
        'client_name': 'Cliente de Exemplo',
        'vendor_name': 'Vendedor de Exemplo',
        'quote_date': '2026-08-08',
        'items': [
          {'product_name': 'Produto 3D', 'quantity': 2, 'unit_price': 75},
        ],
        'subtotal': 150,
        'final_total': 142.50,
        'payment_method': 'pix',
        'payment_terms': 'Pagamento na aprovação do orçamento.',
      },
      client: const {'phone': '(71) 99999-9999'},
      company: const {'name': 'Gabiru Artes 3D'},
      regularFontBytes: await File(
        'assets/fonts/Roboto-Regular.ttf',
      ).readAsBytes(),
      boldFontBytes: await File('assets/fonts/Roboto-Bold.ttf').readAsBytes(),
    );

    expect(utf8.decode(bytes.take(4).toList()), '%PDF');
    expect(bytes.length, greaterThan(5000));
  });
}
