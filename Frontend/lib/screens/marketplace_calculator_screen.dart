import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/calculations.dart';
import '../core/formatters.dart';
import '../core/product_kits.dart';
import '../widgets/app_search_field.dart';
import '../widgets/feedback.dart';
import 'marketplace_fees_screen.dart';

class MarketplaceCalculatorScreen extends StatefulWidget {
  const MarketplaceCalculatorScreen({super.key, required this.api});
  final ApiClient api;
  @override
  State<MarketplaceCalculatorScreen> createState() =>
      _MarketplaceCalculatorScreenState();
}

class _MarketplaceCalculatorScreenState
    extends State<MarketplaceCalculatorScreen> {
  List<Map<String, dynamic>> _products = [], _fees = [];
  final List<Map<String, dynamic>> _cart = [];
  String _productId = '', _feeId = '';
  bool _loading = true;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await Future.wait([
        widget.api.list('Product'),
        widget.api.list('ProductKit'),
        widget.api.list('MarketplaceFee'),
      ]);
      if (mounted) {
        setState(() {
          _products = productCatalogWithKits(result[0], result[1]);
          _fees = result[2].where((e) => e['active'] != false).toList();
        });
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openFees() async {
    final values = await MarketplaceFeesScreen.showFeeForm(context);
    if (values == null || !mounted) return;
    try {
      await widget.api.createEntity('MarketplaceFee', values);
      if (mounted) showSuccess(context, 'Taxa salva com sucesso.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _manageFees() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MarketplaceFeesScreen(api: widget.api),
      ),
    );
    if (mounted) await _load();
  }

  Map<String, dynamic>? _find(List<Map<String, dynamic>> list, String id) =>
      list.where((e) => e['id']?.toString() == id).firstOrNull;
  Map<String, dynamic>? get _fee => _find(_fees, _feeId);
  void _add() {
    final p = _find(_products, _productId);
    if (p == null) return;
    setState(() {
      final index = _cart.indexWhere((e) => e['product_id'] == p['id']);
      if (index >= 0) {
        _cart[index]['qty'] = asDouble(_cart[index]['qty']) + 1;
      } else {
        _cart.add({
          'product_id': p['id'],
          'name': productCatalogLabel(p),
          'cost': asDouble(p['total_production_cost']),
          'original': asDouble(p['suggested_price']),
          'price': asDouble(p['suggested_price']),
          'qty': 1.0,
        });
      }
      _productId = '';
    });
  }

  double _feeFor(double value) {
    return calculateMarketplaceFee(_fee, value).feeAmount;
  }

  @override
  Widget build(BuildContext context) {
    double subtotal = 0, fees = 0, costs = 0;
    for (final row in _cart) {
      final total = round2(asDouble(row['price']) * asDouble(row['qty']));
      subtotal += total;
      fees += _feeFor(total);
      costs += round2(asDouble(row['cost']) * asDouble(row['qty']));
    }
    subtotal = round2(subtotal);
    fees = round2(fees);
    costs = round2(costs);
    final net = round2(subtotal - fees), margin = round2(net - costs);
    return LayoutBuilder(
      builder: (context, c) => ListView(
        padding: EdgeInsets.all(c.maxWidth < 600 ? 16 : 24),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1280),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.calculate_outlined, size: 30),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Marketplace',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Calcule preços e gerencie taxas e comissões.',
                              style: TextStyle(fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _openFees,
                        icon: const Icon(Icons.percent_outlined, size: 18),
                        label: const Text('Nova taxa'),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Gerenciar taxas',
                        icon: const Icon(Icons.tune_outlined),
                        onSelected: (value) {
                          if (value == 'manage') _manageFees();
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'manage',
                            child: ListTile(
                              leading: Icon(Icons.manage_accounts_outlined),
                              title: Text('Gerenciar taxas'),
                              subtitle: Text('Editar, ativar ou excluir'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  if (_loading)
                    const SizedBox(
                      height: 300,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, inner) {
                        final left = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const Text(
                                      'Adicionar Produto ou Kit',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    AppSearchAutocomplete<Map<String, dynamic>>(
                                      key: ValueKey(
                                        'market-product-$_productId-${_cart.length}',
                                      ),
                                      options: _products,
                                      displayStringForOption: (product) =>
                                          productCatalogLabel(product),
                                      searchTextForOption: (product) =>
                                          '${product['name'] ?? ''} ${product['sku'] ?? ''} ${formatMoney(asDouble(product['suggested_price']))}',
                                      onSelected: (product) {
                                        setState(
                                          () => _productId =
                                              product['id']?.toString() ?? '',
                                        );
                                        _add();
                                      },
                                      onCleared: () =>
                                          setState(() => _productId = ''),
                                      hintText:
                                          'Buscar produto ou kit por nome ou SKU...',
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            if (_cart.isEmpty)
                              Card(
                                child: SizedBox(
                                  height: 260,
                                  child: const Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.shopping_cart_outlined,
                                          size: 40,
                                        ),
                                        SizedBox(height: 10),
                                        Text(
                                          'Nenhum produto ou kit adicionado',
                                        ),
                                        SizedBox(height: 4),
                                        Text(
                                          'Busque e adicione produtos para calcular os valores.',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                            else
                              Card(
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  children: _cart.indexed.map((entry) {
                                    final row = entry.$2;
                                    return Column(
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      row['name'].toString(),
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                    Text(
                                                      'Original: ${formatMoney(asDouble(row['original']))}',
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              SizedBox(
                                                width: 105,
                                                child: TextFormField(
                                                  initialValue:
                                                      '${row['price']}',
                                                  keyboardType:
                                                      TextInputType.number,
                                                  decoration:
                                                      const InputDecoration(
                                                        labelText: 'Preço',
                                                      ),
                                                  onChanged: (v) => setState(
                                                    () => row['price'] =
                                                        asDouble(v),
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              SizedBox(
                                                width: 70,
                                                child: TextFormField(
                                                  initialValue:
                                                      '${asDouble(row['qty']).toInt()}',
                                                  keyboardType:
                                                      TextInputType.number,
                                                  decoration:
                                                      const InputDecoration(
                                                        labelText: 'Qtd',
                                                      ),
                                                  onChanged: (v) => setState(
                                                    () => row['qty'] = asDouble(
                                                      v,
                                                    ).clamp(1, 9999),
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                onPressed: () => setState(
                                                  () =>
                                                      _cart.removeAt(entry.$1),
                                                ),
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Divider(height: 1),
                                      ],
                                    );
                                  }).toList(),
                                ),
                              ),
                          ],
                        );
                        final right = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(
                                          Icons.storefront_outlined,
                                          size: 18,
                                        ),
                                        SizedBox(width: 8),
                                        Text(
                                          'Taxa de Marketplace',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    if (_fees.isEmpty)
                                      const Text(
                                        'Nenhuma taxa ativa. Cadastre taxas em “Taxas de Marketplace”.',
                                        style: TextStyle(fontSize: 12),
                                      )
                                    else
                                      AppSearchAutocomplete<
                                        Map<String, dynamic>
                                      >(
                                        options: _fees,
                                        initialValue: TextEditingValue(
                                          text: _fee == null
                                              ? ''
                                              : marketplaceFeeLabel(_fee),
                                        ),
                                        displayStringForOption: (fee) =>
                                            marketplaceFeeLabel(fee),
                                        searchTextForOption: (fee) =>
                                            '${marketplaceFeeLabel(fee)} ${fee['marketplace'] ?? ''}',
                                        onSelected: (fee) => setState(
                                          () => _feeId =
                                              fee['id']?.toString() ?? '',
                                        ),
                                        onCleared: () =>
                                            setState(() => _feeId = ''),
                                        hintText:
                                            'Buscar taxa ou marketplace...',
                                      ),
                                    if (_fee != null &&
                                        (_fee!['fee_tiers'] as List?)
                                                ?.isNotEmpty ==
                                            true) ...[
                                      const SizedBox(height: 12),
                                      const Text(
                                        'Faixas:',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      ...(_fee!['fee_tiers'] as List)
                                          .whereType<Map>()
                                          .map(
                                            (t) => Padding(
                                              padding: const EdgeInsets.only(
                                                top: 4,
                                              ),
                                              child: Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      '${formatMoney(asDouble(t['min_value']))} – ${asDouble(t['max_value']) <= 0 ? '∞' : formatMoney(asDouble(t['max_value']))}',
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    '${asDouble(t['percentage']).toStringAsFixed(2)}% + ${formatMoney(asDouble(t['fixed_value']))}',
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                            if (_cart.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const Text(
                                        'Resumo',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      _line('Preço de venda', subtotal),
                                      _line(
                                        'Total de taxas',
                                        -fees,
                                        color: Colors.red,
                                      ),
                                      const Divider(),
                                      _line(
                                        'Você recebe',
                                        net,
                                        bold: true,
                                        color: Colors.green,
                                      ),
                                      _line(
                                        'Custo produto',
                                        -costs,
                                        color: Colors.red,
                                      ),
                                      const Divider(),
                                      _line(
                                        'Margem final (${subtotal <= 0 ? '0,0' : (margin / subtotal * 100).toStringAsFixed(1)}%)',
                                        margin,
                                        bold: true,
                                        color: Colors.green,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        );
                        return inner.maxWidth >= 900
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 2, child: left),
                                  const SizedBox(width: 18),
                                  Expanded(child: right),
                                ],
                              )
                            : Column(
                                children: [
                                  left,
                                  const SizedBox(height: 14),
                                  right,
                                ],
                              );
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(String label, double value, {bool bold = false, Color? color}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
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
              style: TextStyle(
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      );
}
