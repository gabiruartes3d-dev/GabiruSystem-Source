import 'dart:math' as math;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../widgets/app_search_field.dart';
import '../widgets/feedback.dart';
import '../widgets/product_detail_dialog.dart';
import '../widgets/product_wizard_dialog.dart';
import '../widgets/record_action_menu.dart';
import '../widgets/responsive_page_header.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key, required this.api, this.onOpenCategories});

  final ApiClient api;
  final VoidCallback? onOpenCategories;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _equipments = [];
  List<Map<String, dynamic>> _supplies = [];
  List<Map<String, dynamic>> _marketplaceFees = [];
  Map<String, dynamic> _company = {};
  bool _loading = true;
  bool _hasLoaded = false;
  String _category = '';
  String _sort = 'recent';

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final result = await Future.wait([
        widget.api.list('Product'),
        widget.api.list('Category'),
        widget.api.list('Equipment'),
        widget.api.list('Supply'),
        widget.api.list('MarketplaceFee'),
        widget.api.list('Company'),
      ]);
      if (mounted) {
        setState(() {
          _items = result[0];
          _categories = result[1]
              .where((item) => item['type'] != 'supply')
              .toList();
          _equipments = result[2];
          _supplies = result[3];
          _marketplaceFees = result[4];
          _company = result[5].firstOrNull ?? {};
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
    final result = _items.where((item) {
      final matchesSearch =
          query.isEmpty ||
          searchableTextMatches(
            '${item['name'] ?? ''} ${item['sku'] ?? ''}',
            query,
          );
      final matchesCategory =
          _category.isEmpty || item['category']?.toString() == _category;
      return matchesSearch && matchesCategory;
    }).toList();
    switch (_sort) {
      case 'price':
        result.sort(
          (a, b) => asDouble(
            b['suggested_price'],
          ).compareTo(asDouble(a['suggested_price'])),
        );
      case 'recent':
        result.sort(
          (a, b) => (b['created_date']?.toString() ?? '').compareTo(
            a['created_date']?.toString() ?? '',
          ),
        );
      default:
        result.sort(
          (a, b) => (a['name']?.toString() ?? '').toLowerCase().compareTo(
            (b['name']?.toString() ?? '').toLowerCase(),
          ),
        );
    }
    return result;
  }

  Future<void> _create() async {
    final values = await ProductWizardDialog.show(
      context,
      api: widget.api,
      categories: _categories,
      equipments: _equipments,
      supplies: _supplies,
      marketplaceFees: _marketplaceFees,
      company: _company,
    );
    if (values == null || !mounted) return;
    try {
      final created = await widget.api.createEntity('Product', values);
      if (!mounted) return;
      setState(() => _items = [created, ..._items]);
      if (mounted) showSuccess(context, 'Produto cadastrado com sucesso.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _optimizeExistingImages() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Otimizar imagens WebP?'),
        content: const Text(
          'Serão criadas versões leves das imagens WebP já cadastradas. Os arquivos originais serão preservados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Otimizar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await widget.api.optimizeExistingProductImages();
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      showSuccess(
        context,
        '${result['optimized'] ?? 0} imagem(ns) otimizada(s).',
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _edit(Map<String, dynamic> item) async {
    final values = await ProductWizardDialog.show(
      context,
      api: widget.api,
      categories: _categories,
      equipments: _equipments,
      supplies: _supplies,
      marketplaceFees: _marketplaceFees,
      company: _company,
      initial: item,
    );
    if (values == null || !mounted) return;
    try {
      final updated = await widget.api.updateEntity(
        'Product',
        item['id'].toString(),
        values,
      );
      if (!mounted) return;
      setState(() {
        final index = _items.indexWhere(
          (entry) => entry['id'] == updated['id'],
        );
        if (index >= 0) _items[index] = updated;
      });
      if (mounted) showSuccess(context, 'Alterações salvas.');
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _details(Map<String, dynamic> item) async {
    final edit = await ProductDetailDialog.show(
      context,
      product: item,
      equipments: _equipments,
      marketplaceFees: _marketplaceFees,
      company: _company,
    );
    if (edit && mounted) await _edit(item);
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir produto?'),
        content: Text('Deseja excluir “${item['name'] ?? 'Produto'}”?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.deleteEntity('Product', item['id'].toString());
      if (!mounted) return;
      setState(() => _items.removeWhere((entry) => entry['id'] == item['id']));
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _export() async {
    final rows = <String>['name,sku,category,suggested_price,stock_quantity'];
    for (final item in _items) {
      rows.add(
        ['name', 'sku', 'category', 'suggested_price', 'stock_quantity']
            .map(
              (key) =>
                  '"${(item[key] ?? '').toString().replaceAll('"', '""')}"',
            )
            .join(','),
      );
    }
    final uri = Uri.dataFromString(
      rows.join('\n'),
      mimeType: 'text/csv',
      encoding: utf8,
    );
    if (!await launchUrl(uri) && mounted) {
      showError(context, 'Não foi possível exportar os produtos.');
    }
  }

  Future<void> _import() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Importar Produtos'),
        content: SizedBox(
          width: 560,
          child: TextField(
            controller: controller,
            minLines: 8,
            maxLines: 14,
            decoration: const InputDecoration(
              hintText:
                  'Cole os dados CSV aqui.\nname,sku,category,suggested_price,stock_quantity',
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Importar'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (text == null || text.trim().isEmpty || !mounted) return;
    try {
      final lines = const LineSplitter().convert(text.trim());
      if (lines.length < 2) throw const FormatException('CSV sem registros.');
      final headers = _csvLine(lines.first);
      for (final line in lines.skip(1)) {
        final values = _csvLine(line);
        final item = <String, dynamic>{};
        for (
          var index = 0;
          index < headers.length && index < values.length;
          index++
        ) {
          item[headers[index]] = values[index];
        }
        if ((item['name']?.toString() ?? '').isNotEmpty) {
          await widget.api.createEntity('Product', item);
        }
      }
      if (mounted) showSuccess(context, 'Produtos importados com sucesso.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, 'Não foi possível importar: $error');
    }
  }

  List<String> _csvLine(String line) => line
      .split(',')
      .map(
        (value) => value
            .trim()
            .replaceFirst(RegExp('^"'), '')
            .replaceFirst(RegExp(r'"$'), '')
            .replaceAll('""', '"'),
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final categories =
        _categories
            .map((item) => item['name']?.toString() ?? '')
            .where((name) => name.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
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
                      icon: Icons.inventory_2_outlined,
                      title: 'Produtos',
                      description:
                          'Gerencie seus produtos e peças para impressão 3D.',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: _export,
                          icon: const Icon(Icons.download_outlined, size: 17),
                          label: const Text('Exportar'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _import,
                          icon: const Icon(
                            Icons.upload_file_outlined,
                            size: 17,
                          ),
                          label: const Text('Importar'),
                        ),
                        OutlinedButton.icon(
                          onPressed: widget.onOpenCategories,
                          icon: const Icon(Icons.sell_outlined, size: 17),
                          label: const Text('Categorias'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _optimizeExistingImages,
                          icon: const Icon(Icons.compress_outlined, size: 17),
                          label: const Text('Otimizar imagens'),
                        ),
                        FilledButton.icon(
                          onPressed: _create,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Novo Produto'),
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
                          width: math.min(280, constraints.maxWidth),
                          child: AppSearchField(
                            controller: _search,
                            hintText: 'Buscar produtos...',
                          ),
                        ),
                        SizedBox(
                          width: 190,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _category,
                            decoration: const InputDecoration(),
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Todas as categorias'),
                              ),
                              ...categories.map(
                                (value) => DropdownMenuItem(
                                  value: value,
                                  child: Text(value),
                                ),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _category = value ?? ''),
                          ),
                        ),
                        SizedBox(
                          width: 135,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _sort,
                            decoration: const InputDecoration(),
                            items: const [
                              DropdownMenuItem(
                                value: 'name',
                                child: Text('Nome'),
                              ),
                              DropdownMenuItem(
                                value: 'price',
                                child: Text('Preço'),
                              ),
                              DropdownMenuItem(
                                value: 'recent',
                                child: Text('Recentes'),
                              ),
                            ],
                            onChanged: (value) =>
                                setState(() => _sort = value ?? 'name'),
                          ),
                        ),
                        Text(
                          '${visible.length} produtos',
                          style: TextStyle(
                            fontSize: 14,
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
                      const SizedBox(
                        height: 300,
                        child: Center(
                          child: Text('Nenhum produto cadastrado.'),
                        ),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, gridConstraints) {
                          final columns = gridConstraints.maxWidth >= 1100
                              ? 4
                              : gridConstraints.maxWidth >= 760
                              ? 3
                              : gridConstraints.maxWidth >= 480
                              ? 2
                              : 1;
                          const gap = 14.0;
                          final width =
                              (gridConstraints.maxWidth - (columns - 1) * gap) /
                              columns;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            children: visible
                                .map(
                                  (item) => SizedBox(
                                    width: width,
                                    child: _ProductCard(
                                      item: item,
                                      onDetails: () => _details(item),
                                      onEdit: () => _edit(item),
                                      onDelete: () => _delete(item),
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

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.item,
    required this.onDetails,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> item;
  final VoidCallback onDetails;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final image = item['image_url']?.toString();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onDetails,
        mouseCursor: SystemMouseCursors.click,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: image?.isNotEmpty == true
                  ? ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: Image.network(
                        image!,
                        fit: BoxFit.contain,
                        cacheWidth: 720,
                        filterQuality: FilterQuality.low,
                        errorBuilder: (_, _, _) => const _ProductPlaceholder(),
                      ),
                    )
                  : const _ProductPlaceholder(),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item['name']?.toString() ?? 'Produto',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.more_vert, size: 18),
                        onSelected: (value) =>
                            value == 'edit' ? onEdit() : onDelete(),
                        itemBuilder: (_) => const [
                          EditRecordMenuItem(),
                          DeleteRecordMenuItem(),
                        ],
                      ),
                    ],
                  ),
                  if (item['category']?.toString().isNotEmpty == true) ...[
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item['category'].toString(),
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (asDouble(item['suggested_price']) > 0)
                        _Tag(
                          item['production_time_mode']?.toString() == 'batch'
                              ? '${formatMoney(item['suggested_price'])}/peça'
                              : formatMoney(item['suggested_price']),
                          Theme.of(context).colorScheme.primary,
                        ),
                      if (item['production_time_mode']?.toString() == 'batch')
                        _Tag(
                          'Mesa: ${formatNumber(item['batch_quantity'])} peças',
                          Theme.of(context).colorScheme.tertiary,
                        ),
                      _Tag(
                        '📦 ${item['stock_quantity'] ?? 0} un',
                        Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: onDetails,
                      child: const Text('Ver detalhes'),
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
}

class _ProductPlaceholder extends StatelessWidget {
  const _ProductPlaceholder();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.primaryContainer,
    child: Center(
      child: Icon(
        Icons.view_in_ar_outlined,
        size: 40,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);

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
