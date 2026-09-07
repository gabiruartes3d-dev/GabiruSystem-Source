import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/formatters.dart';
import '../core/calculations.dart';
import 'card_installments.dart';
import 'quote_naming.dart';

class QuotePdfBuilder {
  const QuotePdfBuilder._();

  static Future<Uint8List> build({
    required Map<String, dynamic> quote,
    Map<String, dynamic>? client,
    Map<String, dynamic>? company,
    Map<String, dynamic>? marketplaceFee,
    Uint8List? logoBytes,
    Uint8List? regularFontBytes,
    Uint8List? boldFontBytes,
  }) async {
    final baseFont = regularFontBytes == null
        ? pw.Font.helvetica()
        : pw.Font.ttf(ByteData.sublistView(regularFontBytes));
    final boldFont = boldFontBytes == null
        ? pw.Font.helveticaBold()
        : pw.Font.ttf(ByteData.sublistView(boldFontBytes));
    final document = pw.Document(
      title: 'Orçamento ${quoteDisplayName(quote, client: client)}',
      author: company?['name']?.toString() ?? 'Gabiru Artes 3D',
      creator: 'Gabiru System',
    );
    final items = _mapList(quote['items']);
    final subtotal = asDouble(quote['subtotal']) > 0
        ? asDouble(quote['subtotal'])
        : items.fold<double>(
            0,
            (sum, item) =>
                sum + asDouble(item['quantity']) * asDouble(item['unit_price']),
          );
    final feeValue = marketplaceFee == null
        ? 0.0
        : subtotal * asDouble(marketplaceFee['percentage']) / 100 +
              asDouble(marketplaceFee['fixed_value']);
    final base = subtotal + feeValue;
    final finalTotal = asDouble(quote['final_total'] ?? quote['total']) > 0
        ? asDouble(quote['final_total'] ?? quote['total'])
        : base;
    final discount = (base - finalTotal).clamp(0, double.infinity).toDouble();
    final cardInterest = quote['payment_method']?.toString() == 'card'
        ? (finalTotal - base).clamp(0, double.infinity).toDouble()
        : 0.0;
    final companyName = company?['name']?.toString().trim().isNotEmpty == true
        ? company!['name'].toString()
        : 'Gabiru Artes 3D';
    final orange = PdfColor.fromHex('#C45500');
    final dark = PdfColor.fromHex('#222222');
    final gray = PdfColor.fromHex('#5E5E5E');
    final softGray = PdfColor.fromHex('#FAFAFA');
    final border = PdfColor.fromHex('#D9D9D9');
    final logo = logoBytes == null ? null : pw.MemoryImage(logoBytes);
    const fixedPaymentTerms = '50% NA ENTRADA E 50% NA ENTREGA DO PEDIDO.';
    final savedPaymentTerms = quote['payment_terms']?.toString().trim() ?? '';
    final paymentTerms =
        savedPaymentTerms.isEmpty ||
            savedPaymentTerms.toUpperCase().contains('50% NA ENTRADA')
        ? (savedPaymentTerms.isEmpty ? fixedPaymentTerms : savedPaymentTerms)
        : '$fixedPaymentTerms\n$savedPaymentTerms';

    document.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(52, 48, 52, 38),
          theme: pw.ThemeData.withFont(base: baseFont, bold: boldFont),
        ),
        footer: (context) => pw.Column(
          children: [
            pw.Divider(color: border, thickness: .7),
            pw.SizedBox(height: 5),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  companyName,
                  style: pw.TextStyle(fontSize: 8, color: gray),
                ),
                pw.Text(
                  'Página ${context.pageNumber} de ${context.pagesCount}',
                  style: pw.TextStyle(fontSize: 8, color: gray),
                ),
              ],
            ),
          ],
        ),
        build: (context) => [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (logo != null) ...[
                pw.Container(
                  width: 62,
                  height: 38,
                  alignment: pw.Alignment.center,
                  child: pw.Image(logo, fit: pw.BoxFit.contain),
                ),
                pw.SizedBox(width: 10),
              ] else ...[
                pw.Container(
                  width: 40,
                  height: 32,
                  alignment: pw.Alignment.center,
                  decoration: pw.BoxDecoration(
                    color: orange,
                    borderRadius: pw.BorderRadius.circular(5),
                  ),
                  child: pw.Text(
                    'G3D',
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.SizedBox(width: 10),
              ],
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      companyName,
                      style: pw.TextStyle(
                        fontSize: 17,
                        fontWeight: pw.FontWeight.bold,
                        color: dark,
                      ),
                    ),
                    if (_companyDetails(company).isNotEmpty) ...[
                      pw.SizedBox(height: 3),
                      pw.Text(
                        _companyDetails(company),
                        style: pw.TextStyle(fontSize: 8.2, color: gray),
                      ),
                    ],
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'ORÇAMENTO',
                    style: pw.TextStyle(
                      fontSize: 22,
                      fontWeight: pw.FontWeight.bold,
                      color: dark,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    quote['code']?.toString() ?? '-',
                    style: pw.TextStyle(
                      fontSize: 12,
                      fontWeight: pw.FontWeight.bold,
                      color: dark,
                    ),
                  ),
                  pw.Text(
                    'Data: ${_date(quote['quote_date'])}',
                    style: pw.TextStyle(fontSize: 9.5, color: gray),
                  ),
                  if (_hasValue(quote['valid_until']))
                    pw.Text(
                      'Validade: ${_date(quote['valid_until'])}',
                      style: pw.TextStyle(fontSize: 9.5, color: gray),
                    ),
                  if (_hasValue(quote['delivery_date']))
                    pw.Text(
                      'Entrega: ${_date(quote['delivery_date'])}',
                      style: pw.TextStyle(fontSize: 9.5, color: gray),
                    ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 14),
          pw.Divider(color: border, thickness: .8),
          pw.SizedBox(height: 14),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 11,
            ),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: border, width: .8),
              borderRadius: pw.BorderRadius.circular(5),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _sectionTitle('CLIENTE', gray),
                pw.SizedBox(height: 6),
                pw.Wrap(
                  spacing: 12,
                  runSpacing: 3,
                  children: [
                    pw.RichText(
                      text: pw.TextSpan(
                        style: pw.TextStyle(fontSize: 9.5, color: dark),
                        children: [
                          const pw.TextSpan(text: 'Nome: '),
                          pw.TextSpan(
                            text:
                                quote['client_name']?.toString() ??
                                client?['name']?.toString() ??
                                '-',
                            style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    pw.Text(
                      'Telefone: ${client?['phone'] ?? client?['whatsapp'] ?? '-'}',
                      style: pw.TextStyle(fontSize: 9.5, color: dark),
                    ),
                    if (_hasValue(client?['email']))
                      pw.Text(
                        'E-mail: ${client?['email']}',
                        style: pw.TextStyle(fontSize: 9.5, color: dark),
                      ),
                    if (_hasValue(client?['cpf_cnpj']))
                      pw.Text(
                        'CPF/CNPJ: ${client?['cpf_cnpj']}',
                        style: pw.TextStyle(fontSize: 9.5, color: dark),
                      ),
                  ],
                ),
                if (_address(client).isNotEmpty) ...[
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'Endereço: ${_address(client)}',
                    style: pw.TextStyle(fontSize: 9.5, color: dark),
                  ),
                ],
                pw.SizedBox(height: 4),
                pw.RichText(
                  text: pw.TextSpan(
                    style: pw.TextStyle(fontSize: 9.5, color: dark),
                    children: [
                      const pw.TextSpan(text: 'Vendedor: '),
                      pw.TextSpan(
                        text:
                            quote['vendor_name']
                                    ?.toString()
                                    .trim()
                                    .isNotEmpty ==
                                true
                            ? quote['vendor_name'].toString()
                            : '-',
                        style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          _sectionTitle('PRODUTOS', dark),
          pw.SizedBox(height: 7),
          pw.TableHelper.fromTextArray(
            headers: const ['Produto', 'Qtd.', 'Valor unitário', 'Subtotal'],
            data: items
                .map(
                  (item) => [
                    _productDescription(item),
                    _quantity(item['quantity']),
                    _money(asDouble(item['unit_price'])),
                    _money(
                      asDouble(item['quantity']) * asDouble(item['unit_price']),
                    ),
                  ],
                )
                .toList(),
            columnWidths: const {
              0: pw.FlexColumnWidth(2.7),
              1: pw.FlexColumnWidth(.55),
              2: pw.FlexColumnWidth(1.05),
              3: pw.FlexColumnWidth(1.05),
            },
            headerDecoration: pw.BoxDecoration(color: PdfColors.white),
            headerStyle: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: dark,
            ),
            cellStyle: pw.TextStyle(fontSize: 9.5, color: dark),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 7,
            ),
            border: pw.TableBorder.all(color: border, width: .6),
            cellAlignments: const {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.center,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
          ),
          pw.NewPage(freeSpace: 265),
          pw.SizedBox(height: 11),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: border, width: .8),
              borderRadius: pw.BorderRadius.circular(5),
            ),
            child: pw.Column(
              children: [
                _totalRow('Subtotal:', subtotal, dark, dark),
                if (feeValue > 0) ...[
                  pw.SizedBox(height: 4),
                  _totalRow(
                    '${marketplaceFeeLabel(marketplaceFee)}:',
                    feeValue,
                    dark,
                    dark,
                  ),
                ],
                if (discount > 0) ...[
                  pw.SizedBox(height: 4),
                  _totalRow('Desconto:', -discount, dark, dark),
                ],
                if (cardInterest > 0) ...[
                  pw.SizedBox(height: 4),
                  _totalRow('Juros do cartão:', cardInterest, dark, dark),
                ],
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(vertical: 9),
            decoration: pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: border, width: 1.2)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'TOTAL:',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: orange,
                  ),
                ),
                pw.Text(
                  _money(finalTotal),
                  style: pw.TextStyle(
                    fontSize: 13,
                    fontWeight: pw.FontWeight.bold,
                    color: orange,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 15),
          _sectionTitle('OPÇÕES DE PAGAMENTO', gray),
          pw.SizedBox(height: 7),
          _selectedPaymentTable(quote, finalTotal, border, dark),
          pw.SizedBox(height: 11),
          _installmentComparisonTable(base, border, dark),
          if (paymentTerms.isNotEmpty ||
              (quote['notes']?.toString() ?? '').trim().isNotEmpty) ...[
            pw.SizedBox(height: 14),
            _sectionTitle('CONDIÇÕES E OBSERVAÇÕES', dark),
            pw.SizedBox(height: 7),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: softGray,
                borderRadius: pw.BorderRadius.circular(7),
              ),
              child: pw.Text(
                [
                  paymentTerms,
                  quote['notes']?.toString().trim() ?? '',
                ].where((value) => value.isNotEmpty).join('\n'),
                style: pw.TextStyle(fontSize: 8.5, color: gray),
              ),
            ),
          ],
          pw.SizedBox(height: 18),
          _sectionTitle('APROVAÇÃO DO ORÇAMENTO', dark),
          pw.SizedBox(height: 6),
          pw.Text(
            'Confirmo que li e aceito os itens, valores, prazos e condições apresentados neste orçamento.',
            style: pw.TextStyle(fontSize: 8.5, color: gray),
          ),
          pw.SizedBox(height: 28),
          pw.Row(
            children: [
              pw.Expanded(child: _signatureLine('Assinatura do cliente', gray)),
              pw.SizedBox(width: 28),
              pw.SizedBox(width: 130, child: _signatureLine('Data', gray)),
            ],
          ),
        ],
      ),
    );

    return document.save();
  }

  static pw.Widget _sectionTitle(String value, PdfColor color) => pw.Text(
    value,
    style: pw.TextStyle(
      fontSize: 8.5,
      letterSpacing: .5,
      fontWeight: pw.FontWeight.bold,
      color: color,
    ),
  );

  static pw.Widget _totalRow(
    String label,
    double value,
    PdfColor labelColor,
    PdfColor valueColor,
  ) => pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text(label, style: pw.TextStyle(fontSize: 8.5, color: labelColor)),
      pw.Text(
        value < 0 ? '- ${_money(value.abs())}' : _money(value),
        style: pw.TextStyle(
          fontSize: 8.5,
          fontWeight: pw.FontWeight.bold,
          color: valueColor,
        ),
      ),
    ],
  );

  static pw.Widget _signatureLine(String label, PdfColor color) => pw.Column(
    children: [
      pw.Container(
        height: 1,
        decoration: pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: color, width: .6)),
        ),
      ),
      pw.SizedBox(height: 4),
      pw.Text(label, style: pw.TextStyle(fontSize: 8, color: color)),
    ],
  );

  static pw.Widget _selectedPaymentTable(
    Map<String, dynamic> quote,
    double total,
    PdfColor border,
    PdfColor dark,
  ) {
    final method = quote['payment_method']?.toString() ?? 'pix';
    final installments = asDouble(
      quote['selected_installments'] ?? quote['installments'],
    ).round().clamp(1, 12);
    final label = switch (method) {
      'cash' => 'Dinheiro',
      'card' => 'Cartão de crédito',
      'transfer' || 'bank_transfer' => 'Transferência',
      'boleto' => 'Boleto',
      _ => 'PIX',
    };
    return pw.TableHelper.fromTextArray(
      headers: const ['Forma', 'Parcelas', 'Valor da Parcela', 'Total'],
      data: [
        [
          label,
          '${method == 'card' ? installments : 1}x',
          _money(total / (method == 'card' ? installments : 1)),
          _money(total),
        ],
      ],
      border: pw.TableBorder.all(color: border, width: .6),
      headerStyle: pw.TextStyle(
        fontSize: 8.5,
        fontWeight: pw.FontWeight.bold,
        color: dark,
      ),
      cellStyle: pw.TextStyle(
        fontSize: 8.8,
        fontWeight: pw.FontWeight.bold,
        color: dark,
      ),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      columnWidths: const {
        0: pw.FlexColumnWidth(.9),
        1: pw.FlexColumnWidth(1.1),
        2: pw.FlexColumnWidth(1.7),
        3: pw.FlexColumnWidth(1.15),
      },
      cellAlignments: const {
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerRight,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
      },
    );
  }

  static pw.Widget _installmentComparisonTable(
    double base,
    PdfColor border,
    PdfColor dark,
  ) {
    pw.Widget cell(
      String value, {
      pw.TextAlign align = pw.TextAlign.left,
      bool bold = false,
    }) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 5.5),
      child: pw.Text(
        value,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: bold ? pw.FontWeight.bold : null,
          color: dark,
        ),
      ),
    );

    List<pw.Widget> installmentCells(int count) {
      final rate = cardInstallmentRate(count);
      final total = cardInstallmentTotal(base, count);
      final label = 'Cartão (+${rate.toStringAsFixed(2)}%)';
      return [
        cell(label),
        cell('${count}x', align: pw.TextAlign.right),
        cell(_money(total / count), align: pw.TextAlign.right),
        cell(_money(total), align: pw.TextAlign.right),
      ];
    }

    return pw.Table(
      border: pw.TableBorder.all(color: border, width: .5),
      columnWidths: const {
        0: pw.FlexColumnWidth(1.55),
        1: pw.FlexColumnWidth(.52),
        2: pw.FlexColumnWidth(1.08),
        3: pw.FlexColumnWidth(1.08),
        4: pw.FlexColumnWidth(1.55),
        5: pw.FlexColumnWidth(.52),
        6: pw.FlexColumnWidth(1.08),
        7: pw.FlexColumnWidth(1.08),
      },
      children: List.generate(6, (index) {
        final left = installmentCells(index + 1);
        final right = installmentCells(index + 7);
        return pw.TableRow(children: [...left, ...right]);
      }),
    );
  }

  static List<Map<String, dynamic>> _mapList(dynamic value) => value is List
      ? value
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList()
      : const [];

  static String _date(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '-';
    final day = parsed.day.toString().padLeft(2, '0');
    final month = parsed.month.toString().padLeft(2, '0');
    return '$day/$month/${parsed.year}';
  }

  static String _money(double value) =>
      NumberFormat.currency(locale: 'pt_BR', symbol: r'R$').format(value);

  static String _quantity(dynamic value) {
    final quantity = asDouble(value);
    return quantity == quantity.roundToDouble()
        ? quantity.toStringAsFixed(0)
        : quantity.toStringAsFixed(2);
  }

  static String _productDescription(Map<String, dynamic> item) {
    final name = item['product_name']?.toString() ?? 'Produto';
    final sku = item['product_sku']?.toString().trim() ?? '';
    return sku.isEmpty ? name : '$name\nSKU: $sku';
  }

  static String _companyDetails(Map<String, dynamic>? company) {
    if (company == null) return '';
    return [
      company['cpf_cnpj'],
      company['phone'] ?? company['whatsapp'],
      company['email'],
      [company['city'], company['state']].where(_hasValue).join(' - '),
    ].where(_hasValue).join(' | ');
  }

  static String _address(Map<String, dynamic>? client) {
    if (client == null) return '';
    final street = [
      client['street'],
      client['street_number'],
      client['complement'],
    ].where(_hasValue).join(', ');
    final city = [
      client['neighborhood'],
      client['city'],
      client['state'],
    ].where(_hasValue).join(' - ');
    final zip = _hasValue(client['zip_code'])
        ? 'CEP ${client['zip_code']}'
        : '';
    return [street, city, zip].where((part) => part.isNotEmpty).join(' | ');
  }

  static bool _hasValue(Object? value) =>
      value?.toString().trim().isNotEmpty == true;
}
