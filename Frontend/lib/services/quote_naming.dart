String quoteClientName(
  Map<String, dynamic> quote, {
  Map<String, dynamic>? client,
}) {
  final linkedName = client?['name']?.toString().trim() ?? '';
  if (linkedName.isNotEmpty) return linkedName;
  return quote['client_name']?.toString().trim() ?? '';
}

String quoteDisplayName(
  Map<String, dynamic> quote, {
  Map<String, dynamic>? client,
}) {
  final code = quote['code']?.toString().trim() ?? '';
  final clientName = quoteClientName(quote, client: client);
  final number = code.isEmpty ? 'Orçamento' : code;
  return clientName.isEmpty ? number : '$number - $clientName';
}

String quotePdfFileName(
  Map<String, dynamic> quote, {
  Map<String, dynamic>? client,
}) {
  final displayName = quoteDisplayName(quote, client: client);
  final prefix = displayName == 'Orçamento' ? '' : 'Orçamento ';
  final safeName = '$prefix$displayName'
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceFirst(RegExp(r'[. ]+$'), '');
  return '${safeName.isEmpty ? 'Orçamento' : safeName}.pdf';
}
