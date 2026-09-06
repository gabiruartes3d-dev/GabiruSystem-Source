import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../widgets/feedback.dart';
import '../widgets/legacy_form.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key, required this.api});

  final ApiClient api;

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _hasLoaded = false;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      final items = await widget.api.list('Category');
      if (mounted) setState(() => _items = items);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  Future<void> _open([Map<String, dynamic>? item]) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CategoryDialog(initial: item),
    );
    if (values == null || !mounted) return;
    try {
      if (item == null) {
        await widget.api.createEntity('Category', values);
      } else {
        await widget.api.updateEntity(
          'Category',
          item['id'].toString(),
          values,
        );
      }
      if (mounted) showSuccess(context, 'Categoria salva com sucesso.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir categoria?'),
        content: Text('Deseja excluir “${item['name'] ?? 'Categoria'}”?'),
        actions: [
          OutlinedButton(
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
      await widget.api.deleteEntity('Category', item['id'].toString());
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _items
        .where((item) => _filter == 'all' || item['type'] == _filter)
        .toList();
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
                    _Header(onCreate: () => _open()),
                    const SizedBox(height: 22),
                    Wrap(
                      spacing: 8,
                      children: [
                        _FilterButton(
                          'Todas',
                          'all',
                          _filter,
                          (value) => setState(() => _filter = value),
                        ),
                        _FilterButton(
                          'Produtos',
                          'product',
                          _filter,
                          (value) => setState(() => _filter = value),
                        ),
                        _FilterButton(
                          'Insumos',
                          'supply',
                          _filter,
                          (value) => setState(() => _filter = value),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (_loading)
                      const SizedBox(
                        height: 280,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (visible.isEmpty)
                      SizedBox(
                        height: 280,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.sell_outlined, size: 38),
                              const SizedBox(height: 12),
                              const Text('Nenhuma categoria cadastrada'),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: () => _open(),
                                icon: const Icon(Icons.add, size: 17),
                                label: const Text('Nova Categoria'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      LayoutBuilder(
                        builder: (context, grid) {
                          final columns = grid.maxWidth >= 960
                              ? 3
                              : grid.maxWidth >= 560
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
                                  (item) => SizedBox(
                                    width: width,
                                    child: _CategoryCard(
                                      item: item,
                                      onEdit: () => _open(item),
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

class _Header extends StatelessWidget {
  const _Header({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 16,
    runSpacing: 14,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: .09),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.sell_outlined, size: 21),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Categorias',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
              ),
              Text(
                'Organize seus produtos e insumos em categorias.',
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
      FilledButton.icon(
        onPressed: onCreate,
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Nova Categoria'),
      ),
    ],
  );
}

class _FilterButton extends StatelessWidget {
  const _FilterButton(this.label, this.value, this.selected, this.onSelected);

  final String label;
  final String value;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => selected == value
      ? FilledButton(
          onPressed: () => onSelected(value),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
          child: Text(label),
        )
      : OutlinedButton(
          onPressed: () => onSelected(value),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
          child: Text(label),
        );
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.item,
    required this.onEdit,
    required this.onDelete,
  });

  final Map<String, dynamic> item;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final color = _parseColor(item['color']?.toString() ?? '#3b82f6');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.sell_outlined, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item['name']?.toString() ?? 'Categoria',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    item['type'] == 'supply' ? 'Insumo' : 'Produto',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined, size: 18),
            ),
            IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryDialog extends StatefulWidget {
  const _CategoryDialog({this.initial});

  final Map<String, dynamic>? initial;

  @override
  State<_CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<_CategoryDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late String _type;
  late String _color;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: widget.initial?['name']?.toString() ?? '',
    );
    _type = widget.initial?['type']?.toString() ?? 'product';
    _color = widget.initial?['color']?.toString() ?? '#3b82f6';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, {
      'name': _name.text.trim(),
      'type': _type,
      'color': _color,
    });
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null ? 'Nova Categoria' : 'Editar Categoria',
    maxWidth: 560,
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      const SizedBox(width: 10),
      FilledButton(onPressed: _save, child: const Text('Salvar')),
    ],
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LabeledField(
            label: 'Nome',
            required: true,
            child: TextFormField(
              controller: _name,
              decoration: const InputDecoration(hintText: 'Ex: Decoração'),
              validator: (value) =>
                  value?.trim().isEmpty == true ? 'Campo obrigatório.' : null,
            ),
          ),
          const SizedBox(height: 16),
          LabeledField(
            label: 'Tipo',
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _type,
              decoration: const InputDecoration(),
              items: const [
                DropdownMenuItem(value: 'product', child: Text('Produto')),
                DropdownMenuItem(value: 'supply', child: Text('Insumo')),
              ],
              onChanged: (value) => setState(() => _type = value ?? 'product'),
            ),
          ),
          const SizedBox(height: 16),
          LabeledField(
            label: 'Cor',
            child: LegacyColorPicker(
              value: _color,
              onChanged: (value) => setState(() => _color = value),
            ),
          ),
        ],
      ),
    ),
  );
}

Color _parseColor(String value) {
  final parsed =
      int.tryParse(value.replaceFirst('#', ''), radix: 16) ?? 0x3B82F6;
  return Color(0xFF000000 | parsed);
}
