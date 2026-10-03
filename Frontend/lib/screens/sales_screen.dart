import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/calculations.dart';
import '../core/formatters.dart';
import '../core/product_kits.dart';
import '../core/sale_financials.dart';
import '../core/sales_chart_data.dart';
import '../widgets/app_search_field.dart';
import '../widgets/data_bar_chart.dart';
import '../widgets/feedback.dart';
import '../widgets/legacy_form.dart';
import '../widgets/metric_card.dart';
import '../widgets/record_action_menu.dart';
import '../widgets/responsive_page_header.dart';

class SalesScreen extends StatefulWidget {
  const SalesScreen({super.key, required this.api, this.onShowFinancial});

  final ApiClient api;
  final VoidCallback? onShowFinancial;

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _clients = [];
  bool _loading = true;
  bool _hasLoaded = false;
  late DateTime _referenceMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _referenceMonth = DateTime(now.year, now.month);
    _search.addListener(_refresh);
    _load();
  }

  @override
  void dispose() {
    _search.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final result = await Future.wait([
        widget.api.list('Order'),
        widget.api.list('Product'),
        widget.api.list('Client'),
        widget.api.list('ProductKit'),
      ]);
      if (mounted) {
        setState(() {
          _orders = result[0];
          _products = productCatalogWithKits(result[1], result[3]);
          _clients = result[2];
        });
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _hasLoaded = true;
        });
      }
    }
  }

  List<Map<String, dynamic>> get _visible {
    final query = _search.text.trim();
    return _orders.where((order) {
      final date = saleOrderDate(order);
      if (order['status'] != 'finished' ||
          date == null ||
          date.year != _referenceMonth.year ||
          date.month != _referenceMonth.month) {
        return false;
      }
      if (query.isEmpty) return true;
      final itemNames = saleItems(
        order,
      ).map((item) => item['product_name']).join(' ');
      return searchableTextMatches(
        '${order['client_name'] ?? ''} ${order['client_phone'] ?? ''} '
        '${order['order_number'] ?? ''} $itemNames',
        query,
      );
    }).toList();
  }

  void _changeReferenceMonth(int offset) => setState(() {
    _referenceMonth = DateTime(
      _referenceMonth.year,
      _referenceMonth.month + offset,
    );
  });

  Future<void> _register() => _openSale();

  Future<void> _edit(Map<String, dynamic> sale) => _openSale(initial: sale);

  Future<void> _openSale({Map<String, dynamic>? initial}) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _SaleDialog(products: _products, clients: _clients, initial: initial),
    );
    if (values == null || !mounted) return;
    try {
      if (initial == null) {
        await widget.api.createEntity('Order', values);
      } else {
        await widget.api.updateEntity(
          'Order',
          initial['id'].toString(),
          values,
        );
      }
      if (mounted) {
        showSuccess(
          context,
          initial == null
              ? 'Venda registrada com sucesso.'
              : 'Venda atualizada com sucesso.',
        );
      }
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> sale) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir venda?'),
        content: const Text(
          'A venda deixará de aparecer nos gráficos, indicadores e relatórios.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: destructiveFilledButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.deleteEntity('Order', sale['id'].toString());
      if (mounted) showSuccess(context, 'Venda excluída.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _visible;
    final totals = calculateSalesTotals(items);
    final top = _topProducts(items);
    final chartBuckets = buildMonthlySalesChartBuckets(items, _referenceMonth);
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
                      icon: Icons.shopping_cart_outlined,
                      title: 'Vendas',
                      description:
                          'Acompanhe suas vendas e o desempenho comercial.',
                      actions: [
                        FilledButton.icon(
                          onPressed: _register,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Registrar Venda'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 320,
                          child: AppSearchField(
                            controller: _search,
                            hintText: 'Buscar cliente, telefone ou produto...',
                          ),
                        ),
                        _monthNavigator(),
                      ],
                    ),
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (context, grid) {
                        final width = grid.maxWidth >= 900
                            ? (grid.maxWidth - 36) / 4
                            : (grid.maxWidth - 12) / 2;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: width,
                              child: MetricCard(
                                label: 'Receita',
                                value: formatMoney(totals.revenue),
                                icon: Icons.attach_money,
                                color: Colors.green,
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricCard(
                                label: 'Lucro',
                                value: formatMoney(totals.profit),
                                icon: Icons.trending_up,
                                color: Colors.blue,
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricCard(
                                label: 'Vendas',
                                value: '${totals.sales}',
                                icon: Icons.inventory_2_outlined,
                                color: Colors.purple,
                              ),
                            ),
                            SizedBox(
                              width: width,
                              child: MetricCard(
                                label: 'Ticket Médio',
                                value: formatMoney(totals.ticket),
                                icon: Icons.payments_outlined,
                                color: Colors.amber,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    if (_loading)
                      const SizedBox(
                        height: 300,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else ...[
                      LayoutBuilder(
                        builder: (context, chartConstraints) {
                          final charts = [
                            _salesEvolutionChart(chartBuckets),
                            _financialEvolutionChart(chartBuckets),
                          ];
                          return chartConstraints.maxWidth >= 800
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: charts[0]),
                                    const SizedBox(width: 14),
                                    Expanded(child: charts[1]),
                                  ],
                                )
                              : Column(
                                  children: [
                                    charts[0],
                                    const SizedBox(height: 14),
                                    charts[1],
                                  ],
                                );
                        },
                      ),
                      const SizedBox(height: 18),
                      _topProductsCard(top),
                      const SizedBox(height: 18),
                      _salesList(items),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Map<String, Map<String, dynamic>> _topProducts(
    List<Map<String, dynamic>> sales,
  ) {
    final groups = <String, Map<String, dynamic>>{};
    for (final sale in sales) {
      for (final item in saleItems(sale)) {
        final id = item['product_id']?.toString();
        final name = item['product_name']?.toString() ?? 'Sem nome';
        final key = id?.isNotEmpty == true ? id! : name;
        final quantity = asDouble(item['quantity']);
        final revenue =
            item.containsKey('total_price') && item['total_price'] != null
            ? asDouble(item['total_price'])
            : asDouble(item['unit_price']) * quantity;
        final row = groups.putIfAbsent(
          key,
          () => {'name': name, 'quantity': 0.0, 'revenue': 0.0},
        );
        row['quantity'] = asDouble(row['quantity']) + quantity;
        row['revenue'] = asDouble(row['revenue']) + revenue;
      }
    }
    return groups;
  }

  Widget _topProductsCard(Map<String, Map<String, dynamic>> groups) {
    final top = groups.values.toList()
      ..sort(
        (a, b) => asDouble(b['revenue']).compareTo(asDouble(a['revenue'])),
      );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Top Produtos Vendidos',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const Divider(height: 1),
          if (top.isEmpty)
            Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  const Icon(Icons.inventory_2_outlined, size: 34),
                  const SizedBox(height: 8),
                  Text(
                    _search.text.isEmpty
                        ? 'Nenhuma venda no período'
                        : 'Nenhuma venda encontrada',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _register,
                    child: const Text('Registrar Venda'),
                  ),
                ],
              ),
            )
          else
            ...top
                .take(10)
                .map(
                  (row) => ListTile(
                    title: Text(row['name'].toString()),
                    subtitle: Text(
                      '${asDouble(row['quantity']).toStringAsFixed(0)} unidade(s)',
                    ),
                    trailing: Text(
                      formatMoney(asDouble(row['revenue'])),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  Widget _salesList(List<Map<String, dynamic>> items) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Vendas de ${_salesMonthLabel(_referenceMonth)} (${items.length})',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const Divider(height: 1),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text(
              'Nenhuma venda encontrada.',
              textAlign: TextAlign.center,
            ),
          )
        else
          ...items.map((sale) {
            final financials = saleFinancials(sale);
            final lines = saleItems(sale);
            final products = lines
                .map((item) => item['product_name']?.toString() ?? 'Produto')
                .join(', ');
            return ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.shopping_bag_outlined, size: 18),
              ),
              title: Text(products.isEmpty ? 'Venda' : products),
              subtitle: Text(
                '${sale['client_name'] ?? 'Sem cliente'} · '
                '${financials.quantity.toStringAsFixed(0)} un. · '
                '${formatDate(saleOrderDate(sale))}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatMoney(financials.revenue),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Ações da venda',
                    itemBuilder: (_) => const [
                      EditRecordMenuItem(),
                      DeleteRecordMenuItem(),
                    ],
                    onSelected: (action) =>
                        action == 'edit' ? _edit(sale) : _delete(sale),
                  ),
                ],
              ),
            );
          }),
      ],
    ),
  );

  Widget _monthNavigator() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        onPressed: () => _changeReferenceMonth(-1),
        tooltip: 'Mês anterior',
        icon: const Icon(Icons.chevron_left),
      ),
      TextButton.icon(
        onPressed: () {
          final now = DateTime.now();
          setState(() => _referenceMonth = DateTime(now.year, now.month));
        },
        icon: const Icon(Icons.calendar_month_outlined, size: 18),
        label: Text(_salesMonthLabel(_referenceMonth)),
      ),
      IconButton(
        onPressed: () => _changeReferenceMonth(1),
        tooltip: 'Próximo mês',
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );

  Widget _salesEvolutionChart(List<SalesChartBucket> buckets) => _chartCard(
    title: 'Evolução de Vendas',
    subtitle: 'Quantidade de vendas concluídas por semana no mês',
    child: DataBarChart(
      labels: buckets.map((item) => item.label).toList(),
      series: [
        DataBarSeries(
          label: 'Vendas',
          values: buckets.map((item) => item.sales.toDouble()).toList(),
          color: Colors.blue,
        ),
      ],
      valueFormatter: (value) => value.toStringAsFixed(0),
      height: 180,
      emptyText: 'Nenhuma venda concluída no período',
    ),
  );

  Widget _financialEvolutionChart(List<SalesChartBucket> buckets) => _chartCard(
    title: 'Receita x Custo x Lucro',
    subtitle: 'Valores das vendas concluídas no mês selecionado',
    child: DataBarChart(
      labels: buckets.map((item) => item.label).toList(),
      series: [
        DataBarSeries(
          label: 'Receita',
          values: buckets.map((item) => item.revenue).toList(),
          color: Colors.green,
        ),
        DataBarSeries(
          label: 'Custo',
          values: buckets.map((item) => item.cost).toList(),
          color: Colors.orange,
        ),
        DataBarSeries(
          label: 'Lucro',
          values: buckets.map((item) => item.profit).toList(),
          color: Colors.blue,
          negativeColor: Colors.red,
        ),
      ],
      valueFormatter: formatMoney,
      height: 180,
      emptyText: 'Nenhum valor financeiro no período',
    ),
  );

  Widget _chartCard({
    required String title,
    required String subtitle,
    required Widget child,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    ),
  );
}

String _salesMonthLabel(DateTime month) {
  const months = [
    'Janeiro',
    'Fevereiro',
    'Março',
    'Abril',
    'Maio',
    'Junho',
    'Julho',
    'Agosto',
    'Setembro',
    'Outubro',
    'Novembro',
    'Dezembro',
  ];
  return '${months[month.month - 1]} de ${month.year}';
}

class _SaleDialog extends StatefulWidget {
  const _SaleDialog({
    required this.products,
    required this.clients,
    this.initial,
  });

  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> clients;
  final Map<String, dynamic>? initial;

  @override
  State<_SaleDialog> createState() => _SaleDialogState();
}

class _SaleDialogState extends State<_SaleDialog> {
  final _formKey = GlobalKey<FormState>();
  final _date = TextEditingController();
  final _creditDueDate = TextEditingController();
  final _discount = TextEditingController(text: '0');
  final _notes = TextEditingController();
  final _newQuantity = TextEditingController(text: '1');
  final _newPrice = TextEditingController();
  late List<Map<String, dynamic>> _items;
  Map<String, dynamic>? _pendingProduct;
  String _clientId = '';
  String _clientName = '';
  String _clientPhone = '';
  String _discountType = 'fixed';
  String _paymentMethod = 'pix';
  int _productSearchVersion = 0;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial ?? const <String, dynamic>{};
    _items = saleItems(initial).map((item) => _normalizeLine(item)).toList();
    _clientId = initial['client_id']?.toString() ?? '';
    _clientName = initial['client_name']?.toString() ?? '';
    _clientPhone = initial['client_phone']?.toString() ?? '';
    _discountType = initial['discount_type']?.toString() ?? 'fixed';
    _discount.text = initial['discount_value']?.toString() ?? '0';
    _paymentMethod = initial['payment_method']?.toString() ?? 'pix';
    _creditDueDate.text = formatDateInput(initial['credit_due_date']);
    _notes.text = initial['notes']?.toString() ?? '';
    final savedDate = saleOrderDate(initial) ?? DateTime.now();
    _date.text = formatDateInput(savedDate);
    if (_paymentMethod == 'fiado' && _creditDueDate.text.isEmpty) {
      _creditDueDate.text = formatDateInput(
        savedDate.add(const Duration(days: 30)),
      );
    }
    if (widget.initial == null && widget.products.isNotEmpty) {
      _pendingProduct = widget.products.first;
      _newPrice.text = asDouble(
        _pendingProduct?['suggested_price'],
      ).toStringAsFixed(2);
    }
    _discount.addListener(_refresh);
  }

  @override
  void dispose() {
    _discount.removeListener(_refresh);
    for (final controller in [
      _date,
      _creditDueDate,
      _discount,
      _notes,
      _newQuantity,
      _newPrice,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Map<String, dynamic> _normalizeLine(Map<String, dynamic> item) {
    final quantity = asDouble(item['quantity']).clamp(1, double.infinity);
    final product = widget.products
        .where((entry) => entry['id']?.toString() == item['product_id'])
        .firstOrNull;
    return {
      'product_id': item['product_id'] ?? product?['id'],
      'product_name': item['product_name'] ?? product?['name'] ?? 'Produto',
      'product_image': item['product_image'] ?? product?['image_url'] ?? '',
      'item_type': item['item_type'] ?? product?['item_type'] ?? 'product',
      if (item['kit_id'] != null || product?['is_kit'] == true)
        'kit_id': item['kit_id'] ?? product?['id'],
      if (item['kit_items'] != null || product?['is_kit'] == true)
        'kit_items': item['kit_items'] ?? productKitItems(product!),
      'quantity': quantity,
      'unit_price': asDouble(item['unit_price']),
      'unit_cost': item.containsKey('unit_cost')
          ? asDouble(item['unit_cost'])
          : asDouble(product?['total_production_cost']),
    };
  }

  SaleFinancials get _financials => saleFinancials({
    'items': _items,
    'discount_type': _discountType,
    'discount_value': asDouble(_discount.text),
  });

  void _selectProduct(Map<String, dynamic> product) {
    setState(() {
      _pendingProduct = product;
      _newPrice.text = asDouble(product['suggested_price']).toStringAsFixed(2);
    });
  }

  void _addItem() {
    final product = _pendingProduct;
    final quantity = asDouble(_newQuantity.text);
    final price = asDouble(_newPrice.text);
    if (product == null || quantity <= 0 || price <= 0) return;
    final catalogLine = productCatalogSaleLine(product);
    setState(() {
      _items.add({
        ...catalogLine,
        'quantity': quantity,
        'unit_price': round2(price),
      });
      _pendingProduct = null;
      _newQuantity.text = '1';
      _newPrice.clear();
      _productSearchVersion++;
    });
  }

  Future<void> _editItem(int index) async {
    final line = _items[index];
    final quantity = TextEditingController(text: '${line['quantity']}');
    final price = TextEditingController(
      text: asDouble(line['unit_price']).toStringAsFixed(2),
    );
    final result = await showDialog<(double, double)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(line['product_name']?.toString() ?? 'Editar item'),
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: TextField(
                controller: quantity,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(labelText: 'Quantidade'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MoneyField(controller: price, labelText: 'Preço unitário'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final parsedQuantity = asDouble(quantity.text);
              final parsedPrice = asDouble(price.text);
              if (parsedQuantity > 0 && parsedPrice > 0) {
                Navigator.pop(context, (parsedQuantity, parsedPrice));
              }
            },
            child: const Text('Aplicar'),
          ),
        ],
      ),
    );
    quantity.dispose();
    price.dispose();
    if (result == null || !mounted) return;
    setState(() {
      line['quantity'] = result.$1;
      line['unit_price'] = round2(result.$2);
    });
  }

  Future<void> _pickDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: parseDate(_date.text) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      _date.text = formatDateInput(selected);
    }
  }

  Future<void> _pickCreditDueDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate:
          parseDate(_creditDueDate.text) ??
          (parseDate(_date.text) ?? DateTime.now()).add(
            const Duration(days: 30),
          ),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (selected != null) {
      _creditDueDate.text = formatDateInput(selected);
    }
  }

  void _save() {
    if (!_formKey.currentState!.validate() || _items.isEmpty) return;
    final financials = _financials;
    if (financials.revenue < 0 || financials.cost < 0) return;
    final first = _items.first;
    final normalizedItems = _items.map((line) {
      final quantity = asDouble(line['quantity']);
      final unitPrice = asDouble(line['unit_price']);
      final unitCost = asDouble(line['unit_cost']);
      return {
        ...line,
        'quantity': quantity,
        'unit_price': round2(unitPrice),
        'unit_cost': round2(unitCost),
        'total_price': round2(quantity * unitPrice),
        'total_cost': round2(quantity * unitCost),
      };
    }).toList();
    Navigator.pop(context, {
      'client_id': _clientId,
      'client_name': _clientName,
      'client_phone': phoneDigits(_clientPhone),
      'items': normalizedItems,
      'product_id': first['product_id'],
      'product_name': first['product_name'],
      'product_image': first['product_image'] ?? '',
      'quantity': financials.quantity,
      'unit_price': first['unit_price'],
      'unit_cost': first['unit_cost'],
      'subtotal': financials.subtotal,
      'discount_type': _discountType,
      'discount_value': asDouble(_discount.text),
      'discount_amount': financials.discount,
      'total_cost': financials.cost,
      'total_price': financials.revenue,
      'profit': financials.profit,
      'profit_margin': financials.marginPercent,
      'payment_method': _paymentMethod,
      'credit_due_date': _paymentMethod == 'fiado'
          ? isoDate(_creditDueDate.text)
          : null,
      'completed_date': isoDate(_date.text),
      'notes': _notes.text.trim(),
      'status': 'finished',
      if (widget.initial?['order_number'] != null)
        'order_number': widget.initial!['order_number'],
    });
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null ? 'Registrar Venda' : 'Editar Venda',
    maxWidth: 760,
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      const SizedBox(width: 8),
      FilledButton(
        onPressed: _items.isEmpty ? null : _save,
        child: Text(widget.initial == null ? 'Registrar' : 'Salvar alterações'),
      ),
    ],
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormSection(
            title: 'Cliente e data',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 560;
                final client = AppSearchAutocomplete<Map<String, dynamic>>(
                  options: widget.clients,
                  displayStringForOption: (option) =>
                      option['name']?.toString() ?? 'Cliente',
                  searchTextForOption: (option) =>
                      '${option['name'] ?? ''} ${formatPhone(option['phone'])}',
                  initialValue: _clientName.isEmpty
                      ? null
                      : TextEditingValue(text: _clientName),
                  hintText: 'Buscar cliente por nome ou telefone...',
                  labelText: _paymentMethod == 'fiado'
                      ? 'Cliente devedor *'
                      : 'Cliente (opcional)',
                  validator: (_) =>
                      _paymentMethod == 'fiado' && _clientId.isEmpty
                      ? 'Selecione o cliente que ficará devendo.'
                      : null,
                  onSelected: (client) => setState(() {
                    _clientId = client['id']?.toString() ?? '';
                    _clientName = client['name']?.toString() ?? '';
                    _clientPhone = client['phone']?.toString() ?? '';
                  }),
                  onCleared: () => setState(() {
                    _clientId = '';
                    _clientName = '';
                    _clientPhone = '';
                  }),
                );
                final date = TextFormField(
                  controller: _date,
                  readOnly: true,
                  onTap: _pickDate,
                  decoration: const InputDecoration(
                    labelText: 'Data da venda',
                    suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                  ),
                  validator: (value) => value?.isEmpty == true
                      ? 'Informe a data da venda.'
                      : null,
                );
                return wide
                    ? Row(
                        children: [
                          Expanded(flex: 2, child: client),
                          const SizedBox(width: 12),
                          Expanded(child: date),
                        ],
                      )
                    : Column(
                        children: [client, const SizedBox(height: 12), date],
                      );
              },
            ),
          ),
          const SizedBox(height: 22),
          FormSection(
            title: 'Itens da venda',
            description:
                'Adicione um ou mais produtos e ajuste quantidade e valor.',
            child: Column(
              children: [
                KeyedSubtree(
                  key: ValueKey(_productSearchVersion),
                  child: AppSearchAutocomplete<Map<String, dynamic>>(
                    options: widget.products,
                    displayStringForOption: (option) =>
                        productCatalogLabel(option),
                    searchTextForOption: (option) =>
                        '${option['name'] ?? ''} ${option['sku'] ?? ''}',
                    hintText: 'Buscar produto ou kit por nome ou SKU...',
                    labelText: 'Produto ou kit',
                    onSelected: _selectProduct,
                  ),
                ),
                if (_pendingProduct != null) ...[
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final fields = [
                        Expanded(
                          child: TextField(
                            controller: _newQuantity,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Quantidade',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: MoneyField(
                            controller: _newPrice,
                            labelText: 'Preço Unitário',
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.icon(
                          onPressed: _addItem,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Adicionar'),
                        ),
                      ];
                      return constraints.maxWidth >= 520
                          ? Row(children: fields)
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(children: fields.take(3).toList()),
                                const SizedBox(height: 10),
                                fields.last,
                              ],
                            );
                    },
                  ),
                ],
                const SizedBox(height: 12),
                if (_items.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Nenhum produto ou kit adicionado.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._items.indexed.map((entry) {
                    final line = entry.$2;
                    final quantity = asDouble(line['quantity']);
                    final total = quantity * asDouble(line['unit_price']);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text(
                          line['product_name']?.toString() ?? 'Produto',
                        ),
                        subtitle: Text(
                          '${quantity.toStringAsFixed(0)} un. · '
                          '${formatMoney(line['unit_price'])} cada',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              formatMoney(total),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Editar item',
                              onPressed: () => _editItem(entry.$1),
                              icon: const Icon(Icons.edit_outlined, size: 19),
                            ),
                            IconButton(
                              tooltip: 'Remover item',
                              onPressed: () =>
                                  setState(() => _items.removeAt(entry.$1)),
                              color: recordDeleteColor,
                              icon: const Icon(Icons.delete_outline, size: 19),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 22),
          FormSection(
            title: 'Pagamento e totais',
            child: Column(
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth >= 620
                        ? (constraints.maxWidth - 24) / 3
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: width,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _paymentMethod,
                            decoration: const InputDecoration(
                              labelText: 'Forma de pagamento',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'pix',
                                child: Text('Pix'),
                              ),
                              DropdownMenuItem(
                                value: 'cash',
                                child: Text('Dinheiro'),
                              ),
                              DropdownMenuItem(
                                value: 'credit_card',
                                child: Text('Cartão de crédito'),
                              ),
                              DropdownMenuItem(
                                value: 'debit_card',
                                child: Text('Cartão de débito'),
                              ),
                              DropdownMenuItem(
                                value: 'bank_transfer',
                                child: Text('Transferência'),
                              ),
                              DropdownMenuItem(
                                value: 'fiado',
                                child: Text('Fiado (a receber)'),
                              ),
                              DropdownMenuItem(
                                value: 'other',
                                child: Text('Outro'),
                              ),
                            ],
                            onChanged: (value) => setState(() {
                              _paymentMethod = value ?? 'pix';
                              if (_paymentMethod == 'fiado' &&
                                  _creditDueDate.text.isEmpty) {
                                final saleDate =
                                    parseDate(_date.text) ?? DateTime.now();
                                _creditDueDate.text = formatDateInput(
                                  saleDate.add(const Duration(days: 30)),
                                );
                              }
                            }),
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _discountType,
                            decoration: const InputDecoration(
                              labelText: 'Tipo de desconto',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'fixed',
                                child: Text('Valor fixo'),
                              ),
                              DropdownMenuItem(
                                value: 'percent',
                                child: Text('Percentual'),
                              ),
                            ],
                            onChanged: (value) => setState(
                              () => _discountType = value ?? 'fixed',
                            ),
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: TextFormField(
                            controller: _discount,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Desconto',
                              prefixText: _discountType == 'fixed'
                                  ? 'R\$ '
                                  : null,
                              suffixText: _discountType == 'percent'
                                  ? '%'
                                  : null,
                            ),
                            validator: (value) {
                              final number = tryParseLocalizedNumber(value);
                              if (number == null || number < 0) {
                                return 'Informe um desconto válido.';
                              }
                              if (_discountType == 'percent' && number > 100) {
                                return 'O percentual deve ser até 100%.';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
                if (_paymentMethod == 'fiado') ...[
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _creditDueDate,
                    readOnly: true,
                    onTap: _pickCreditDueDate,
                    decoration: const InputDecoration(
                      labelText: 'Vencimento do fiado',
                      helperText:
                          'Ao registrar, será criada uma conta a receber no Financeiro.',
                      suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                    ),
                    validator: (value) => value?.trim().isEmpty == true
                        ? 'Informe o vencimento do fiado.'
                        : null,
                  ),
                ],
                const SizedBox(height: 16),
                _TotalsCard(financials: _financials),
                const SizedBox(height: 14),
                TextField(
                  controller: _notes,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Observações',
                    hintText: 'Informações adicionais da venda...',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.financials});

  final SaleFinancials financials;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(
        context,
      ).colorScheme.primaryContainer.withValues(alpha: .3),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 18,
        runSpacing: 12,
        children: [
          _TotalItem(
            label: 'Subtotal',
            value: formatMoney(financials.subtotal),
          ),
          _TotalItem(
            label: 'Desconto',
            value: formatMoney(financials.discount),
          ),
          _TotalItem(label: 'Custo', value: formatMoney(financials.cost)),
          _TotalItem(
            label: 'Receita',
            value: formatMoney(financials.revenue),
            strong: true,
          ),
          _TotalItem(
            label: 'Lucro',
            value:
                '${formatMoney(financials.profit)} (${financials.marginPercent.toStringAsFixed(1)}%)',
            strong: true,
          ),
        ],
      ),
    ),
  );
}

class _TotalItem extends StatelessWidget {
  const _TotalItem({
    required this.label,
    required this.value,
    this.strong = false,
  });

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      Text(
        value,
        style: TextStyle(
          fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
    ],
  );
}
