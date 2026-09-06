import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/formatters.dart';
import '../core/plan_catalog.dart';
import 'feedback.dart';

class SaasPlanPricingPanel extends StatefulWidget {
  const SaasPlanPricingPanel({super.key, required this.api});
  final ApiClient api;

  @override
  State<SaasPlanPricingPanel> createState() => _SaasPlanPricingPanelState();
}

class _SaasPlanPricingPanelState extends State<SaasPlanPricingPanel> {
  var _loading = true;
  var _hasLoaded = false;
  List<Map<String, dynamic>> _records = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // The price list must remain visible while a saved plan is being synced.
    if (!_hasLoaded) setState(() => _loading = true);
    try {
      _records = await widget.api.list('SubscriptionPlan');
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() { _loading = false; _hasLoaded = true; });
    }
  }

  Map<String, dynamic>? _record(String tier) => _records
      .where((item) => item['tier']?.toString() == tier)
      .firstOrNull;

  Future<void> _edit(PlanDefinition plan) async {
    final current = _record(plan.tier);
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _PlanPriceDialog(plan: plan, initial: current),
    );
    if (result == null) return;
    try {
      if (current == null) {
        await widget.api.createEntity('SubscriptionPlan', result);
      } else {
        await widget.api.updateEntity('SubscriptionPlan', current['id'].toString(), result);
      }
      if (mounted) showSuccess(context, 'Preço do plano atualizado. Novas cobranças já usarão este valor.');
      await _load();
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(children: [
                Icon(Icons.sell_outlined),
                SizedBox(width: 10),
                Expanded(child: Text('Preços e promoções dos planos', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
              ]),
              const SizedBox(height: 6),
              Text('Defina o valor mensal, desconto percentual ou fixo. As alterações valem para as próximas cobranças PIX.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 14),
              if (_loading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())) else
                ...PlanCatalog.all.values.where((plan) => plan.tier != 'free').map((plan) {
                  final data = _record(plan.tier);
                  final price = asDouble(data?['monthly_price'] ?? plan.monthlyPrice);
                  final percent = asDouble(data?['discount_percent']);
                  final fixed = asDouble(data?['discount_value']);
                  final discount = (price * percent / 100 + fixed).clamp(0, price);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
                      title: Text(plan.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text('Tabela: ${formatMoney(price)} · Desconto: ${discount > 0 ? formatMoney(discount) : 'nenhum'} · Cobrar: ${formatMoney(price - discount)}'),
                      trailing: OutlinedButton(onPressed: () => _edit(plan), child: const Text('Editar')),
                    ),
                  );
                }),
            ],
          ),
        ),
      );
}

class _PlanPriceDialog extends StatefulWidget {
  const _PlanPriceDialog({required this.plan, this.initial});
  final PlanDefinition plan;
  final Map<String, dynamic>? initial;
  @override
  State<_PlanPriceDialog> createState() => _PlanPriceDialogState();
}

class _PlanPriceDialogState extends State<_PlanPriceDialog> {
  late final TextEditingController _price;
  late final TextEditingController _percent;
  late final TextEditingController _fixed;
  late final TextEditingController _label;
  bool _active = true;
  @override
  void initState() { super.initState(); final data = widget.initial; _price = TextEditingController(text: '${data?['monthly_price'] ?? widget.plan.monthlyPrice}'); _percent = TextEditingController(text: '${data?['discount_percent'] ?? 0}'); _fixed = TextEditingController(text: '${data?['discount_value'] ?? 0}'); _label = TextEditingController(text: data?['discount_label']?.toString() ?? ''); _active = data?['active'] != false; }
  @override
  void dispose() { _price.dispose(); _percent.dispose(); _fixed.dispose(); _label.dispose(); super.dispose(); }
  double number(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.')) ?? 0;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Preço — ${widget.plan.name}'),
    content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
      TextField(controller: _price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor mensal', prefixText: 'R\$ ')),
      const SizedBox(height: 12),
      TextField(controller: _percent, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Desconto percentual', suffixText: '%')),
      const SizedBox(height: 12),
      TextField(controller: _fixed, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Desconto fixo', prefixText: 'R\$ ')),
      const SizedBox(height: 12),
      TextField(controller: _label, decoration: const InputDecoration(labelText: 'Nome da promoção (opcional)')),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Plano disponível para contratação'), value: _active, onChanged: (value) => setState(() => _active = value)),
    ])),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')), FilledButton(onPressed: number(_price) <= 0 ? null : () => Navigator.pop(context, {'tier': widget.plan.tier, 'monthly_price': number(_price), 'discount_percent': number(_percent), 'discount_value': number(_fixed), 'discount_label': _label.text.trim(), 'active': _active}), child: const Text('Salvar'))],
  );
}
