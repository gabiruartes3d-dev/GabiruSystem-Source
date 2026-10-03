import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/calculations.dart';
import '../core/formatters.dart';
import '../core/product_kits.dart';
import '../widgets/app_search_field.dart';
import '../widgets/feedback.dart';
import '../widgets/legacy_form.dart';
import '../widgets/record_action_menu.dart';
import '../widgets/responsive_page_header.dart';

class KitsScreen extends StatefulWidget {
  const KitsScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<KitsScreen> createState() => _KitsScreenState();
}

class _KitsScreenState extends State<KitsScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _kits = [];
  List<Map<String, dynamic>> _products = [];
  bool _loading = true;
  bool _hasLoaded = false;
  String _sort = 'recent';

  @override
  void initState() {
    super.initState();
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
        widget.api.list('ProductKit'),
        widget.api.list('Product'),
      ]);
      if (!mounted) return;
      setState(() {
        _kits = result[0];
        _products = result[1];
      });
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
    final result = _kits.where((kit) {
      final itemNames = productKitItems(
        kit,
      ).map((item) => item['product_name']).join(' ');
      return query.isEmpty ||
          searchableTextMatches(
            '${kit['name'] ?? ''} ${kit['sku'] ?? ''} $itemNames',
            query,
          );
    }).toList();
    switch (_sort) {
      case 'name':
        result.sort(
          (a, b) => (a['name']?.toString() ?? '').toLowerCase().compareTo(
            (b['name']?.toString() ?? '').toLowerCase(),
          ),
        );
      case 'price':
        result.sort(
          (a, b) => productKitSalePrice(
            b,
            _products,
          ).compareTo(productKitSalePrice(a, _products)),
        );
      default:
        result.sort(
          (a, b) => (b['created_date']?.toString() ?? '').compareTo(
            a['created_date']?.toString() ?? '',
          ),
        );
    }
    return result;
  }

  Future<void> _open([Map<String, dynamic>? kit]) async {
    final values = await ProductKitDialog.show(
      context,
      products: _products,
      initial: kit,
    );
    if (values == null || !mounted) return;
    try {
      if (kit == null) {
        await widget.api.createEntity('ProductKit', values);
      } else {
        await widget.api.updateEntity(
          'ProductKit',
          kit['id'].toString(),
          values,
        );
      }
      if (mounted) {
        showSuccess(
          context,
          kit == null
              ? 'Kit cadastrado com sucesso.'
              : 'Kit atualizado com sucesso.',
        );
      }
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> kit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir kit?'),
        content: Text(
          'Deseja excluir “${kit['name'] ?? 'Kit'}”? Os produtos que compõem o kit não serão excluídos.',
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
      await widget.api.deleteEntity('ProductKit', kit['id'].toString());
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  void _details(Map<String, dynamic> kit) {
    final items = resolvedProductKitItems(kit, _products);
    final referenceValue = productKitReferenceValue(kit, _products);
    final finalPrice = productKitSalePrice(kit, _products);
    final customPrice = productKitCustomSalePrice(kit);
    showDialog<void>(
      context: context,
      builder: (context) => LegacyModalShell(
        title: kit['name']?.toString() ?? 'Detalhes do kit',
        maxWidth: 680,
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _open(kit);
            },
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Editar'),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if ((kit['description']?.toString() ?? '').isNotEmpty) ...[
              Text(kit['description'].toString()),
              const SizedBox(height: 18),
            ],
            _KitProductImageCarousel(items: items),
            const SizedBox(height: 18),
            FormSection(
              title: 'Produtos do kit',
              child: Column(
                children: items
                    .map(
                      (item) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(
                          child: Text(
                            '${asDouble(item['quantity']).toInt()}x',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        title: Text(item['product_name'].toString()),
                        subtitle: Text(
                          [
                            '${(item['product_sku']?.toString() ?? '').isEmpty ? '' : '${item['product_sku']} · '}Custo unitário: ${formatMoney(item['unit_cost'])}',
                            'Venda unitária: ${formatMoney(item['unit_price'])}',
                            'Lucro estimado: ${formatMoney(asDouble(item['quantity']) * (asDouble(item['unit_price']) - asDouble(item['unit_cost'])))}',
                          ].join('\n'),
                        ),
                        isThreeLine: true,
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(height: 18),
            _KitSummary(
              cost: productKitCost(kit, _products),
              referencePrice: referenceValue,
              price: finalPrice,
              margin: markupPercentage(
                productKitCost(kit, _products),
                finalPrice,
              ),
              available: productKitAvailableQuantity(kit, _products),
              usesCustomPrice: customPrice != null,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return LayoutBuilder(
      builder: (context, constraints) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            constraints.maxWidth < 600 ? 16 : 24,
            24,
            constraints.maxWidth < 600 ? 16 : 24,
            32,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ResponsivePageHeader(
                      icon: Icons.inventory_outlined,
                      title: 'Kits de Produtos',
                      description:
                          'Monte conjuntos com produtos cadastrados e calcule custo, preço e disponibilidade.',
                      actions: [
                        FilledButton.icon(
                          onPressed: _products.isEmpty ? null : () => _open(),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Novo Kit'),
                        ),
                      ],
                    ),
                    if (_products.isEmpty && !_loading) ...[
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 12),
                              const Expanded(
                                child: Text(
                                  'Cadastre pelo menos um produto antes de criar um kit.',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: math.min(300, constraints.maxWidth),
                          child: AppSearchField(
                            controller: _search,
                            hintText: 'Buscar kits ou produtos...',
                          ),
                        ),
                        SizedBox(
                          width: 170,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _sort,
                            decoration: const InputDecoration(),
                            items: const [
                              DropdownMenuItem(
                                value: 'recent',
                                child: Text('Mais recentes'),
                              ),
                              DropdownMenuItem(
                                value: 'name',
                                child: Text('Nome'),
                              ),
                              DropdownMenuItem(
                                value: 'price',
                                child: Text('Maior preço'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _sort = value ?? 'recent'),
                          ),
                        ),
                        Text(
                          '${visible.length} ${visible.length == 1 ? 'kit' : 'kits'}',
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (_loading)
                      const SizedBox(
                        height: 300,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (visible.isEmpty)
                      SizedBox(
                        height: 300,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.inventory_outlined, size: 46),
                              const SizedBox(height: 12),
                              const Text('Nenhum kit cadastrado.'),
                              if (_products.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                OutlinedButton.icon(
                                  onPressed: () => _open(),
                                  icon: const Icon(Icons.add),
                                  label: const Text('Criar primeiro kit'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, grid) {
                          final columns = grid.maxWidth >= 1000
                              ? 3
                              : grid.maxWidth >= 620
                              ? 2
                              : 1;
                          const gap = 14.0;
                          final width =
                              (grid.maxWidth - (columns - 1) * gap) / columns;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: visible
                                .map(
                                  (kit) => SizedBox(
                                    width: width,
                                    child: _KitCard(
                                      kit: kit,
                                      products: _products,
                                      onDetails: () => _details(kit),
                                      onEdit: () => _open(kit),
                                      onDelete: () => _delete(kit),
                                    ),
                                  ),
                                )
                                .toList(),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KitProductImageCarousel extends StatefulWidget {
  const _KitProductImageCarousel({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  State<_KitProductImageCarousel> createState() =>
      _KitProductImageCarouselState();
}

class _KitProductImageCarouselState extends State<_KitProductImageCarousel> {
  late final PageController _controller;
  int _page = 0;

  List<Map<String, dynamic>> get _slides {
    final seen = <String>{};
    return widget.items.where((item) {
      final image = item['product_image']?.toString().trim() ?? '';
      return image.isNotEmpty && seen.add(image);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _controller = PageController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _move(int offset) {
    final slides = _slides;
    if (slides.length < 2) return;
    final next = (_page + offset).clamp(0, slides.length - 1).toInt();
    _controller.animateToPage(
      next,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final slides = _slides;
    if (slides.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return FormSection(
      title: 'Imagens dos produtos',
      description: slides.length == 1
          ? 'Imagem do produto incluído no kit.'
          : 'Deslize para visualizar os produtos incluídos no kit.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 230,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: slides.length,
                    onPageChanged: (index) => setState(() => _page = index),
                    itemBuilder: (context, index) {
                      final item = slides[index];
                      final image = item['product_image'].toString();
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: theme.colorScheme.surfaceContainerHighest,
                            child: Image.network(
                              image,
                              fit: BoxFit.contain,
                              cacheWidth: 920,
                              filterQuality: FilterQuality.low,
                              errorBuilder: (_, _, _) => const Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  size: 42,
                                ),
                              ),
                            ),
                          ),
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                22,
                                14,
                                12,
                              ),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Colors.transparent, Colors.black87],
                                ),
                              ),
                              child: Text(
                                item['product_name']?.toString() ?? 'Produto',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (slides.length > 1) ...[
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton.filledTonal(
                      tooltip: 'Imagem anterior',
                      onPressed: _page == 0 ? null : () => _move(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton.filledTonal(
                      tooltip: 'Próxima imagem',
                      onPressed: _page == slides.length - 1
                          ? null
                          : () => _move(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (slides.length > 1) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                slides.length,
                (index) => AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: index == _page ? 18 : 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: index == _page
                        ? theme.colorScheme.primary
                        : theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _KitCard extends StatelessWidget {
  const _KitCard({
    required this.kit,
    required this.products,
    required this.onDetails,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> kit;
  final List<Map<String, dynamic>> products;
  final VoidCallback onDetails;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final items = resolvedProductKitItems(kit, products);
    final complete = productKitIsComplete(kit, products);
    final image = items
        .map((item) => item['product_image']?.toString() ?? '')
        .where((url) => url.isNotEmpty)
        .firstOrNull;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onDetails,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: image == null
                        ? const Icon(Icons.inventory_outlined)
                        : Image.network(
                            image,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.inventory_outlined),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          kit['name']?.toString() ?? 'Kit',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if ((kit['sku']?.toString() ?? '').isNotEmpty)
                          Text(
                            kit['sku'].toString(),
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    onSelected: (value) =>
                        value == 'edit' ? onEdit() : onDelete(),
                    itemBuilder: (_) => const [
                      EditRecordMenuItem(),
                      DeleteRecordMenuItem(),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '${items.length} ${items.length == 1 ? 'produto' : 'produtos'} · '
                '${items.fold<int>(0, (total, item) => total + asDouble(item['quantity']).toInt())} unidades',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _KitTag(
                    'Venda ${formatMoney(productKitSalePrice(kit, products))}',
                    Theme.of(context).colorScheme.primary,
                  ),
                  _KitTag(
                    'Custo ${formatMoney(productKitCost(kit, products))}',
                    Theme.of(context).colorScheme.tertiary,
                  ),
                  _KitTag(
                    complete
                        ? '${productKitAvailableQuantity(kit, products)} disponíveis'
                        : 'Revisar composição',
                    complete
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : Theme.of(context).colorScheme.error,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              OutlinedButton(
                onPressed: onDetails,
                child: const Text('Ver detalhes'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KitTag extends StatelessWidget {
  const _KitTag(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: color),
    ),
  );
}

class ProductKitDialog extends StatefulWidget {
  const ProductKitDialog({super.key, required this.products, this.initial});

  final List<Map<String, dynamic>> products;
  final Map<String, dynamic>? initial;

  static Future<Map<String, dynamic>?> show(
    BuildContext context, {
    required List<Map<String, dynamic>> products,
    Map<String, dynamic>? initial,
  }) => showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ProductKitDialog(products: products, initial: initial),
  );

  @override
  State<ProductKitDialog> createState() => _ProductKitDialogState();
}

class _ProductKitDialogState extends State<ProductKitDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _sku = TextEditingController();
  final _description = TextEditingController();
  final _customSalePrice = TextEditingController();
  late List<Map<String, dynamic>> _items;
  String _selectedProductId = '';
  bool _active = true;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial ?? const <String, dynamic>{};
    _name.text = initial['name']?.toString() ?? '';
    _sku.text = initial['sku']?.toString() ?? '';
    _description.text = initial['description']?.toString() ?? '';
    final customPrice = productKitCustomSalePrice(initial);
    _customSalePrice.text = customPrice == null
        ? ''
        : customPrice.toStringAsFixed(2).replaceAll('.', ',');
    _active = initial['active'] != false;
    _items = resolvedProductKitItems(initial, widget.products);
  }

  @override
  void dispose() {
    for (final controller in [_name, _sku, _description, _customSalePrice]) {
      controller.dispose();
    }
    super.dispose();
  }

  double get _cost => round2(
    _items.fold<double>(
      0,
      (total, item) =>
          total + asDouble(item['quantity']) * asDouble(item['unit_cost']),
    ),
  );

  double get _salePrice => round2(
    _items.fold<double>(
      0,
      (total, item) =>
          total + asDouble(item['quantity']) * asDouble(item['unit_price']),
    ),
  );

  double? get _finalPriceOverride {
    final value = tryParseLocalizedNumber(_customSalePrice.text);
    return value == null || value <= 0 ? null : round2(value);
  }

  double get _finalPrice => _finalPriceOverride ?? _salePrice;

  void _addProduct(Map<String, dynamic> product) {
    final existing = _items.indexWhere(
      (item) => item['product_id']?.toString() == product['id']?.toString(),
    );
    setState(() {
      if (existing >= 0) {
        _items[existing]['quantity'] =
            asDouble(_items[existing]['quantity']) + 1;
      } else {
        _items.add({
          'product_id': product['id'],
          'product_name': product['name'],
          'product_sku': product['sku'] ?? '',
          'product_image': product['image_url'] ?? '',
          'quantity': 1,
          'unit_cost': round2(asDouble(product['total_production_cost'])),
          'unit_price': round2(asDouble(product['suggested_price'])),
          'available': true,
        });
      }
      _selectedProductId = '';
    });
  }

  void _changeQuantity(int index, int delta) {
    setState(() {
      final current = asDouble(_items[index]['quantity']).toInt();
      final next = current + delta;
      if (next <= 0) {
        _items.removeAt(index);
      } else {
        _items[index]['quantity'] = next;
      }
    });
  }

  void _remove(int index) {
    setState(() {
      _items.removeAt(index);
    });
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    if (_items.isEmpty) {
      showError(context, 'Adicione pelo menos um produto ao kit.');
      return;
    }
    final suggestedPrice = _finalPrice;
    if (suggestedPrice <= 0) {
      showError(context, 'Informe um preço de venda válido.');
      return;
    }
    final firstImage = _items
        .map((item) => item['product_image']?.toString() ?? '')
        .where((url) => url.isNotEmpty)
        .firstOrNull;
    Navigator.pop(context, {
      'name': _name.text.trim(),
      'sku': _sku.text.trim(),
      'description': _description.text.trim(),
      'items': _items
          .map(
            (item) => {
              'product_id': item['product_id'],
              'product_name': item['product_name'],
              'product_sku': item['product_sku'] ?? '',
              'product_image': item['product_image'] ?? '',
              'quantity': asDouble(item['quantity']).toInt(),
              'unit_cost': round2(asDouble(item['unit_cost'])),
              'unit_price': round2(asDouble(item['unit_price'])),
            },
          )
          .toList(),
      'items_count': _items.length,
      'units_count': _items.fold<int>(
        0,
        (total, item) => total + asDouble(item['quantity']).toInt(),
      ),
      'total_production_cost': _cost,
      'reference_products_value': _salePrice,
      'suggested_price': round2(suggestedPrice),
      'custom_sale_price': _finalPriceOverride,
      'margin_percent': round2(markupPercentage(_cost, suggestedPrice)),
      'image_url': firstImage ?? '',
      'active': _active,
    });
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null ? 'Novo Kit' : 'Editar Kit',
    maxWidth: 780,
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      const SizedBox(width: 8),
      FilledButton.icon(
        onPressed: _save,
        icon: const Icon(Icons.save_outlined, size: 18),
        label: const Text('Salvar Kit'),
      ),
    ],
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormSection(
            title: 'Informações do kit',
            child: LayoutBuilder(
              builder: (context, constraints) {
                final name = TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Nome do kit *'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Informe o nome do kit.'
                      : null,
                );
                final sku = TextFormField(
                  controller: _sku,
                  decoration: const InputDecoration(labelText: 'SKU'),
                );
                return Column(
                  children: [
                    if (constraints.maxWidth >= 560)
                      Row(
                        children: [
                          Expanded(flex: 2, child: name),
                          const SizedBox(width: 12),
                          Expanded(child: sku),
                        ],
                      )
                    else ...[
                      name,
                      const SizedBox(height: 12),
                      sku,
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _description,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Descrição (opcional)',
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 24),
          FormSection(
            title: 'Composição',
            description:
                'Escolha os produtos cadastrados e defina quantas unidades de cada um fazem parte do kit.',
            child: Column(
              children: [
                AppSearchAutocomplete<Map<String, dynamic>>(
                  key: ValueKey(
                    'kit-product-$_selectedProductId-${_items.length}',
                  ),
                  options: widget.products
                      .where((product) => product['active'] != false)
                      .toList(),
                  displayStringForOption: (product) =>
                      product['name']?.toString() ?? 'Produto',
                  searchTextForOption: (product) =>
                      '${product['name'] ?? ''} ${product['sku'] ?? ''}',
                  hintText: 'Buscar e adicionar produto por nome ou SKU...',
                  onSelected: (product) {
                    _selectedProductId = product['id']?.toString() ?? '';
                    _addProduct(product);
                  },
                  onCleared: () => setState(() => _selectedProductId = ''),
                ),
                const SizedBox(height: 14),
                if (_items.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Nenhum produto adicionado ao kit.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._items.indexed.map((entry) {
                    final index = entry.$1;
                    final item = entry.$2;
                    final quantity = asDouble(item['quantity']).toInt();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SizedBox(
                              width: 280,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item['product_name']?.toString() ??
                                        'Produto',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if ((item['product_sku']?.toString() ?? '')
                                      .isNotEmpty)
                                    Text(
                                      item['product_sku'].toString(),
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  Text(
                                    'Custo unitário: ${formatMoney(item['unit_cost'])} · Venda unitária: ${formatMoney(item['unit_price'])}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (quantity > 1)
                                    Text(
                                      'Subtotal: custo ${formatMoney(quantity * asDouble(item['unit_cost']))} · venda ${formatMoney(quantity * asDouble(item['unit_price']))}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Diminuir quantidade',
                                  onPressed: () => _changeQuantity(index, -1),
                                  icon: const Icon(Icons.remove_circle_outline),
                                ),
                                SizedBox(
                                  width: 34,
                                  child: Text(
                                    '$quantity',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Aumentar quantidade',
                                  onPressed: () => _changeQuantity(index, 1),
                                  icon: const Icon(Icons.add_circle_outline),
                                ),
                                IconButton(
                                  tooltip: 'Remover produto',
                                  color: Theme.of(context).colorScheme.error,
                                  onPressed: () => _remove(index),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
          const SizedBox(height: 24),
          FormSection(
            title: 'Valores do kit',
            description:
                'O custo e a venda são calculados automaticamente pela quantidade e pelos valores individuais de cada produto.',
            child: Column(
              children: [
                _KitSummary(
                  cost: _cost,
                  referencePrice: _salePrice,
                  price: _finalPrice,
                  margin: markupPercentage(_cost, _finalPrice),
                  available: _items.isEmpty
                      ? 0
                      : _items
                            .map((item) {
                              final product = widget.products
                                  .where(
                                    (product) =>
                                        product['id']?.toString() ==
                                        item['product_id']?.toString(),
                                  )
                                  .firstOrNull;
                              if (product == null) return 0;
                              return (asDouble(product['stock_quantity']) /
                                      math.max(1, asDouble(item['quantity'])))
                                  .floor();
                            })
                            .reduce(math.min),
                  usesCustomPrice: _finalPriceOverride != null,
                ),
                const SizedBox(height: 8),
                LabeledField(
                  label: 'Preço final do kit (opcional)',
                  helper:
                      'Se preenchido, substitui a soma dos preços individuais na venda do kit.',
                  child: MoneyField(
                    controller: _customSalePrice,
                    labelText: 'Usar valor diferente da soma',
                    onChanged: (_) => setState(() {}),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) return null;
                      final parsed = tryParseLocalizedNumber(value);
                      return parsed == null || parsed <= 0
                          ? 'Informe um valor maior que zero ou deixe em branco.'
                          : null;
                    },
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Kit ativo'),
                  subtitle: const Text(
                    'Kits inativos não aparecem nos seletores de venda.',
                  ),
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _KitSummary extends StatelessWidget {
  const _KitSummary({
    required this.cost,
    required this.referencePrice,
    required this.price,
    required this.margin,
    required this.available,
    this.usesCustomPrice = false,
  });

  final double cost;
  final double referencePrice;
  final double price;
  final double margin;
  final int available;
  final bool usesCustomPrice;

  double get _difference => round2(price - referencePrice);
  double get _profit => round2(price - cost);

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Wrap(
      spacing: 22,
      runSpacing: 12,
      children: [
        _SummaryValue('Custo do kit', formatMoney(cost)),
        _SummaryValue('Soma dos produtos', formatMoney(referencePrice)),
        _SummaryValue(
          usesCustomPrice ? 'Venda definida' : 'Venda do kit',
          formatMoney(price),
        ),
        _SummaryValue('Diferença da soma', formatMoney(_difference)),
        _SummaryValue('Lucro estimado', formatMoney(_profit)),
        _SummaryValue('Margem', '${formatNumber(margin)}%'),
        _SummaryValue('Disponibilidade', '$available kits'),
      ],
    ),
  );
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 130,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    ),
  );
}
