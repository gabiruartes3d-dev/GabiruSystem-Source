import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/services/quote_pdf_builder.dart';

void main() {
  test('gera o PDF de referência para inspeção visual', () async {
    const output = '../tmp/pdfs/orc003-generated.pdf';
    final bytes = await QuotePdfBuilder.build(
      quote: const {
        'code': 'ORC-003',
        'client_name': 'Cliente de Exemplo',
        'vendor_name': 'Vendedor de Exemplo',
        'quote_date': '2026-08-08',
        'items': [
          {'product_name': 'Produto 3D', 'quantity': 1, 'unit_price': 3.18},
        ],
        'subtotal': 3.18,
        'final_total': 3.18,
        'payment_method': 'card',
        'selected_installments': 2,
        'payment_terms': '50% no ato do pedido',
      },
      client: const {'phone': '(71) 99999-9999'},
      company: const {'name': 'Gabiru Artes 3D'},
      logoBytes: await File('assets/brand_logo.png').readAsBytes(),
      regularFontBytes: await File(
        'assets/fonts/Roboto-Regular.ttf',
      ).readAsBytes(),
      boldFontBytes: await File('assets/fonts/Roboto-Bold.ttf').readAsBytes(),
    );
    final destination = File(output);
    await destination.parent.create(recursive: true);
    await destination.writeAsBytes(bytes, flush: true);
    expect(destination.lengthSync(), greaterThan(5000));
  });
}
