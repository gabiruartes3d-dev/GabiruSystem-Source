import '../core/formatters.dart';
import '../core/calculations.dart';

String buildWhatsAppQuoteMessage({
  required Map<String, dynamic> quote,
  Map<String, dynamic>? client,
  Map<String, dynamic>? company,
  Map<String, dynamic>? marketplaceFee,
}) {
  final items = quote['items'] is List
      ? (quote['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList()
      : const <Map<String, dynamic>>[];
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
  final totalValue = asDouble(quote['final_total'] ?? quote['total']);
  final total = totalValue > 0 ? totalValue : base;
  final discount = (base - total).clamp(0, double.infinity).toDouble();
  final companyName = _value(company?['name'], fallback: 'Gabiru Artes 3D');
  final clientName = _value(
    client?['name'] ?? quote['client_name'],
    fallback: 'Cliente',
  );
  final code = _value(quote['code'], fallback: 'Sem número');
  final buffer = StringBuffer()
    ..writeln('*ORÇAMENTO $code*')
    ..writeln('*$companyName*')
    ..writeln()
    ..writeln('*Cliente:* $clientName');

  _writeIfPresent(buffer, 'CPF/CNPJ', client?['cpf_cnpj']);
  _writeIfPresent(buffer, 'Telefone', client?['whatsapp'] ?? client?['phone']);
  _writeIfPresent(buffer, 'E-mail', client?['email']);
  final address = _address(client);
  if (address.isNotEmpty) buffer.writeln('*Endereço:* $address');

  buffer
    ..writeln()
    ..writeln('*Data:* ${formatDate(quote['quote_date'])}');
  if (_hasValue(quote['valid_until'])) {
    buffer.writeln('*Válido até:* ${formatDate(quote['valid_until'])}');
  }
  if (_hasValue(quote['delivery_date'])) {
    buffer.writeln(
      '*Previsão de entrega:* ${formatDate(quote['delivery_date'])}',
    );
  }
  _writeIfPresent(buffer, 'Vendedor', quote['vendor_name']);

  buffer
    ..writeln()
    ..writeln('*ITENS*');
  if (items.isEmpty) {
    buffer.writeln('Nenhum item informado.');
  } else {
    for (final entry in items.indexed) {
      final item = entry.$2;
      final quantity = _quantity(item['quantity']);
      final unitPrice = asDouble(item['unit_price']);
      final lineTotal = asDouble(item['quantity']) * unitPrice;
      buffer
        ..writeln(
          '${entry.$1 + 1}. $quantity x ${_value(item['product_name'], fallback: 'Produto')}',
        )
        ..writeln(
          '   ${formatMoney(unitPrice)} cada | ${formatMoney(lineTotal)}',
        );
    }
  }

  buffer
    ..writeln()
    ..writeln('*RESUMO*')
    ..writeln('Subtotal: ${formatMoney(subtotal)}');
  if (feeValue > 0) {
    buffer.writeln(
      '${marketplaceFeeLabel(marketplaceFee)}: ${formatMoney(feeValue)}',
    );
  }
  if (discount > 0) buffer.writeln('Desconto: -${formatMoney(discount)}');
  buffer
    ..writeln('*TOTAL: ${formatMoney(total)}*')
    ..writeln()
    ..writeln('*PAGAMENTO*')
    ..writeln(_paymentDescription(quote, total));
  final savedTerms = quote['payment_terms']?.toString().trim() ?? '';
  final terms =
      savedTerms.isEmpty || savedTerms.toUpperCase().contains('50% NA ENTRADA')
      ? (savedTerms.isEmpty
            ? '50% NA ENTRADA E 50% NA ENTREGA DO PEDIDO.'
            : savedTerms)
      : '50% NA ENTRADA E 50% NA ENTREGA DO PEDIDO.\n$savedTerms';
  _writeIfPresent(buffer, 'Condições', terms);
  _writeIfPresent(buffer, 'Observações', quote['notes']);

  final companyContact = [
    company?['phone'] ?? company?['whatsapp'],
    company?['email'],
    _cityState(company),
  ].where(_hasValue).join(' | ');
  if (companyContact.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln(companyContact);
  }
  buffer
    ..writeln()
    ..write('Para aprovar, responda esta mensagem confirmando o orçamento.');
  return buffer.toString();
}

String whatsAppPhoneForClient(Map<String, dynamic>? client) {
  var digits = phoneDigits(client?['whatsapp'] ?? client?['phone']);
  if (digits.length >= 10 && digits.length <= 11) digits = '55$digits';
  return digits.length >= 12 ? digits : '';
}

String _paymentDescription(Map<String, dynamic> quote, double total) {
  final method = quote['payment_method']?.toString() ?? 'pix';
  final label = switch (method) {
    'cash' => 'Dinheiro',
    'card' => 'Cartão de crédito',
    'transfer' || 'bank_transfer' => 'Transferência bancária',
    'boleto' => 'Boleto',
    _ => 'PIX',
  };
  if (method != 'card') return '$label: ${formatMoney(total)} à vista';
  final installments = asDouble(
    quote['selected_installments'] ?? quote['installments'],
  ).round().clamp(1, 24);
  return '$label: ${installments}x de ${formatMoney(total / installments)} (total ${formatMoney(total)})';
}

String _address(Map<String, dynamic>? client) {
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
  final zip = _hasValue(client['zip_code']) ? 'CEP ${client['zip_code']}' : '';
  return [street, city, zip].where((part) => part.isNotEmpty).join(' | ');
}

String _cityState(Map<String, dynamic>? record) => record == null
    ? ''
    : [record['city'], record['state']].where(_hasValue).join(' - ');

void _writeIfPresent(StringBuffer buffer, String label, Object? value) {
  if (_hasValue(value)) buffer.writeln('*$label:* ${value.toString().trim()}');
}

bool _hasValue(Object? value) => value?.toString().trim().isNotEmpty == true;

String _value(Object? value, {required String fallback}) =>
    _hasValue(value) ? value.toString().trim() : fallback;

String _quantity(Object? value) {
  final quantity = asDouble(value);
  return quantity == quantity.roundToDouble()
      ? quantity.toStringAsFixed(0)
      : quantity.toStringAsFixed(2).replaceAll('.', ',');
}
