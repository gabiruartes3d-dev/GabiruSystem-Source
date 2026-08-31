import 'package:flutter/material.dart';

import '../core/app_controller.dart';
import '../core/calculations.dart';
import '../widgets/brand_logo.dart';
import '../widgets/feedback.dart';

class CompanySetupScreen extends StatefulWidget {
  const CompanySetupScreen({super.key, required this.controller});
  final AppController controller;

  @override
  State<CompanySetupScreen> createState() => _CompanySetupScreenState();
}

class _CompanySetupScreenState extends State<CompanySetupScreen> {
  final _name = TextEditingController();
  final _hourlyRate = TextEditingController(
    text: defaultCompanyHourlyRate.toStringAsFixed(2),
  );
  bool _loading = false;

  @override
  void dispose() {
    _name.dispose();
    _hourlyRate.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().length < 2) {
      showError(context, 'Informe o nome da sua empresa.');
      return;
    }
    setState(() => _loading = true);
    try {
      await widget.controller.setupCompany(
        _name.text,
        hourlyRate: companyHourlyRate({'hourly_rate': _hourlyRate.text}),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                const BrandLogo(height: 60),
                const SizedBox(height: 28),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(30),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Icon(
                          Icons.business_outlined,
                          size: 46,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'Configure sua empresa',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Esse nome aparecerá nos seus cadastros, orçamentos e relatórios.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 26),
                        TextField(
                          controller: _name,
                          autofocus: true,
                          decoration: const InputDecoration(
                            labelText: 'Nome da empresa',
                            prefixIcon: Icon(Icons.store_outlined),
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _hourlyRate,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Valor da hora de trabalho',
                            helperText:
                                'Usado para calcular a mão de obra dos produtos.',
                            prefixText: 'R\$ ',
                            suffixText: '/hora',
                          ),
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _loading ? null : _submit,
                          child: _loading
                              ? const CircularProgressIndicator()
                              : const Text('Continuar'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: _loading ? null : widget.controller.logout,
                  icon: const Icon(Icons.logout),
                  label: const Text('Sair da conta'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
