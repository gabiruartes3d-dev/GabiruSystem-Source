import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../widgets/app_search_field.dart';
import '../widgets/feedback.dart';
import '../widgets/legacy_form.dart';
import '../widgets/metric_card.dart';
import '../widgets/record_action_menu.dart';
import 'sales_screen.dart';

class FinancialScreen extends StatefulWidget {
  const FinancialScreen({super.key, required this.api});
  final ApiClient api;
  @override
  State<FinancialScreen> createState() => _FinancialScreenState();
}

class _FinancialScreenState extends State<FinancialScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _clients = [];
  bool _loading = true;
  bool _hasLoaded = false;
  bool _showSales = false;
  late DateTime _referenceMonth;
  String _type = '',
      _status = '',
      _category = '',
      _sort = 'recent';
  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _referenceMonth = DateTime(now.year, now.month);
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
        widget.api.list('FinancialEntry'),
        widget.api.list('Client'),
      ]);
      if (mounted) {
        setState(() {
          _items = result[0];
          _clients = result[1];
        });
      }
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  List<Map<String, dynamic>> get _visible {
    final q = _search.text.trim();
    final result = _items.where((item) {
      if (!_isInReferenceMonth(item)) return false;
      if (q.isNotEmpty &&
          !searchableTextMatches(
            '${item['description']} ${item['category']} ${item['client_name'] ?? ''}',
            q,
          )) {
        return false;
      }
      if (_type.isNotEmpty && item['type'] != _type) return false;
      if (_status.isNotEmpty && item['status'] != _status) return false;
      if (_category.isNotEmpty && item['category'] != _category) return false;
      return true;
    }).toList();
    if (_sort == 'value') {
      result.sort(
        (a, b) => asDouble(b['value']).compareTo(asDouble(a['value'])),
      );
    }
    if (_sort == 'recent') {
      result.sort(
        (a, b) => '${b['created_date']}'.compareTo('${a['created_date']}'),
      );
    }
    if (_sort == 'due') {
      result.sort((a, b) => _financialDate(a).compareTo(_financialDate(b)));
    }
    return result;
  }

  DateTime _financialDate(Map<String, dynamic> item) =>
      DateTime.tryParse(
        (item['status'] == 'paid'
                ? item['paid_date'] ?? item['due_date']
                : item['due_date'] ?? item['created_date'])
            ?.toString() ??
            '',
      ) ??
      DateTime.fromMillisecondsSinceEpoch(0);

  bool _isInReferenceMonth(Map<String, dynamic> item) {
    final date = _financialDate(item).toLocal();
    return date.year == _referenceMonth.year && date.month == _referenceMonth.month;
  }

  void _changeReferenceMonth(int offset) {
    setState(() {
      _referenceMonth = DateTime(
        _referenceMonth.year,
        _referenceMonth.month + offset,
      );
    });
  }

  String get _activeFiltersDescription {
    final filters = <String>[
      'Mês: ${_monthLabel(_referenceMonth)}',
      if (_type.isNotEmpty)
        'Tipo: ${_type == 'receivable' ? 'A receber' : 'A pagar'}',
      if (_status.isNotEmpty) 'Situação: ${_financialStatus(_status).$1}',
      if (_category.isNotEmpty) 'Categoria: $_category',
    ];
    return filters.join('  •  ');
  }

  List<_MonthlyFinancialSummary> get _monthlySummary {
    final today = DateTime.now();
    final buckets = <String, _MonthlyFinancialSummary>{
      for (var offset = 5; offset >= 0; offset--)
        _monthKey(DateTime(today.year, today.month - offset)): _MonthlyFinancialSummary(
          month: DateTime(today.year, today.month - offset),
        ),
    };
    for (final item in _items) {
      if (item['status'] == 'cancelled') continue;
      final date = DateTime.tryParse(
        (item['status'] == 'paid'
                ? item['paid_date'] ?? item['due_date']
                : item['due_date'] ?? item['created_date'])
            ?.toString() ??
            '',
      );
      if (date == null) continue;
      final summary = buckets[_monthKey(date)];
      if (summary == null) continue;
      final value = asDouble(item['value']);
      if (item['type'] == 'receivable') {
        summary.income += value;
      } else if (item['type'] == 'payable') {
        summary.expenses += value;
        if (item['status'] != 'paid') summary.debt += value;
      }
    }
    return buckets.values.toList();
  }

  Future<void> _open([Map<String, dynamic>? item]) async {
    final values = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FinancialDialog(initial: item, clients: _clients),
    );
    if (values == null || !mounted) return;
    try {
      if (item == null) {
        final installments = asDouble(values['installments']).toInt().clamp(1, 120);
        final dueDate = parseDate(values['due_date']);
        if (installments > 1 && dueDate == null) {
          showError(context, 'Selecione a data da primeira parcela.');
          return;
        }
        if (installments > 1) {
          final totalCents = (asDouble(values['value']) * 100).round();
          final baseCents = totalCents ~/ installments;
          final remainderCents = totalCents % installments;
          final group = 'PARC-${DateTime.now().microsecondsSinceEpoch}';
          for (var index = 0; index < installments; index++) {
            final amountCents = baseCents + (index < remainderCents ? 1 : 0);
            final installmentDueDate = _addMonthsKeepingDay(dueDate!, index);
            await widget.api.createEntity('FinancialEntry', {
              ...values,
              'description': '${values['description']} (${index + 1}/$installments)',
              'value': amountCents / 100,
              'due_date': installmentDueDate.toIso8601String().substring(0, 10),
              'installment_group': group,
              'installment_number': index + 1,
              'installments': installments,
            });
          }
        } else {
          await widget.api.createEntity('FinancialEntry', values);
        }
      } else {
        await widget.api.updateEntity(
          'FinancialEntry',
          item['id'].toString(),
          values,
        );
      }
      if (mounted) {
        final count = asDouble(values['installments']).toInt();
        showSuccess(
          context,
          count > 1
              ? '$count parcelas foram criadas e distribuídas nos próximos meses.'
              : 'Lançamento financeiro salvo.',
        );
      }
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _markPaid(Map<String, dynamic> item) async {
    try {
      await widget.api.updateEntity('FinancialEntry', item['id'].toString(), {
        'status': 'paid',
        'paid_date': DateTime.now().toIso8601String().substring(0, 10),
      });
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> item) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Alterar estado do lançamento',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ...const [
                ('pending', 'Pendente', Icons.schedule_outlined),
                ('paid', 'Pago', Icons.check_circle_outline),
                ('overdue', 'Vencido', Icons.warning_amber_outlined),
                ('cancelled', 'Cancelado', Icons.cancel_outlined),
              ].map(
                (option) => ListTile(
                  leading: Icon(option.$3),
                  title: Text(option.$2),
                  trailing: item['status'] == option.$1
                      ? const Icon(Icons.check, color: Colors.green)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, option.$1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected == null || selected == item['status'] || !mounted) return;
    try {
      final values = <String, dynamic>{'status': selected};
      if (selected == 'paid') {
        values['paid_date'] = DateTime.now().toIso8601String().substring(0, 10);
      }
      await widget.api.updateEntity(
        'FinancialEntry',
        item['id'].toString(),
        values,
      );
      if (mounted) showSuccess(context, 'Estado do lançamento atualizado.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _delete(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Excluir este lançamento?'),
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
      await widget.api.deleteEntity('FinancialEntry', item['id'].toString());
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_showSales) {
      return SalesScreen(
        api: widget.api,
        onShowFinancial: () => setState(() => _showSales = false),
      );
    }
    final items = _visible;
    final monthItems = _items.where(_isInReferenceMonth).toList();
    // Lançamentos cancelados não participam de nenhum total. Para pagamentos
    // concluídos usamos a data de pagamento; para os demais, o vencimento.
    final activeMonthItems = monthItems
        .where((e) => e['status']?.toString() != 'cancelled')
        .toList();
    final receivable = activeMonthItems
        .where((e) => e['type'] == 'receivable' && e['status'] != 'paid')
        .fold<double>(0, (s, e) => s + asDouble(e['value']));
    final payable = activeMonthItems
        .where((e) => e['type'] == 'payable' && e['status'] != 'paid')
        .fold<double>(0, (s, e) => s + asDouble(e['value']));
    final overdue = activeMonthItems
        .where((e) => e['status'] == 'overdue')
        .fold<double>(0, (s, e) => s + asDouble(e['value']));
    final paidIn = activeMonthItems
        .where((e) => e['type'] == 'receivable' && e['status'] == 'paid')
        .fold<double>(0, (s, e) => s + asDouble(e['value']));
    final paidOut = activeMonthItems
        .where((e) => e['type'] == 'payable' && e['status'] == 'paid')
        .fold<double>(0, (s, e) => s + asDouble(e['value']));
    final realizedBalance = paidIn - paidOut;
    final projectedBalance = realizedBalance + receivable - payable;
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
                            Icon(
                              Icons.account_balance_wallet_outlined,
                              size: 30,
                            ),
                            SizedBox(width: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Financeiro',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Controle contas a receber, a pagar e seu fluxo de caixa.',
                                  style: TextStyle(fontSize: 14),
                                ),
                              ],
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => setState(() => _showSales = true),
                              icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                              label: const Text('Vendas'),
                            ),
                            FilledButton.icon(
                              onPressed: () => _open(),
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Nova Entrada'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _MonthNavigator(
                      month: _referenceMonth,
                      onPrevious: () => _changeReferenceMonth(-1),
                      onNext: () => _changeReferenceMonth(1),
                      onCurrent: () {
                        final now = DateTime.now();
                        setState(() => _referenceMonth = DateTime(now.year, now.month));
                      },
                    ),
                    const SizedBox(height: 18),
                    LayoutBuilder(
                      builder: (context, grid) {
                        final columns = grid.maxWidth >= 1120
                            ? 5
                            : grid.maxWidth >= 900
                            ? 4
                            : 2;
                        final w =
                            (grid.maxWidth - (12 * (columns - 1))) / columns;
                        return Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            SizedBox(
                              width: w,
                              child: MetricCard(
                                label: 'A Receber',
                                value: formatMoney(receivable),
                                icon: Icons.south_west,
                                color: Colors.green,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: MetricCard(
                                label: 'A Pagar',
                                value: formatMoney(payable),
                                icon: Icons.north_east,
                                color: Colors.red,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: MetricCard(
                                label: 'Vencidas',
                                value: formatMoney(overdue),
                                icon: Icons.warning_amber,
                                color: Colors.orange,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: MetricCard(
                                label: 'Saldo Previsto',
                                value: formatMoney(projectedBalance),
                                subtitle: 'Entradas e saídas do mês',
                                icon: Icons.account_balance_outlined,
                                color: projectedBalance >= 0
                                    ? Colors.blue
                                    : Colors.orange,
                              ),
                            ),
                            SizedBox(
                              width: w,
                              child: MetricCard(
                                label: 'Saldo Realizado',
                                value: formatMoney(realizedBalance),
                                subtitle: 'Somente valores pagos',
                                icon: Icons.account_balance,
                                color: Colors.blue,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 18),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.filter_list_outlined, size: 20),
                                SizedBox(width: 8),
                                Text(
                                  'Filtros de lançamentos',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Os filtros abaixo são aplicados somente aos lançamentos de ${_monthLabel(_referenceMonth)}.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                            LayoutBuilder(
                              builder: (context, filters) {
                                final twoColumns = filters.maxWidth >= 600;
                                final fieldWidth = twoColumns
                                    ? (filters.maxWidth - 12) / 2
                                    : filters.maxWidth;
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    AppSearchField(
                                      controller: _search,
                                      hintText: 'Buscar descrição ou cliente...',
                                    ),
                                    const SizedBox(height: 16),
                                    Wrap(
                                      spacing: 16,
                                      runSpacing: 16,
                                      children: [
                                        _select(
                                          'Tipo do lançamento',
                                          _type,
                                          const {
                                            '': 'Todos os tipos',
                                            'receivable': 'Conta a receber',
                                            'payable': 'Conta a pagar',
                                          },
                                          (v) => setState(() => _type = v),
                                          width: fieldWidth,
                                        ),
                                        _select(
                                          'Situação do pagamento',
                                          _status,
                                          const {
                                            '': 'Todas as situações',
                                            'pending': 'Pendente',
                                            'paid': 'Pago',
                                            'overdue': 'Vencido',
                                            'cancelled': 'Cancelado',
                                          },
                                          (v) => setState(() => _status = v),
                                          width: fieldWidth,
                                        ),
                                        _select(
                                          'Categoria',
                                          _category,
                                          {
                                            '': 'Todas as categorias',
                                            ...{
                                              for (final c
                                                  in _items
                                                      .map(
                                                        (e) => e['category']
                                                                ?.toString() ??
                                                            '',
                                                      )
                                                      .where(
                                                        (e) => e.isNotEmpty,
                                                      )
                                                      .toSet())
                                                c: c,
                                            },
                                          },
                                          (v) => setState(() => _category = v),
                                          width: fieldWidth,
                                        ),
                                        _select(
                                          'Ordenar lançamentos',
                                          _sort,
                                          const {
                                            'due': 'Por vencimento',
                                            'value': 'Do maior valor',
                                            'recent': 'Mais recentes primeiro',
                                          },
                                          (v) => setState(() => _sort = v),
                                          width: fieldWidth,
                                        ),
                                      ],
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 10),
                            Text(
                              _activeFiltersDescription,
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (_loading)
                      const SizedBox(
                        height: 280,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (items.isEmpty)
                      const SizedBox(
                        height: 260,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.receipt_long_outlined, size: 38),
                              SizedBox(height: 10),
                              Text('Nenhum lançamento encontrado'),
                            ],
                          ),
                        ),
                      )
                    else
                      ...items.map(_financialEntryCard),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _select(
    String label,
    String value,
    Map<String, String> items,
    ValueChanged<String> onChanged, {
    required double width,
  }
  ) => SizedBox(
    width: width,
    child: DropdownButtonFormField<String>(
      isExpanded: true,
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: items.entries
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
          .toList(),
      onChanged: (v) => onChanged(v ?? ''),
    ),
  );

  Widget _financialEntryCard(Map<String, dynamic> item) {
    final isReceivable = item['type'] == 'receivable';
    final status = item['status']?.toString() ?? 'pending';
    final statusInfo = _financialStatus(status);
    final client = item['client_name']?.toString().trim() ?? '';
    final paidDate = item['paid_date']?.toString().trim() ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  backgroundColor: (isReceivable ? Colors.green : Colors.red)
                      .withValues(alpha: .12),
                  child: Icon(
                    isReceivable ? Icons.south_west : Icons.north_east,
                    color: isReceivable ? Colors.green : Colors.red,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item['description']?.toString() ?? 'Lançamento',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isReceivable ? 'Conta a receber' : 'Conta a pagar',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      formatMoney(asDouble(item['value'])),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: isReceivable ? Colors.green : Colors.red,
                      ),
                    ),
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      tooltip: 'Mais ações',
                      onSelected: (value) {
                        if (value == 'edit') _open(item);
                        if (value == 'paid') _markPaid(item);
                        if (value == 'delete') _delete(item);
                      },
                      itemBuilder: (_) => [
                        const EditRecordMenuItem(),
                        if (status != 'paid')
                          const PopupMenuItem(
                            value: 'paid',
                            child: Text('Marcar como pago'),
                          ),
                        const DeleteRecordMenuItem(),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _FinancialTag(
                  label: statusInfo.$1,
                  icon: statusInfo.$2,
                  color: statusInfo.$3,
                ),
                _FinancialTag(
                  label: item['category']?.toString() ?? 'Sem categoria',
                  icon: Icons.sell_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                _FinancialTag(
                  label: 'Venc. ${item['due_date'] ?? '-'}',
                  icon: Icons.event_outlined,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                if (client.isNotEmpty)
                  _FinancialTag(
                    label: client,
                    icon: Icons.person_outline,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                if (paidDate.isNotEmpty)
                  _FinancialTag(
                    label: 'Pago em $paidDate',
                    icon: Icons.check_circle_outline,
                    color: Colors.green,
                  ),
                if (asDouble(item['installments']) > 1)
                  _FinancialTag(
                    label:
                        'Parcela ${asDouble(item['installment_number']).toInt().clamp(1, 999)}/${asDouble(item['installments']).toInt()}',
                    icon: Icons.splitscreen_outlined,
                    color: Colors.deepPurple,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => _changeStatus(item),
                icon: const Icon(Icons.sync_outlined, size: 18),
                label: const Text('Alterar estado'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

DateTime _addMonthsKeepingDay(DateTime date, int monthsToAdd) {
  final monthStart = DateTime(date.year, date.month + monthsToAdd, 1);
  final lastDay = DateTime(monthStart.year, monthStart.month + 1, 0).day;
  return DateTime(
    monthStart.year,
    monthStart.month,
    date.day.clamp(1, lastDay) as int,
  );
}

(String, IconData, Color) _financialStatus(String status) => switch (status) {
  'paid' => ('Pago', Icons.check_circle_outline, Colors.green),
  'overdue' => ('Vencido', Icons.warning_amber_outlined, Colors.orange),
  'cancelled' => ('Cancelado', Icons.cancel_outlined, Colors.grey),
  _ => ('Pendente', Icons.schedule_outlined, Colors.blue),
};

String _monthLabel(DateTime month) {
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

class _MonthNavigator extends StatelessWidget {
  const _MonthNavigator({
    required this.month,
    required this.onPrevious,
    required this.onNext,
    required this.onCurrent,
  });

  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onCurrent;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrent = month.year == now.year && month.month == now.month;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            IconButton(
              onPressed: onPrevious,
              tooltip: 'Mês anterior',
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Período financeiro',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _monthLabel(month),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (!isCurrent)
                    TextButton(
                      onPressed: onCurrent,
                      child: const Text('Voltar ao mês atual'),
                    ),
                ],
              ),
            ),
            IconButton(
              onPressed: onNext,
              tooltip: 'Próximo mês',
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }
}

class _FinancialTag extends StatelessWidget {
  const _FinancialTag({
    required this.label,
    required this.icon,
    required this.color,
  });

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .10),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    ),
  );
}

String _monthKey(DateTime value) => '${value.year}-${value.month.toString().padLeft(2, '0')}';

class _MonthlyFinancialSummary {
  _MonthlyFinancialSummary({required this.month});

  final DateTime month;
  double income = 0;
  double expenses = 0;
  double debt = 0;
}

class _MonthlyFinancialOverview extends StatelessWidget {
  const _MonthlyFinancialOverview({required this.items});

  final List<_MonthlyFinancialSummary> items;

  static const _monthNames = [
    'JAN',
    'FEV',
    'MAR',
    'ABR',
    'MAI',
    'JUN',
    'JUL',
    'AGO',
    'SET',
    'OUT',
    'NOV',
    'DEZ',
  ];

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.calendar_month_outlined, size: 20),
              SizedBox(width: 8),
              Text(
                'Entradas e dívidas por mês',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Planejamento dos últimos 6 meses. Dívidas consideram contas a pagar ainda não quitadas.',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth >= 720
                  ? (constraints.maxWidth - 24) / 3
                  : constraints.maxWidth >= 460
                  ? (constraints.maxWidth - 12) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: items
                    .map(
                      (item) => SizedBox(
                        width: width,
                        child: _MonthlyFinancialCard(item: item),
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ],
      ),
    ),
  );
}

class _MonthlyFinancialCard extends StatelessWidget {
  const _MonthlyFinancialCard({required this.item});

  final _MonthlyFinancialSummary item;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${_MonthlyFinancialOverview._monthNames[item.month.month - 1]} ${item.month.year}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        _MonthlyValue(
          label: 'Entradas',
          value: item.income,
          color: Colors.green,
          icon: Icons.south_west,
        ),
        const SizedBox(height: 7),
        _MonthlyValue(
          label: 'Dívidas',
          value: item.debt,
          color: Colors.red,
          icon: Icons.account_balance_wallet_outlined,
        ),
        const Divider(height: 18),
        _MonthlyValue(
          label: 'Saldo previsto',
          value: item.income - item.expenses,
          color: item.income - item.expenses >= 0 ? Colors.blue : Colors.orange,
          icon: Icons.account_balance_outlined,
        ),
      ],
    ),
  );
}

class _MonthlyValue extends StatelessWidget {
  const _MonthlyValue({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final double value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 16, color: color),
      const SizedBox(width: 7),
      Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
      Text(
        formatMoney(value),
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
      ),
    ],
  );
}

class _FinancialDialog extends StatefulWidget {
  const _FinancialDialog({required this.clients, this.initial});
  final List<Map<String, dynamic>> clients;
  final Map<String, dynamic>? initial;
  @override
  State<_FinancialDialog> createState() => _FinancialDialogState();
}

class _FinancialDialogState extends State<_FinancialDialog> {
  static const _categories = [
    'Venda',
    'Serviço',
    'Material',
    'Energia',
    'Aluguel',
    'Manutenção',
    'Imposto',
    'Salário',
    'Outros',
  ];
  late String _type, _category;
  String _clientId = '';
  String _clientName = '';
  String _clientPhone = '';
  late bool _parcel;
  final _description = TextEditingController(),
      _value = TextEditingController(),
      _due = TextEditingController(),
      _installments = TextEditingController(text: '1'),
      _notes = TextEditingController();
  @override
  void initState() {
    super.initState();
    final i = widget.initial ?? const <String, dynamic>{};
    _type = i['type']?.toString() ?? 'receivable';
    _category = i['category']?.toString() ?? '';
    _clientId = i['client_id']?.toString() ?? '';
    _clientName = i['client_name']?.toString() ?? '';
    _clientPhone = i['client_phone']?.toString() ?? '';
    _description.text = i['description']?.toString() ?? '';
    _value.text = i['value']?.toString() ?? '';
    _due.text = formatDateInput(i['due_date']);
    _installments.text = i['installments']?.toString() ?? '1';
    _notes.text = i['notes']?.toString() ?? '';
    _parcel = asDouble(i['installments']) > 1;
  }

  @override
  void dispose() {
    for (final c in [_description, _value, _due, _installments, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    final d = await showDatePicker(
      context: context,
      initialDate: parseDate(_due.text) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) _due.text = formatDateInput(d);
  }

  void _save() {
    if (_description.text.trim().isEmpty || asDouble(_value.text) <= 0) return;
    if (_parcel && parseDate(_due.text) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selecione a data da primeira parcela.')),
      );
      return;
    }
    Navigator.pop(context, {
      'type': _type,
      'description': _description.text.trim(),
      'value': asDouble(_value.text),
      'category': _category,
      'due_date': isoDate(_due.text),
      'installments': _parcel
          ? asDouble(_installments.text).toInt().clamp(1, 120)
          : 1,
      'notes': _notes.text.trim(),
      'client_id': _type == 'receivable' && _clientId.isNotEmpty
          ? _clientId
          : null,
      'client_name': _type == 'receivable' && _clientId.isNotEmpty
          ? _clientName
          : null,
      'client_phone': _type == 'receivable' && _clientId.isNotEmpty
          ? _clientPhone
          : null,
      'status': widget.initial?['status'] ?? 'pending',
      if (widget.initial?['paid_date'] != null)
        'paid_date': widget.initial!['paid_date'],
    });
  }

  @override
  Widget build(BuildContext context) => LegacyModalShell(
    title: widget.initial == null
        ? 'Nova Entrada Financeira'
        : 'Editar Entrada Financeira',
    maxWidth: 560,
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      const SizedBox(width: 8),
      FilledButton(onPressed: _save, child: const Text('Salvar')),
    ],
    child: Column(
      children: [
        LabeledField(
          label: 'Tipo',
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _type,
            items: const [
              DropdownMenuItem(value: 'receivable', child: Text('A Receber')),
              DropdownMenuItem(value: 'payable', child: Text('A Pagar')),
            ],
            onChanged: (v) => setState(() => _type = v ?? 'receivable'),
          ),
        ),
        if (_type == 'receivable') ...[
          const SizedBox(height: 15),
          LabeledField(
            label: 'Cliente devedor (opcional)',
            child: AppSearchAutocomplete<Map<String, dynamic>>(
              options: widget.clients,
              displayStringForOption: (client) =>
                  client['name']?.toString() ?? 'Cliente',
              searchTextForOption: (client) =>
                  '${client['name'] ?? ''} ${formatPhone(client['phone'])}',
              initialValue: _clientName.isEmpty
                  ? null
                  : TextEditingValue(text: _clientName),
              hintText: 'Buscar cliente por nome ou telefone...',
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
            ),
          ),
        ],
        const SizedBox(height: 15),
        LabeledField(
          label: 'Descrição',
          child: TextField(
            controller: _description,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.notes, size: 18),
              hintText: 'Ex: Pagamento fornecedor de filamento',
            ),
          ),
        ),
        const SizedBox(height: 15),
        LabeledField(
          label: 'Valor Total',
          child: MoneyField(controller: _value),
        ),
        const SizedBox(height: 15),
        LabeledField(
          label: 'Categoria',
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _category,
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('Selecione uma categoria'),
              ),
              ..._categories.map(
                (c) => DropdownMenuItem(value: c, child: Text(c)),
              ),
            ],
            onChanged: (v) => setState(() => _category = v ?? ''),
          ),
        ),
        const SizedBox(height: 15),
        LabeledField(
          label: 'Data de Vencimento',
          child: TextField(
            controller: _due,
            readOnly: true,
            onTap: _pick,
            decoration: const InputDecoration(
              suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
            ),
          ),
        ),
        const SizedBox(height: 12),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Conta parcelada', style: TextStyle(fontSize: 14)),
          subtitle: Text(
            widget.initial == null
                ? 'O valor total será dividido automaticamente por mês.'
                : 'As parcelas já criadas são alteradas individualmente.',
            style: const TextStyle(fontSize: 12),
          ),
          value: _parcel,
          onChanged: widget.initial == null
              ? (v) => setState(() => _parcel = v ?? false)
              : null,
        ),
        if (_parcel)
          LabeledField(
            label: 'Quantidade de parcelas',
            child: TextField(
              controller: _installments,
              keyboardType: TextInputType.number,
              readOnly: widget.initial != null,
            ),
          ),
        if (_parcel && widget.initial == null) ...[
          const SizedBox(height: 8),
          Text(
            'Exemplo: R\$ 300,00 em 3 parcelas cria 3 lançamentos de R\$ 100,00, cada um no seu mês.',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 15),
        LabeledField(
          label: 'Observações (Opcional)',
          child: TextField(
            controller: _notes,
            maxLines: 2,
            decoration: const InputDecoration(
              hintText: 'Observações adicionais...',
            ),
          ),
        ),
      ],
    ),
  );
}
