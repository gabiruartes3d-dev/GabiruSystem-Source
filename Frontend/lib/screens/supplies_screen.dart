import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../models/entity_catalog.dart';
import '../widgets/app_search_field.dart';
import '../widgets/entity_form_dialog.dart';
import '../widgets/feedback.dart';
import '../widgets/record_action_menu.dart';

class SuppliesScreen extends StatefulWidget {
  const SuppliesScreen({super.key, required this.api});
  final ApiClient api;
  @override
  State<SuppliesScreen> createState() => _SuppliesScreenState();
}

class _SuppliesScreenState extends State<SuppliesScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _hasLoaded = false;
  String _category = '', _status = '';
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
      final items = await widget.api.list('Supply');
      if (mounted) setState(() => _items = items);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  List<Map<String, dynamic>> get _visible {
    final q = _search.text.trim();
    return _items.where((item) {
      if (q.isNotEmpty &&
          !searchableTextMatches('${item['name']} ${item['supplier']}', q)) {
        return false;
      }
      if (_category.isNotEmpty && item['category'] != _category) return false;
      final quantity = asDouble(item['quantity_in_stock']),
          min = asDouble(item['min_stock_alert']);
      if (_status == 'available' && quantity <= min) return false;
      if (_status == 'low' && (quantity <= 0 || quantity > min)) return false;
      if (_status == 'out' && quantity > 0) return false;
      return true;
    }).toList();
  }

  Future<void> _open([Map<String, dynamic>? item]) async {
    final values = await EntityFormDialog.show(
      context,
      EntityCatalog.supplies,
      initial: item,
    );
    if (values == null || !mounted) return;
    try {
      if (item == null) {
        await widget.api.createEntity('Supply', values);
      } else {
        await widget.api.updateEntity('Supply', item['id'].toString(), values);
      }
      if (mounted) showSuccess(context, 'Insumo salvo com sucesso.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Excluir insumo?'),
        content: Text('Deseja excluir “${item['name']}”?'),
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
      await widget.api.deleteEntity('Supply', item['id'].toString());
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _visible;
    final low = _items
        .where(
          (e) =>
              asDouble(e['quantity_in_stock']) > 0 &&
              asDouble(e['quantity_in_stock']) <=
                  asDouble(e['min_stock_alert']),
        )
        .length;
    final out = _items
        .where((e) => asDouble(e['quantity_in_stock']) <= 0)
        .length;
    final categories = EntityCatalog.supplies.fields
        .firstWhere((f) => f.key == 'category')
        .options;
    return LayoutBuilder(
      builder: (context, c) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.all(c.maxWidth < 600 ? 16 : 24),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.layers_outlined, size: 30),
                            SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Insumos',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Gerencie seus filamentos, peças e outras matérias-primas.',
                                  style: TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          ],
                        ),
                        FilledButton.icon(
                          onPressed: () => _open(),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Novo Insumo'),
                        ),
                      ],
                    ),
                    if (low + out > 0) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: .08),
                          border: Border.all(
                            color: Colors.orange.withValues(alpha: .35),
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: Colors.orange,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                '$low item(ns) com estoque baixo e $out sem estoque.',
                              ),
                            ),
                            TextButton(
                              onPressed: () => setState(() => _status = 'low'),
                              child: const Text('Ver baixos'),
                            ),
                            TextButton(
                              onPressed: () => setState(() => _status = 'out'),
                              child: const Text('Ver zerados'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: 240,
                          child: AppSearchField(
                            controller: _search,
                            hintText: 'Buscar insumo...',
                          ),
                        ),
                        SizedBox(
                          width: 180,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _category,
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Todas as categorias'),
                              ),
                              ...categories.entries.map(
                                (e) => DropdownMenuItem(
                                  value: e.key,
                                  child: Text(e.value),
                                ),
                              ),
                            ],
                            onChanged: (v) =>
                                setState(() => _category = v ?? ''),
                          ),
                        ),
                        SizedBox(
                          width: 175,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _status,
                            items: const [
                              DropdownMenuItem(
                                value: '',
                                child: Text('Todos os status'),
                              ),
                              DropdownMenuItem(
                                value: 'available',
                                child: Text('Disponível'),
                              ),
                              DropdownMenuItem(
                                value: 'low',
                                child: Text('Estoque Baixo'),
                              ),
                              DropdownMenuItem(
                                value: 'out',
                                child: Text('Sem Estoque'),
                              ),
                            ],
                            onChanged: (v) => setState(() => _status = v ?? ''),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${items.length} insumo(s)',
                      style: const TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    if (_loading)
                      const SizedBox(
                        height: 280,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (items.isEmpty)
                      SizedBox(
                        height: 280,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.layers_outlined, size: 38),
                              const SizedBox(height: 10),
                              const Text('Nenhum insumo cadastrado'),
                              const Text(
                                'Cadastre seus insumos para usá-los nos produtos.',
                                style: TextStyle(fontSize: 12),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton(
                                onPressed: () => _open(),
                                child: const Text('Novo Insumo'),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: items.map((item) {
                            final quantity = asDouble(
                                  item['quantity_in_stock'],
                                ),
                                min = asDouble(item['min_stock_alert']);
                            final color = _color(item['color']?.toString());
                            return Column(
                              children: [
                                ListTile(
                                  leading: CircleAvatar(
                                    backgroundColor: color.withValues(
                                      alpha: .16,
                                    ),
                                    child: Icon(
                                      Icons.layers_outlined,
                                      color: color,
                                      size: 18,
                                    ),
                                  ),
                                  title: Text(
                                    item['name']?.toString() ?? 'Insumo',
                                  ),
                                  subtitle: Text(
                                    '${categories[item['category']] ?? item['category'] ?? '-'} · ${item['supplier'] ?? 'Sem fornecedor'}',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            '${quantity.toStringAsFixed(2)} ${item['unit'] ?? ''}',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: quantity <= 0
                                                  ? Colors.red
                                                  : quantity <= min
                                                  ? Colors.orange
                                                  : null,
                                            ),
                                          ),
                                          Text(
                                            formatMoney(
                                              asDouble(item['cost_per_unit']),
                                            ),
                                            style: const TextStyle(
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                      PopupMenuButton<String>(
                                        onSelected: (v) => v == 'edit'
                                            ? _open(item)
                                            : _delete(item),
                                        itemBuilder: (_) => const [
                                          EditRecordMenuItem(),
                                          DeleteRecordMenuItem(),
                                        ],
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
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _color(String? hex) {
    final parsed =
        int.tryParse((hex ?? '').replaceFirst('#', ''), radix: 16) ?? 0x3b82f6;
    return Color(0xff000000 | parsed);
  }
}
