import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../core/plan_catalog.dart';
import '../widgets/app_search_field.dart';
import '../widgets/feedback.dart';
import '../widgets/metric_card.dart';

class SaasPanelScreen extends StatefulWidget {
  const SaasPanelScreen({super.key, required this.api});
  final ApiClient api;
  @override
  State<SaasPanelScreen> createState() => _SaasPanelScreenState();
}

class _SaasPanelScreenState extends State<SaasPanelScreen> {
  static final _plans = {
    for (final entry in PlanCatalog.all.entries) entry.key: entry.value.name,
  };
  static final _prices = {
    for (final entry in PlanCatalog.all.entries)
      entry.key: entry.value.monthlyPrice,
  };
  static const _statuses = {
    'active': 'Ativo',
    'suspended': 'Suspender',
    'blocked': 'Bloquear',
  };
  final _search = TextEditingController();
  List<Map<String, dynamic>> _companies = [];
  bool _loading = true;
  bool _hasLoaded = false;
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
      final items = await widget.api.list('Company');
      if (mounted) setState(() => _companies = items);
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  List<Map<String, dynamic>> get _visible {
    final q = _search.text.trim();
    return _companies
        .where(
          (e) =>
              q.isEmpty ||
              searchableTextMatches(
                '${e['name']} ${e['city']} ${e['state']}',
                q,
              ),
        )
        .toList();
  }

  Future<void> _update(
    Map<String, dynamic> company,
    String key,
    String value,
  ) async {
    final previous = company[key];
    setState(() => company[key] = value);
    try {
      await widget.api.updateEntity('Company', company['id'].toString(), {
        key: value,
      });
    } catch (error) {
      if (mounted) {
        setState(() => company[key] = previous);
        showError(context, error);
      }
    }
  }

  Future<void> _deleteCompany(Map<String, dynamic> company) async {
    final name = company['name']?.toString() ?? 'esta empresa';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => _DeleteCompanyDialog(companyName: name),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await widget.api.deleteSaasCompany(
        company['id'].toString(),
      );
      if (!mounted) return;
      setState(
        () => _companies.removeWhere((item) => item['id'] == company['id']),
      );
      showSuccess(
        context,
        'Empresa excluída: ${result['deletedUsers'] ?? 0} usuário(s) e '
        '${result['deletedFiles'] ?? 0} arquivo(s) removidos. Os e-mails já podem ser reutilizados.',
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = _companies
        .where((e) => (e['access_status'] ?? 'active') == 'active')
        .length;
    final paid = _companies
        .where(
          (e) =>
              (e['plan_tier'] ?? 'free') != 'free' &&
              (e['access_status'] ?? 'active') == 'active',
        )
        .length;
    final users = _companies.fold<int>(
      0,
      (s, e) => s + ((e['members'] as List?)?.length ?? 0),
    );
    final mrr = _companies
        .where((e) => (e['access_status'] ?? 'active') == 'active')
        .fold<double>(
          0,
          (s, e) => s + (_prices[e['plan_tier'] ?? 'free'] ?? 0),
        );
    return DefaultTextStyle.merge(
      style: TextStyle(color: scheme.onSurface),
      child: IconTheme.merge(
        data: IconThemeData(color: scheme.onSurface),
        child: LayoutBuilder(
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
                        Row(
                          children: [
                            Icon(
                              Icons.business_outlined,
                              size: 30,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Painel do SaaS',
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface,
                                    ),
                                  ),
                                  Text(
                                    'Gerencie todas as empresas e assinaturas da plataforma',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        LayoutBuilder(
                          builder: (context, grid) {
                            final w = grid.maxWidth >= 900
                                ? (grid.maxWidth - 36) / 4
                                : (grid.maxWidth - 12) / 2;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                SizedBox(
                                  width: w,
                                  child: MetricCard(
                                    label: 'Empresas',
                                    value: '${_companies.length}',
                                    icon: Icons.business_outlined,
                                    color: Colors.blue,
                                    subtitle: '$active ativas',
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: MetricCard(
                                    label: 'MRR Estimado',
                                    value: formatMoney(mrr),
                                    icon: Icons.trending_up,
                                    color: Colors.green,
                                    subtitle: 'Receita recorrente mensal',
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: MetricCard(
                                    label: 'Usuários',
                                    value: '$users',
                                    icon: Icons.people_outline,
                                    color: Colors.purple,
                                    subtitle: 'Membros ativos',
                                  ),
                                ),
                                SizedBox(
                                  width: w,
                                  child: MetricCard(
                                    label: 'Planos pagos',
                                    value: '$paid',
                                    icon: Icons.workspace_premium_outlined,
                                    color: Colors.amber,
                                    subtitle: 'Assinaturas remuneradas',
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 14),
                        LayoutBuilder(
                          builder: (context, grid) {
                            final w = grid.maxWidth >= 900
                                ? (grid.maxWidth - 36) / 4
                                : (grid.maxWidth - 12) / 2;
                            return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: _plans.entries.map((e) {
                                final count = _companies
                                    .where(
                                      (c) =>
                                          (c['plan_tier'] ?? 'free') == e.key &&
                                          (c['access_status'] ?? 'active') ==
                                              'active',
                                    )
                                    .length;
                                return SizedBox(
                                  width: w,
                                  child: Card(
                                    child: Padding(
                                      padding: const EdgeInsets.all(14),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Chip(label: Text(e.value)),
                                                Text(
                                                  '${formatMoney(_prices[e.key])}/mês',
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            '$count',
                                            style: const TextStyle(
                                              fontSize: 24,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: 360,
                          child: AppSearchField(
                            controller: _search,
                            hintText: 'Buscar empresa...',
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (_loading)
                          const SizedBox(
                            height: 300,
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else
                          _table(c.maxWidth >= 850),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _table(bool wide) {
    final items = _visible;
    if (items.isEmpty) {
      return const SizedBox(
        height: 260,
        child: Center(child: Text('Nenhuma empresa encontrada.')),
      );
    }
    if (!wide) {
      return Column(
        children: items
            .map(
              (c) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        c['name']?.toString() ?? 'Empresa',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${c['city'] ?? '—'}/${c['state'] ?? ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(child: _plan(c)),
                          const SizedBox(width: 8),
                          Expanded(child: _status(c)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _deleteCompany(c),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                          side: BorderSide(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Excluir cliente'),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingTextStyle: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w700,
          ),
          dataTextStyle: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
          ),
          columns: const [
            DataColumn(label: Text('EMPRESA')),
            DataColumn(label: Text('LOCAL')),
            DataColumn(label: Text('PLANO')),
            DataColumn(label: Text('STATUS')),
            DataColumn(label: Text('MEMBROS')),
            DataColumn(label: Text('CRIADO EM')),
            DataColumn(label: Text('GERENCIAR')),
          ],
          rows: items
              .map(
                (c) => DataRow(
                  cells: [
                    DataCell(
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            child: Text(
                              (c['name']?.toString().isNotEmpty == true
                                      ? c['name'].toString()[0]
                                      : '?')
                                  .toUpperCase(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(c['name']?.toString() ?? 'Empresa'),
                        ],
                      ),
                    ),
                    DataCell(Text('${c['city'] ?? '—'}/${c['state'] ?? ''}')),
                    DataCell(
                      Chip(
                        label: Text(
                          _plans[c['plan_tier'] ?? 'free'] ?? 'Gratuito',
                        ),
                      ),
                    ),
                    DataCell(
                      Chip(
                        label: Text(
                          _statuses[c['access_status'] ?? 'active'] ?? 'Ativo',
                        ),
                      ),
                    ),
                    DataCell(Text('${(c['members'] as List?)?.length ?? 0}')),
                    DataCell(
                      Text(
                        c['created_date']?.toString().split('T').first ?? '—',
                      ),
                    ),
                    DataCell(
                      Row(
                        children: [
                          SizedBox(width: 125, child: _plan(c)),
                          const SizedBox(width: 6),
                          SizedBox(width: 125, child: _status(c)),
                          const SizedBox(width: 4),
                          IconButton(
                            onPressed: () => _deleteCompany(c),
                            tooltip: 'Excluir cliente do SaaS',
                            color: Theme.of(context).colorScheme.error,
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ],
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

  Widget _plan(Map<String, dynamic> c) => DropdownButtonFormField<String>(
    isExpanded: true,
    initialValue: c['plan_tier']?.toString() ?? 'free',
    isDense: true,
    dropdownColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
    items: _plans.entries
        .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
        .toList(),
    onChanged: (v) {
      if (v != null) _update(c, 'plan_tier', v);
    },
  );
  Widget _status(Map<String, dynamic> c) => DropdownButtonFormField<String>(
    isExpanded: true,
    initialValue: c['access_status']?.toString() ?? 'active',
    isDense: true,
    dropdownColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
    items: _statuses.entries
        .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
        .toList(),
    onChanged: (v) {
      if (v != null) _update(c, 'access_status', v);
    },
  );
}

class _DeleteCompanyDialog extends StatefulWidget {
  const _DeleteCompanyDialog({required this.companyName});

  final String companyName;

  @override
  State<_DeleteCompanyDialog> createState() => _DeleteCompanyDialogState();
}

class _DeleteCompanyDialogState extends State<_DeleteCompanyDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      icon: Icon(Icons.delete_forever_outlined, color: scheme.error),
      title: const Text('Excluir cliente do SaaS?'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'A empresa “${widget.companyName}” será excluída definitivamente junto com seus '
              'usuários, sessões, dados e arquivos. Os e-mails removidos poderão ser cadastrados novamente.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Digite ${widget.companyName} para confirmar',
                prefixIcon: const Icon(Icons.business_outlined),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton.icon(
          onPressed: _controller.text.trim() == widget.companyName.trim()
              ? () => Navigator.pop(context, true)
              : null,
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          icon: const Icon(Icons.delete_forever_outlined),
          label: const Text('Excluir definitivamente'),
        ),
      ],
    );
  }
}
