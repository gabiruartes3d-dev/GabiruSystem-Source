import 'dart:io';
import 'dart:typed_data';

import 'package:gabiru_app/services/quote_pdf_builder.dart';

Future<void> main(List<String> args) async {
  final outputPath = args.isEmpty
      ? '../output/pdf/orcamento-flutter-modelo.pdf'
      : args.first;
  final logoFile = File('assets/brand_logo.png');
  final Uint8List? logo = logoFile.existsSync()
      ? await logoFile.readAsBytes()
      : null;
  final regularFont = await File(
    'assets/fonts/Roboto-Regular.ttf',
  ).readAsBytes();
  final boldFont = await File('assets/fonts/Roboto-Bold.ttf').readAsBytes();
  final bytes = await QuotePdfBuilder.build(
    quote: const {
      'code': 'ORC-003',
      'client_name': 'Cliente de Exemplo',
      'vendor_name': 'Vendedor de Exemplo',
      'quote_date': '2026-08-08',
      'items': [
        {
          'product_name': 'Peça personalizada em impressão 3D',
          'quantity': 2,
          'unit_price': 75,
        },
      ],
      'subtotal': 150,
      'final_total': 142.50,
      'payment_method': 'pix',
      'pix_discount': 5,
      'payment_terms': 'Pagamento via PIX na aprovação do orçamento.',
      'notes': 'Validade: 10 dias.',
    },
    client: const {'name': 'Cliente de Exemplo', 'phone': '(71) 99999-9999'},
    company: const {'name': 'Gabiru Artes 3D'},
    logoBytes: logo,
    regularFontBytes: regularFont,
    boldFontBytes: boldFont,
  );
  final output = File(outputPath);
  await output.parent.create(recursive: true);
  await output.writeAsBytes(bytes, flush: true);
  stdout.writeln(output.absolute.path);
}
