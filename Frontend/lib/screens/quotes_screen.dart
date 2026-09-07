import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/calculations.dart';
import '../core/formatters.dart';
import '../core/product_kits.dart';
import '../models/entity_catalog.dart';
import '../services/quote_naming.dart';
import '../services/card_installments.dart';
import '../services/quote_pdf_service.dart';
import '../services/quote_share_message.dart';
import '../widgets/app_search_field.dart';
import '../widgets/entity_form_dialog.dart';
import '../widgets/feedback.dart';
import '../widgets/legacy_form.dart';
import '../widgets/record_action_menu.dart';
import '../widgets/responsive_page_header.dart';

class QuotesScreen extends StatefulWidget {
  const QuotesScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<QuotesScreen> createState() => _QuotesScreenState();
}

class _QuotesScreenState extends State<QuotesScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _quotes = [];
  List<Map<String, dynamic>> _clients = [];
  List<Map<String, dynamic>> _vendors = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _fees = [];
  List<Map<String, dynamic>> _companies = [];
  bool _loading = true;
  bool _hasLoaded = false;
  String _status = '';
  String _sort = 'recent';

  @override
  void initState() {
    super.initState();
    _search.addListener(_refresh);
    _load();
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final result = await Future.wait([
        widget.api.list('Quote'),
        widget.api.list('Client'),
        widget.api.list('Vendor'),
        widget.api.list('Product'),
        widget.api.list('ProductKit'),
        widget.api.list('MarketplaceFee'),
        widget.api.list('Company'),
      ]);
      if (mounted) {
        setState(() {
          _quotes = result[0];
          _clients = result[1];
          _vendors = result[2];
          _products = productCatalogWithKits(result[3], result[4]);
          _fees = result[5];
          _companies = result[6];
        });
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  List<Map<String, dynamic>> get _visible {
    final query = _search.text.trim();
    final result = _quotes.where((item) {
      final matchesText =
          query.isEmpty ||
          searchableTextMatches(
            '${item['code']} ${item['client_name']} ${item['vendor_name']}',
            query,
          );
      return matchesText && (_status.isEmpty || item['status'] == _status);
    }).toList();
    if (_sort == 'value') {
      result.sort(
        (a, b) => asDouble(b['total']).compareTo(asDouble(a['total'])),
      );
    }
    if (_sort == 'client') {
      result.sort(
        (a, b) => '${a['client_name']}'.compareTo('${b['client_name']}'),
      );
    }
    return result;
  }

  Map<String, dynamic>? _related(
    List<Map<String, dynamic>> records,
    dynamic id,
  ) => records
      .where((record) => record['id']?.toString() == id?.toString())
      .firstOrNull;

  Map<String, dynamic>? _clientFor(Map<String, dynamic> quote) =>
      _related(_clients, quote['client_id']);
  Map<String, dynamic>? _feeFor(Map<String, dynamic> quote) =>
      _related(_fees, quote['marketplace_fee_id']);
  Map<String, dynamic>? _companyFor(Map<String, dynamic> quote) =>
      _related(_companies, quote['company_id']) ?? _companies.firstOrNull;

  String _quoteName(Map<String, dynamic> quote) =>
      quoteDisplayName(quote, client: _clientFor(quote));

  Future<void> _open([Map<String, dynamic>? item]) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _QuoteWizard(
        api: widget.api,
        clients: _clients,
        vendors: _vendors,
        products: _products,
        fees: _fees,
        initial: item,
      ),
    );
    if (values == null || !mounted) return;
    try {
      if (item == null) {
        await widget.api.createEntity('Quote', values);
      } else {
        await widget.api.updateEntity('Quote', item['id'].toString(), values);
      }
      if (mounted) showSuccess(context, 'Orçamento salvo com sucesso.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Excluir orçamento?'),
        content: const Text('Esta ação não pode ser desfeita.'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: destructiveFilledButtonStyle(context),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.deleteEntity('Quote', item['id'].toString());
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _action(String value, Map<String, dynamic> item) async {
    if (value == 'view') {
      _view(item);
      return;
    }
    if (value == 'share') {
      await _share(item);
      return;
    }
    if (value == 'pdf') {
      await _generatePdf(item);
      return;
    }
    if (value == 'edit') {
      await _open(item);
      return;
    }
    await _delete(item);
  }

  void _view(Map<String, dynamic> item) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    showDialog<void>(
      context: context,
      builder: (_) => LegacyModalShell(
        title: 'Visualizar ${_quoteName(item)}',
        maxWidth: 860,
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
          const Spacer(),
          FilledButton.icon(
            onPressed: () => _generatePdf(item),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: Text(compact ? 'PDF' : 'Exportar PDF'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => _share(item),
            icon: const Icon(Icons.chat_outlined, size: 18),
            label: const Text('WhatsApp'),
          ),
        ],
        child: _QuotePreview(
          quote: item,
          client: _clientFor(item),
          company: _companyFor(item),
          marketplaceFee: _feeFor(item),
        ),
      ),
    );
  }

  Future<void> _generatePdf(Map<String, dynamic> item) async {
    final action = await showDialog<_QuotePdfAction>(
      context: context,
      builder: (_) => const _QuotePdfActionDialog(),
    );
    if (action == null || !mounted) return;
    final client = _clientFor(item);
    final company = _companyFor(item);
    final marketplaceFee = _feeFor(item);
    try {
      switch (action) {
        case _QuotePdfAction.open:
          final bytes = await QuotePdfService.build(
            quote: item,
            client: client,
            company: company,
            marketplaceFee: marketplaceFee,
          );
          if (!mounted) return;
          await showDialog<void>(
            context: context,
            builder: (_) => _QuotePdfPreviewDialog(
              bytes: bytes,
              fileName: quotePdfFileName(item, client: client),
            ),
          );
          break;
        case _QuotePdfAction.download:
          final saved = await QuotePdfService.save(
            quote: item,
            client: client,
            company: company,
            marketplaceFee: marketplaceFee,
          );
          if (saved && mounted) {
            showSuccess(context, 'PDF salvo com sucesso.');
          }
          break;
        case _QuotePdfAction.print:
          await QuotePdfService.print(
            quote: item,
            client: client,
            company: company,
            marketplaceFee: marketplaceFee,
          );
          break;
      }
    } catch (error) {
      if (mounted) showError(context, 'Não foi possível gerar o PDF: $error');
    }
  }

  Future<void> _share(Map<String, dynamic> item) async {
    final client = _clientFor(item);
    final message = buildWhatsAppQuoteMessage(
      quote: item,
      client: client,
      company: _companyFor(item),
      marketplaceFee: _feeFor(item),
    );
    final phone = whatsAppPhoneForClient(client);
    final uri = Uri.parse(
      'https://wa.me/${phone.isEmpty ? '' : phone}?text=${Uri.encodeQueryComponent(message)}',
    );
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      showError(context, 'Não foi possível abrir o WhatsApp.');
    }
  }

  List<PopupMenuEntry<String>> _quoteMenu() => const [
    PopupMenuItem(
      value: 'view',
      child: Row(
        children: [
          Icon(Icons.visibility_outlined, size: 18),
          SizedBox(width: 10),
          Text('Visualizar'),
        ],
      ),
    ),
    PopupMenuItem(
      value: 'pdf',
      child: Row(
        children: [
          Icon(Icons.picture_as_pdf_outlined, size: 18),
          SizedBox(width: 10),
          Text('Exportar PDF'),
        ],
      ),
    ),
    PopupMenuItem(
      value: 'share',
      child: Row(
        children: [
          Icon(Icons.chat_outlined, size: 18),
          SizedBox(width: 10),
          Text('WhatsApp'),
        ],
      ),
    ),
    EditRecordMenuItem(),
    DeleteRecordMenuItem(),
  ];

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return LayoutBuilder(
      builder: (context, constraints) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.all(constraints.maxWidth < 600 ? 16 : 24),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ResponsivePageHeader(
                      icon: Icons.request_quote_outlined,
                      title: 'Orçamentos',
                      description:
                          'Gerencie seus orçamentos e converta-os em ordens de produção.',
                      actions: [
                        FilledButton.icon(
                          onPressed: () => _open(),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Novo Orçamento'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _filters(visible.length, constraints.maxWidth),
                    const SizedBox(height: 12),
                    if (_loading)
                      const SizedBox(
                        height: 300,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (visible.isEmpty)
                      _empty()
                    else
                      _table(visible, constraints.maxWidth >= 760),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filters(int count, double availableWidth) {
    final controls = Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        SizedBox(
          width: 280,
          child: AppSearchField(
            controller: _search,
            hintText: 'Buscar orçamentos...',
          ),
        ),
        SizedBox(
          width: 190,
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _status,
            items: const [
              DropdownMenuItem(value: '', child: Text('Todos os status')),
              DropdownMenuItem(value: 'draft', child: Text('Rascunho')),
              DropdownMenuItem(value: 'sent', child: Text('Enviado')),
              DropdownMenuItem(value: 'approved', child: Text('Aprovado')),
              DropdownMenuItem(value: 'rejected', child: Text('Rejeitado')),
              DropdownMenuItem(
                value: 'converted',
                child: Text('Convertido em OP'),
              ),
            ],
            onChanged: (value) => setState(() => _status = value ?? ''),
          ),
        ),
        SizedBox(
          width: 175,
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _sort,
            items: const [
              DropdownMenuItem(value: 'recent', child: Text('Mais recentes')),
              DropdownMenuItem(value: 'value', child: Text('Maior valor')),
              DropdownMenuItem(value: 'client', child: Text('Cliente')),
            ],
            onChanged: (value) => setState(() => _sort = value ?? 'recent'),
          ),
        ),
      ],
    );
    final counter = Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Text(
        '$count orçamento(s)',
        style: TextStyle(
          fontSize: 12,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
    if (availableWidth < 980) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [controls, const SizedBox(height: 2), counter],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: controls),
        counter,
      ],
    );
  }

  Widget _empty() => SizedBox(
    height: 300,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.request_quote_outlined, size: 38),
          const SizedBox(height: 10),
          const Text('Nenhum orçamento encontrado'),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _open(),
            icon: const Icon(Icons.add),
            label: const Text('Novo Orçamento'),
          ),
        ],
      ),
    ),
  );

  Widget _table(List<Map<String, dynamic>> items, bool wide) {
    if (!wide) {
      return Column(
        children: items.map((item) {
          final itemCount = (item['items'] as List?)?.length ?? 0;
          final clientName = item['client_name']?.toString().trim();
          final deliveryDate = item['delivery_date']?.toString() ?? '';
          final payment = switch (item['payment_method']?.toString()) {
            'cash' => 'Dinheiro',
            'card' => 'Cartão',
            'transfer' => 'Transferência',
            'boleto' => 'Boleto',
            _ => 'PIX',
          };
          final theme = Theme.of(context);

          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _view(item),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _quoteName(item),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (clientName?.isNotEmpty == true) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    clientName!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: PopupMenuButton<String>(
                              padding: EdgeInsets.zero,
                              tooltip: 'Ações do orçamento',
                              onSelected: (value) => _action(value, item),
                              itemBuilder: (_) => _quoteMenu(),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _StatusChip(item['status']?.toString() ?? 'draft'),
                          _QuoteListInfo(
                            icon: Icons.calendar_today_outlined,
                            label: formatDate(item['quote_date']),
                          ),
                          _QuoteListInfo(
                            icon: Icons.inventory_2_outlined,
                            label:
                                '$itemCount ${itemCount == 1 ? 'item' : 'itens'}',
                          ),
                          if (deliveryDate.isNotEmpty)
                            _QuoteListInfo(
                              icon: Icons.local_shipping_outlined,
                              label: 'Entrega ${formatDate(deliveryDate)}',
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              payment == 'Cartão'
                                  ? Icons.credit_card_outlined
                                  : Icons.payments_outlined,
                              size: 18,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                payment,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'TOTAL',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  formatMoney(
                                    asDouble(
                                      item['final_total'] ?? item['total'],
                                    ),
                                  ),
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: const [
            DataColumn(label: Text('ORÇAMENTO')),
            DataColumn(label: Text('CLIENTE')),
            DataColumn(label: Text('DATA')),
            DataColumn(label: Text('PRODUTOS')),
            DataColumn(label: Text('STATUS')),
            DataColumn(label: Text('VALOR')),
            DataColumn(label: Text('LINKS')),
            DataColumn(label: Text('')),
          ],
          rows: items
              .map(
                (item) => DataRow(
                  cells: [
                    DataCell(Text(_quoteName(item)), onTap: () => _view(item)),
                    DataCell(Text(item['client_name']?.toString() ?? '-')),
                    DataCell(Text(formatDate(item['quote_date']))),
                    DataCell(
                      Text(
                        '${(item['items'] as List?)?.length ?? 0} ${(item['items'] as List?)?.length == 1 ? 'produto' : 'produtos'}',
                      ),
                    ),
                    DataCell(
                      _StatusChip(item['status']?.toString() ?? 'draft'),
                    ),
                    DataCell(
                      Text(formatMoney(item['final_total'] ?? item['total'])),
                    ),
                    DataCell(
                      Text(
                        (item['production_order_id']?.toString() ?? '').isEmpty
                            ? '—'
                            : 'OP',
                      ),
                    ),
                    DataCell(
                      PopupMenuButton<String>(
                        onSelected: (value) => _action(value, item),
                        itemBuilder: (_) => _quoteMenu(),
                      ),
                    ),
                  ],
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

enum _QuotePdfAction { open, download, print }

class _QuotePdfActionDialog extends StatelessWidget {
  const _QuotePdfActionDialog();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('O que deseja fazer com o PDF?'),
    contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _option(
          context,
          action: _QuotePdfAction.open,
          icon: Icons.visibility_outlined,
          title: 'Abrir',
          subtitle: 'Visualizar o orçamento antes de continuar',
        ),
        _option(
          context,
          action: _QuotePdfAction.download,
          icon: Icons.download_outlined,
          title: 'Baixar',
          subtitle: 'Escolher onde salvar o arquivo PDF',
        ),
        _option(
          context,
          action: _QuotePdfAction.print,
          icon: Icons.print_outlined,
          title: 'Imprimir',
          subtitle: 'Abrir as opções de impressão do aparelho',
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
    ],
  );

  Widget _option(
    BuildContext context, {
    required _QuotePdfAction action,
    required IconData icon,
    required String title,
    required String subtitle,
  }) => ListTile(
    leading: CircleAvatar(child: Icon(icon)),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.pop(context, action),
  );
}

class _QuotePdfPreviewDialog extends StatelessWidget {
  const _QuotePdfPreviewDialog({required this.bytes, required this.fileName});

  final Uint8List bytes;
  final String fileName;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: size.width.clamp(320, 980),
        height: size.height.clamp(420, 900),
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: Text(
                fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: IconButton(
                tooltip: 'Fechar',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: PdfPreview(
                build: (_) async => bytes,
                pdfFileName: fileName,
                canChangeOrientation: false,
                canChangePageFormat: false,
                canDebug: false,
                allowPrinting: false,
                allowSharing: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuotePreview extends StatelessWidget {
  const _QuotePreview({
    required this.quote,
    required this.client,
    required this.company,
    required this.marketplaceFee,
  });

  final Map<String, dynamic> quote;
  final Map<String, dynamic>? client;
  final Map<String, dynamic>? company;
  final Map<String, dynamic>? marketplaceFee;

  List<Map<String, dynamic>> get _items => quote['items'] is List
      ? (quote['items'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList()
      : const [];

  double get _subtotal => asDouble(quote['subtotal']) > 0
      ? asDouble(quote['subtotal'])
      : _items.fold<double>(
          0,
          (sum, item) =>
              sum + asDouble(item['quantity']) * asDouble(item['unit_price']),
        );

  double get _total => asDouble(quote['final_total'] ?? quote['total']);
  double get _base => asDouble(quote['subtotal']) > 0
      ? asDouble(quote['subtotal']) +
            (asDouble(quote['marketplace_fee_value']) > 0
                ? asDouble(quote['marketplace_fee_value'])
                : asDouble(quote['subtotal']) *
                          asDouble(marketplaceFee?['percentage']) /
                          100 +
                      asDouble(marketplaceFee?['fixed_value']))
      : _subtotal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Image.asset('assets/brand_logo.png', width: 66, height: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  company?['name']?.toString() ?? 'Gabiru Artes 3D',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  'ORÇAMENTO',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                Text(
                  quote['code']?.toString() ?? '-',
                  style: TextStyle(color: muted),
                ),
                Text(
                  formatDate(quote['quote_date']),
                  style: TextStyle(color: muted),
                ),
              ],
            ),
          ],
        ),
        const Divider(height: 34),
        const _PreviewSectionTitle('CLIENTE'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                quote['client_name']?.toString() ??
                    client?['name']?.toString() ??
                    '-',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Telefone: ${client?['phone'] ?? client?['whatsapp'] ?? '-'}',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              Text(
                'Vendedor: ${quote['vendor_name']?.toString().trim().isNotEmpty == true ? quote['vendor_name'] : '-'}',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              if ((client?['email']?.toString() ?? '').isNotEmpty)
                Text(
                  'E-mail: ${client!['email']}',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              if ((quote['delivery_date']?.toString() ?? '').isNotEmpty)
                Text(
                  'Previsão de entrega: ${formatDate(quote['delivery_date'])}',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              if ((quote['valid_until']?.toString() ?? '').isNotEmpty)
                Text(
                  'Válido até: ${formatDate(quote['valid_until'])}',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _PreviewSectionTitle('PRODUTOS'),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(10),
          ),
          clipBehavior: Clip.antiAlias,
          child: Table(
            columnWidths: const {
              0: FlexColumnWidth(2.6),
              1: FlexColumnWidth(.65),
              2: FlexColumnWidth(1.1),
              3: FlexColumnWidth(1.1),
            },
            children: [
              _productRow(context, const [
                'Produto',
                'Qtd.',
                'Valor unitário',
                'Subtotal',
              ], header: true),
              ..._items.map(
                (item) => _productRow(context, [
                  item['product_name']?.toString() ?? 'Produto',
                  '${item['quantity'] ?? 0}',
                  formatMoney(item['unit_price']),
                  formatMoney(
                    asDouble(item['quantity']) * asDouble(item['unit_price']),
                  ),
                ]),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            width: 280,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: theme.colorScheme.outlineVariant),
            ),
            child: _summaryRow('Subtotal', _subtotal),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: const BoxDecoration(
            border: Border.symmetric(
              horizontal: BorderSide(color: Color(0xFFC96A1B), width: 1.5),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'TOTAL',
                style: TextStyle(
                  color: Color(0xFFC96A1B),
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                formatMoney(_total),
                style: const TextStyle(
                  color: Color(0xFFC96A1B),
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _PreviewSectionTitle('FORMA DE PAGAMENTO SELECIONADA'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          color: theme.colorScheme.surfaceContainerLowest,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _paymentLabel(quote['payment_method']),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Expanded(
                child: Text(
                  quote['payment_method'] == 'card'
                      ? '${quote['selected_installments'] ?? quote['installments'] ?? 1}x'
                      : 'À vista',
                  textAlign: TextAlign.center,
                ),
              ),
              Expanded(
                child: Text(
                  formatMoney(_total),
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const _PreviewSectionTitle('OPÇÕES DE PAGAMENTO NO CARTÃO'),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final tables = [
              _InstallmentPreview(start: 1, total: _base),
              _InstallmentPreview(start: 7, total: _base),
            ];
            return constraints.maxWidth < 560
                ? Column(
                    children: [
                      tables[0],
                      const SizedBox(height: 10),
                      tables[1],
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: tables[0]),
                      const SizedBox(width: 14),
                      Expanded(child: tables[1]),
                    ],
                  );
          },
        ),
        if ((quote['payment_terms']?.toString() ?? '').isNotEmpty ||
            (quote['notes']?.toString() ?? '').isNotEmpty) ...[
          const SizedBox(height: 22),
          const _PreviewSectionTitle('CONDIÇÕES E OBSERVAÇÕES'),
          const SizedBox(height: 8),
          Text(
            [
              quote['payment_terms']?.toString() ?? '',
              quote['notes']?.toString() ?? '',
            ].where((value) => value.trim().isNotEmpty).join('\n'),
          ),
        ],
      ],
    );
  }

  TableRow _productRow(
    BuildContext context,
    List<String> values, {
    bool header = false,
  }) => TableRow(
    decoration: BoxDecoration(
      color: header
          ? Theme.of(context).colorScheme.surfaceContainerLowest
          : null,
      border: Border(
        bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    children: values
        .asMap()
        .entries
        .map(
          (entry) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Text(
              entry.value,
              textAlign: entry.key < 2 ? TextAlign.left : TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                fontWeight: header ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
        )
        .toList(),
  );

  Widget _summaryRow(String label, double value) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(label),
      Text(
        formatMoney(value),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ],
  );

  static String _paymentLabel(dynamic value) => switch (value?.toString()) {
    'cash' => 'Dinheiro',
    'card' => 'Cartão de crédito',
    'transfer' => 'Transferência',
    'boleto' => 'Boleto',
    _ => 'PIX',
  };
}

class _PreviewSectionTitle extends StatelessWidget {
  const _PreviewSectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: .4,
    ),
  );
}

class _InstallmentPreview extends StatelessWidget {
  const _InstallmentPreview({required this.start, required this.total});
  final int start;
  final double total;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(8),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: List.generate(6, (index) {
        final count = start + index;
        final rate = cardInstallmentRate(count);
        final finalValue = cardInstallmentTotal(total, count);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          color: index.isEven
              ? Theme.of(context).colorScheme.surfaceContainerLowest
              : null,
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Text(
                  '${count}x',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(
                width: 54,
                child: Text(
                  '+${rate.toStringAsFixed(2)}%',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              Expanded(
                child: Text(
                  '${formatMoney(finalValue / count)} / parcela',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        );
      }),
    ),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.value);
  final String value;
  @override
  Widget build(BuildContext context) {
    final labels = {
      'draft': 'Rascunho',
      'sent': 'Enviado',
      'approved': 'Aprovado',
      'rejected': 'Rejeitado',
      'converted': 'Convertido em OP',
    };
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 32),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        labels[value] ?? value,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: theme.colorScheme.onPrimaryContainer,
        ),
      ),
    );
  }
}

class _QuoteListInfo extends StatelessWidget {
  const _QuoteListInfo({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 32),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuoteWizard extends StatefulWidget {
  const _QuoteWizard({
    required this.api,
    required this.clients,
    required this.vendors,
    required this.products,
    required this.fees,
    this.initial,
  });
  final ApiClient api;
  final List<Map<String, dynamic>> clients, vendors, products, fees;
  final Map<String, dynamic>? initial;
  @override
  State<_QuoteWizard> createState() => _QuoteWizardState();
}

class _QuoteWizardState extends State<_QuoteWizard> {
  static const _steps = ['Cliente', 'Produtos', 'Valores', 'Resumo'];
  static const _fixedPaymentTerms =
      '50% NA ENTRADA E 50% NA ENTREGA DO PEDIDO.';
  int _step = 0;
  String _clientId = '', _vendorName = '', _feeId = '', _payment = 'pix';
  final _quoteDate = TextEditingController(),
      _deliveryDate = TextEditingController(),
      _validUntil = TextEditingController(),
      _notes = TextEditingController(),
      _paymentTerms = TextEditingController(),
      _pixDiscount = TextEditingController(text: '0'),
      _cashDiscount = TextEditingController(text: '0');
  int _installments = 1;
  String _productId = '';
  late List<Map<String, dynamic>> _items;

  @override
  void initState() {
    super.initState();
    final item = widget.initial ?? const <String, dynamic>{};
    final today = DateTime.now().toIso8601String().substring(0, 10);
    _clientId = item['client_id']?.toString() ?? '';
    _vendorName = item['vendor_name']?.toString() ?? '';
    _feeId = item['marketplace_fee_id']?.toString() ?? '';
    _payment = item['payment_method']?.toString() ?? 'pix';
    _quoteDate.text = item['quote_date']?.toString() ?? today;
    _deliveryDate.text = item['delivery_date']?.toString() ?? '';
    _validUntil.text = formatDateInput(item['valid_until']);
    _notes.text = item['notes']?.toString() ?? '';
    _paymentTerms.text = _fixedPaymentTerms;
    _pixDiscount.text = item['pix_discount']?.toString() ?? '0';
    _cashDiscount.text = item['cash_discount']?.toString() ?? '0';
    _installments = asDouble(
      item['selected_installments'],
    ).toInt().clamp(1, 24);
    _items = item['items'] is List
        ? (item['items'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : [];
    for (final c in [_pixDiscount, _cashDiscount]) {
      c.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [
      _quoteDate,
      _deliveryDate,
      _validUntil,
      _notes,
      _paymentTerms,
      _pixDiscount,
      _cashDiscount,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic>? _find(List<Map<String, dynamic>> list, String id) =>
      list.where((e) => e['id']?.toString() == id).firstOrNull;
  Map<String, dynamic>? get _client => _find(widget.clients, _clientId);
  Map<String, dynamic>? get _fee => _find(widget.fees, _feeId);
  double get _subtotal => _items.fold(
    0,
    (sum, item) =>
        sum + asDouble(item['quantity']) * asDouble(item['unit_price']),
  );
  double get _feeValue {
    final fee = _fee;
    if (fee == null) return 0;
    return _subtotal * asDouble(fee['percentage']) / 100 +
        asDouble(fee['fixed_value']);
  }

  double get _base => _subtotal + _feeValue;
  double get _discount => _payment == 'pix'
      ? _base * asDouble(_pixDiscount.text) / 100
      : _payment == 'cash'
      ? _base * asDouble(_cashDiscount.text) / 100
      : 0;
  double get _total => _payment == 'card'
      ? cardInstallmentTotal(_base, _installments)
      : _base - _discount;
  double get _cardInterest => _payment == 'card' ? _total - _base : 0;

  void _addProduct() {
    final product = _find(widget.products, _productId);
    if (product == null) return;
    setState(() {
      final existing = _items.indexWhere(
        (e) => e['product_id'] == product['id'],
      );
      if (existing >= 0) {
        _items[existing]['quantity'] =
            asDouble(_items[existing]['quantity']) + 1;
      } else {
        final catalogLine = productCatalogSaleLine(product);
        _items.add({...catalogLine, 'quantity': 1});
      }
      _productId = '';
    });
  }

  void _save() {
    if (_client == null || _items.isEmpty) {
      setState(() => _step = _client == null ? 0 : 1);
      return;
    }
    Navigator.pop(context, {
      'code':
          widget.initial?['code'] ??
          'ORC-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
      'client_id': _clientId,
      'client_name': _client?['name'] ?? '',
      'vendor_name': _vendorName,
      'quote_date': _quoteDate.text,
      'delivery_date': _deliveryDate.text,
      'items': _items
          .map(
            (item) => {
              ...item,
              'total':
                  asDouble(item['quantity']) * asDouble(item['unit_price']),
            },
          )
          .toList(),
      'subtotal': _subtotal,
      'marketplace_fee_value': _feeValue,
      'total': _total,
      'final_total': _total,
      'status': widget.initial?['status'] ?? 'draft',
      'payment_method': _payment,
      'selected_installments': _installments,
      'installments': _installments,
      'pix_discount': asDouble(_pixDiscount.text),
      'cash_discount': asDouble(_cashDiscount.text),
      'card_interest_rate': _payment == 'card'
          ? cardInstallmentRate(_installments)
          : 0,
      'card_interest_value': _cardInterest,
      'payment_terms': _fixedPaymentTerms,
      'marketplace_fee_id': _feeId,
      'marketplace_fee_name': marketplaceFeeLabel(_fee),
      'valid_until': isoDate(_validUntil.text),
      'notes': _notes.text.trim(),
    });
  }

  Future<void> _pick(TextEditingController controller) async {
    final d = await showDatePicker(
      context: context,
      initialDate: parseDate(controller.text) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) controller.text = formatDateInput(d);
  }

  Future<void> _quickClient() async {
    final values = await EntityFormDialog.show(context, EntityCatalog.clients);
    if (values == null || !mounted) return;
    try {
      final created = await widget.api.createEntity('Client', values);
      if (!mounted) return;
      setState(() {
        widget.clients.add(created);
        _clientId = created['id']?.toString() ?? '';
      });
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _quickVendor() async {
    final values = await EntityFormDialog.show(context, EntityCatalog.vendors);
    if (values == null || !mounted) return;
    try {
      final created = await widget.api.createEntity('Vendor', values);
      if (!mounted) return;
      setState(() {
        widget.vendors.add(created);
        _vendorName = created['name']?.toString() ?? '';
      });
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null ? 'Novo Orçamento' : 'Editar Orçamento',
    maxWidth: 650,
    onSubmit: _save,
    onNext: () {
      if (_step == 0 && _client == null) return;
      if (_step == 1 && _items.isEmpty) return;
      if (_step < 3) {
        setState(() => _step++);
      } else {
        _save();
      }
    },
    onPrevious: _step > 0 ? () => setState(() => _step--) : null,
    actions: [
      if (_step > 0)
        OutlinedButton(
          onPressed: () => setState(() => _step--),
          child: const Text('Voltar'),
        ),
      const Spacer(),
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      const SizedBox(width: 8),
      if (_step < 3)
        FilledButton(
          onPressed: () {
            if (_step == 0 && _client == null) return;
            if (_step == 1 && _items.isEmpty) return;
            setState(() => _step++);
          },
          child: const Text('Próximo'),
        )
      else
        FilledButton(
          onPressed: _save,
          child: Text(widget.initial == null ? 'Criar Orçamento' : 'Salvar'),
        ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LegacyStepIndicator(
          labels: _steps,
          current: _step,
          onSelected: (value) => setState(() => _step = value),
        ),
        const SizedBox(height: 25),
        switch (_step) {
          0 => _clientStep(),
          1 => _productStep(),
          2 => _valuesStep(),
          _ => _summaryStep(),
        },
      ],
    ),
  );

  Widget _clientStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FormSection(
        title: 'Dados do Cliente',
        description: 'Selecione o cliente para o orçamento',
        child: AppSearchAutocomplete<Map<String, dynamic>>(
          options: widget.clients,
          initialValue: TextEditingValue(
            text: _find(widget.clients, _clientId)?['name']?.toString() ?? '',
          ),
          displayStringForOption: (client) =>
              client['name']?.toString() ?? 'Cliente',
          searchTextForOption: (client) =>
              '${client['name'] ?? ''} ${formatPhone(client['phone'] ?? client['whatsapp'])} ${client['email'] ?? ''}',
          onSelected: (client) =>
              setState(() => _clientId = client['id']?.toString() ?? ''),
          onCleared: () => setState(() => _clientId = ''),
          hintText: 'Buscar cliente por nome, telefone ou e-mail...',
        ),
      ),
      TextButton.icon(
        onPressed: _quickClient,
        icon: const Icon(Icons.add, size: 15),
        label: const Text('Cadastrar novo cliente'),
      ),
      const SizedBox(height: 14),
      FormSection(
        title: 'Vendedor (opcional)',
        description: 'Selecione o vendedor responsável por este orçamento',
        child: AppSearchAutocomplete<Map<String, dynamic>>(
          options: widget.vendors,
          initialValue: TextEditingValue(text: _vendorName),
          displayStringForOption: (vendor) =>
              vendor['name']?.toString() ?? 'Vendedor',
          searchTextForOption: (vendor) =>
              '${vendor['name'] ?? ''} ${formatPhone(vendor['phone'])} ${vendor['email'] ?? ''}',
          onSelected: (vendor) =>
              setState(() => _vendorName = vendor['name']?.toString() ?? ''),
          onCleared: () => setState(() => _vendorName = ''),
          hintText: 'Buscar vendedor...',
        ),
      ),
      TextButton.icon(
        onPressed: _quickVendor,
        icon: const Icon(Icons.add, size: 15),
        label: const Text('Cadastrar novo vendedor'),
      ),
      const SizedBox(height: 18),
      FormSection(
        title: 'Datas',
        child: Column(
          children: [
            LabeledField(
              label: 'Data do orçamento',
              child: TextField(
                controller: _quoteDate,
                readOnly: true,
                onTap: () => _pick(_quoteDate),
                decoration: const InputDecoration(
                  suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                ),
              ),
            ),
            const SizedBox(height: 12),
            LabeledField(
              label: 'Data prevista de entrega (opcional)',
              child: TextField(
                controller: _deliveryDate,
                readOnly: true,
                onTap: () => _pick(_deliveryDate),
                decoration: const InputDecoration(
                  suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _productStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Produtos do Orçamento',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
      const Text(
        'Selecione os produtos e ajuste quantidades e preços',
        style: TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 12),
      AppSearchAutocomplete<Map<String, dynamic>>(
        key: ValueKey('quote-product-$_productId'),
        options: widget.products,
        displayStringForOption: productCatalogLabel,
        searchTextForOption: (product) =>
            '${product['name'] ?? ''} ${product['sku'] ?? ''} ${formatMoney(asDouble(product['suggested_price']))}',
        onSelected: (product) {
          setState(() => _productId = product['id']?.toString() ?? '');
          _addProduct();
        },
        onCleared: () => setState(() => _productId = ''),
        hintText: 'Buscar e adicionar produto ou kit por nome ou SKU...',
      ),
      const SizedBox(height: 14),
      if (_items.isEmpty)
        const Padding(
          padding: EdgeInsets.all(35),
          child: Center(child: Text('Nenhum produto adicionado.')),
        ),
      ..._items.indexed.map((entry) {
        final item = entry.$2;
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Text(item['product_name']?.toString() ?? 'Produto'),
                  ),
                  SizedBox(
                    width: 70,
                    child: TextFormField(
                      initialValue: '${item['quantity']}',
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Qtd'),
                      onChanged: (value) =>
                          setState(() => item['quantity'] = asDouble(value)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 110,
                    child: TextFormField(
                      initialValue: '${item['unit_price']}',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Preço'),
                      onChanged: (value) =>
                          setState(() => item['unit_price'] = asDouble(value)),
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _items.removeAt(entry.$1)),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
      Align(
        alignment: Alignment.centerRight,
        child: Text(
          'Subtotal: ${formatMoney(_subtotal)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
    ],
  );

  Widget _valuesStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabeledField(
        label: 'Validade do orçamento',
        child: TextField(
          controller: _validUntil,
          readOnly: true,
          onTap: () => _pick(_validUntil),
          decoration: const InputDecoration(
            suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
          ),
        ),
      ),
      const SizedBox(height: 14),
      LabeledField(
        label: 'Taxa Marketplace',
        child: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _feeId,
          items: [
            const DropdownMenuItem(value: '', child: Text('Sem marketplace')),
            ...widget.fees.map(
              (f) => DropdownMenuItem(
                value: f['id']?.toString() ?? '',
                child: Text(f['name']?.toString() ?? 'Marketplace'),
              ),
            ),
          ],
          onChanged: (value) => setState(() => _feeId = value ?? ''),
        ),
      ),
      const SizedBox(height: 14),
      _totals(),
      const SizedBox(height: 18),
      FormSection(
        title: 'Forma de pagamento',
        child: DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _payment,
          items: const [
            DropdownMenuItem(value: 'pix', child: Text('PIX')),
            DropdownMenuItem(value: 'cash', child: Text('Dinheiro')),
            DropdownMenuItem(value: 'card', child: Text('Cartão')),
            DropdownMenuItem(
              value: 'bank_transfer',
              child: Text('Transferência'),
            ),
          ],
          onChanged: (value) => setState(() => _payment = value ?? 'pix'),
        ),
      ),
      if (_payment == 'pix') ...[
        const SizedBox(height: 12),
        LabeledField(
          label: 'Desconto PIX (%)',
          child: TextField(
            controller: _pixDiscount,
            keyboardType: TextInputType.number,
          ),
        ),
      ],
      if (_payment == 'cash') ...[
        const SizedBox(height: 12),
        LabeledField(
          label: 'Desconto Dinheiro (%)',
          child: TextField(
            controller: _cashDiscount,
            keyboardType: TextInputType.number,
          ),
        ),
      ],
      if (_payment == 'card') ...[
        const SizedBox(height: 12),
        LabeledField(
          label: 'Parcelas',
          child: DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _installments,
            items: List.generate(
              12,
              (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}x')),
            ),
            onChanged: (value) => setState(() => _installments = value ?? 1),
          ),
        ),
      ],
      const SizedBox(height: 14),
      const FormSection(
        title: 'Condição de pagamento',
        child: Text('50% NA ENTRADA E 50% NA ENTREGA DO PEDIDO.'),
      ),
      const SizedBox(height: 14),
      LabeledField(
        label: 'Observações (opcional)',
        child: TextField(
          controller: _notes,
          maxLines: 3,
          inputFormatters: const [UpperCaseTextFormatter()],
          decoration: const InputDecoration(
            hintText: 'Digite observações para o orçamento...',
          ),
        ),
      ),
    ],
  );

  Widget _summaryStep() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text(
        'Resumo do Orçamento',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
      const Text(
        'Revise as informações antes de criar o orçamento',
        style: TextStyle(fontSize: 12),
      ),
      const SizedBox(height: 16),
      _box('👤  Cliente', [
        _client?['name']?.toString() ?? '-',
        _vendorName.isEmpty ? 'Sem vendedor' : _vendorName,
      ]),
      const SizedBox(height: 10),
      _box('📅  Datas', [
        _quoteDate.text,
        _deliveryDate.text.isEmpty
            ? 'Entrega não definida'
            : _deliveryDate.text,
      ]),
      const SizedBox(height: 10),
      _box(
        '📦  Produtos (${_items.length})',
        _items
            .map(
              (i) =>
                  '${i['quantity']}x ${i['product_name']} — ${formatMoney(asDouble(i['quantity']) * asDouble(i['unit_price']))}',
            )
            .toList(),
      ),
      const SizedBox(height: 10),
      _totals(),
    ],
  );

  Widget _totals() => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          _line('Subtotal', _subtotal),
          if (_feeValue > 0) _line('Taxa marketplace', _feeValue),
          if (_discount > 0) _line('Desconto', -_discount),
          if (_cardInterest > 0) _line('Juros do cartão', _cardInterest),
          const Divider(),
          _line('Total final', _total, bold: true),
        ],
      ),
    ),
  );
  Widget _line(String label, double value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
          ),
        ),
        Text(
          formatMoney(value),
          style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
        ),
      ],
    ),
  );
  Widget _box(String title, List<String> lines) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          ...lines.map(
            (line) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(line),
            ),
          ),
        ],
      ),
    ),
  );
}
