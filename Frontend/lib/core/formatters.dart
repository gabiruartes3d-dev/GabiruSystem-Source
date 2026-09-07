import 'package:intl/intl.dart';
import 'package:flutter/services.dart';

final _money = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
final _number = NumberFormat.decimalPattern('pt_BR');

String formatMoney(Object? value) => _money.format(asDouble(value));
String formatNumber(Object? value) => _number.format(asDouble(value));

String phoneDigits(Object? value) =>
    value?.toString().replaceAll(RegExp(r'\D'), '') ?? '';

String cepDigits(Object? value) =>
    value?.toString().replaceAll(RegExp(r'\D'), '') ?? '';

String formatCep(Object? value) {
  final digits = cepDigits(value);
  final limited = digits.length > 8 ? digits.substring(0, 8) : digits;
  if (limited.length <= 5) return limited;
  return '${limited.substring(0, 5)}-${limited.substring(5)}';
}

String formatPhone(Object? value) {
  final digits = phoneDigits(value);
  if (digits.isEmpty) return '';
  final limited = digits.length > 11 ? digits.substring(0, 11) : digits;
  if (limited.length <= 2) return limited;

  final area = limited.substring(0, 2);
  final remainder = limited.substring(2);
  if (remainder.length <= 1) return '$area $remainder';

  final first = remainder.substring(0, 1);
  final afterFirst = remainder.substring(1);
  if (afterFirst.length <= 4) return '$area $first.$afterFirst';
  return '$area $first.${afterFirst.substring(0, 4)}-${afterFirst.substring(4)}';
}

String normalizeSearchText(Object? value) {
  var text = value?.toString().trim().toLowerCase() ?? '';
  const replacements = {
    'á': 'a',
    'à': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };
  for (final entry in replacements.entries) {
    text = text.replaceAll(entry.key, entry.value);
  }
  return text.replaceAll(RegExp(r'\s+'), ' ');
}

bool searchableTextMatches(Object? value, String query) {
  final normalizedQuery = normalizeSearchText(query);
  if (normalizedQuery.isEmpty) return true;
  final normalizedValue = normalizeSearchText(value);
  if (normalizedValue.contains(normalizedQuery)) return true;
  final queryPhone = phoneDigits(query);
  return queryPhone.isNotEmpty && phoneDigits(value).contains(queryPhone);
}

class PhoneInputFormatter extends TextInputFormatter {
  const PhoneInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = formatPhone(newValue.text);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

class CepInputFormatter extends TextInputFormatter {
  const CepInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final formatted = formatCep(newValue.text);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Mantém os dados comerciais padronizados, sem alterar números, CEP, telefone
/// ou credenciais. A seleção é preservada para que digitação e colagem sigam
/// naturais para a pessoa usuária.
class UpperCaseTextFormatter extends TextInputFormatter {
  const UpperCaseTextFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final upper = newValue.text.toUpperCase();
    if (upper == newValue.text) return newValue;
    return newValue.copyWith(text: upper);
  }
}

/// Máscara monetária brasileira. O valor é digitado em centavos, evitando
/// números ambíguos e mantendo o conteúdo compatível com [asDouble].
class MoneyInputFormatter extends TextInputFormatter {
  const MoneyInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return const TextEditingValue();
    final cents = int.tryParse(digits) ?? 0;
    final whole = cents ~/ 100;
    final decimal = (cents % 100).toString().padLeft(2, '0');
    final groups = whole.toString().replaceAllMapped(
      RegExp(r'(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    final text = '$groups,$decimal';
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

String formatDate(Object? value) {
  final parsed = parseDate(value);
  if (parsed == null) return '—';
  final local = parsed.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  return '$day/$month/${local.year}';
}

/// Aceita tanto a data técnica já salva (AAAA-MM-DD) quanto o formato que a
/// pessoa vê e digita no Brasil (DD/MM/AAAA).
DateTime? parseDate(Object? value) {
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) return null;
  final technical = DateTime.tryParse(text);
  if (technical != null) return technical;
  final match = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(text);
  if (match == null) return null;
  final day = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final year = int.parse(match.group(3)!);
  final date = DateTime(year, month, day);
  return date.year == year && date.month == month && date.day == day
      ? date
      : null;
}

String formatDateInput(Object? value) {
  final parsed = parseDate(value);
  if (parsed == null) return value?.toString() ?? '';
  return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
}

String isoDate(Object? value) {
  final parsed = parseDate(value);
  if (parsed == null) return value?.toString().trim() ?? '';
  return '${parsed.year.toString().padLeft(4, '0')}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
}

double asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return tryParseLocalizedNumber(value) ?? 0;
}

double? tryParseLocalizedNumber(Object? value) {
  if (value is num) return value.toDouble();
  var text = value?.toString().trim() ?? '';
  if (text.isEmpty) return null;
  text = text
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('R\$', '')
      .replaceAll('%', '');
  final comma = text.lastIndexOf(',');
  final dot = text.lastIndexOf('.');
  if (comma >= 0 && dot >= 0) {
    if (comma > dot) {
      text = text.replaceAll('.', '').replaceAll(',', '.');
    } else {
      text = text.replaceAll(',', '');
    }
  } else if (comma >= 0) {
    text = text.replaceAll(',', '.');
  }
  return double.tryParse(text);
}

String friendlyValue(String key, Object? value) {
  if (value == null || value.toString().isEmpty) return '—';
  if (value is bool) return value ? 'Sim' : 'Não';
  if (key.contains('date') || key == 'deadline' || key == 'timestamp') {
    return formatDate(value);
  }
  if (key.contains('price') ||
      key.contains('cost') ||
      key == 'value' ||
      key.endsWith('_value') ||
      key == 'total' ||
      key == 'freight' ||
      key == 'subtotal') {
    return formatMoney(value);
  }
  if (value is List) return '${value.length} item(ns)';
  if (value is Map) return '${value.length} campo(s)';
  return value.toString();
}
