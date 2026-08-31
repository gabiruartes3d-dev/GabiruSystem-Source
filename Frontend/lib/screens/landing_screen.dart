import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_controller.dart';
import '../widgets/brand_logo.dart';

class LandingScreen extends StatefulWidget {
  const LandingScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<LandingScreen> createState() => _LandingScreenState();
}

class _LandingScreenState extends State<LandingScreen> {
  final _featuresKey = GlobalKey();
  final _plansKey = GlobalKey();
  final _aboutKey = GlobalKey();

  void _scrollTo(GlobalKey key) {
    final target = key.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        alignment: .05,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            toolbarHeight: 64,
            backgroundColor: colors.surface.withValues(alpha: .94),
            titleSpacing: 24,
            title: const BrandLogo(height: 36),
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1),
            ),
            actions: [
              if (MediaQuery.sizeOf(context).width >= 760) ...[
                TextButton(
                  onPressed: () => _scrollTo(_featuresKey),
                  child: const Text('Recursos'),
                ),
                TextButton(
                  onPressed: () => _scrollTo(_plansKey),
                  child: const Text('Planos'),
                ),
                TextButton(
                  onPressed: () => _scrollTo(_aboutKey),
                  child: const Text('Sobre'),
                ),
                const SizedBox(width: 24),
                TextButton(
                  onPressed: () => Navigator.pushNamed(context, '/login'),
                  child: const Text('Entrar'),
                ),
                const SizedBox(width: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: FilledButton(
                    onPressed: () => Navigator.pushNamed(context, '/register'),
                    child: const Text('Cadastrar'),
                  ),
                ),
                const SizedBox(width: 24),
              ] else ...[
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'features') _scrollTo(_featuresKey);
                    if (value == 'plans') _scrollTo(_plansKey);
                    if (value == 'about') _scrollTo(_aboutKey);
                    if (value == 'login') {
                      Navigator.pushNamed(context, '/login');
                    }
                    if (value == 'register') {
                      Navigator.pushNamed(context, '/register');
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'features', child: Text('Recursos')),
                    PopupMenuItem(value: 'plans', child: Text('Planos')),
                    PopupMenuItem(value: 'about', child: Text('Sobre')),
                    PopupMenuDivider(),
                    PopupMenuItem(value: 'login', child: Text('Entrar')),
                    PopupMenuItem(value: 'register', child: Text('Cadastrar')),
                  ],
                ),
                const SizedBox(width: 12),
              ],
            ],
          ),
          SliverToBoxAdapter(child: _Hero(controller: widget.controller)),
          SliverToBoxAdapter(key: _featuresKey, child: const _Features()),
          SliverToBoxAdapter(key: _plansKey, child: const _Pricing()),
          SliverToBoxAdapter(
            key: _aboutKey,
            child: _Footer(
              onFeatures: () => _scrollTo(_featuresKey),
              onPlans: () => _scrollTo(_plansKey),
            ),
          ),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Container(
      padding: EdgeInsets.fromLTRB(
        24,
        width >= 700 ? 76 : 56,
        24,
        width >= 700 ? 92 : 64,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Theme.of(context).colorScheme.primary.withValues(alpha: .05),
            Theme.of(context).colorScheme.surface,
          ],
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardTheme.color,
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.all_inbox_outlined, size: 15),
                    SizedBox(width: 7),
                    Text(
                      'ERP para impressão 3D',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Gestão completa para sua\nempresa de impressão 3D',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: width >= 960
                      ? 56
                      : width >= 600
                      ? 44
                      : 36,
                  fontWeight: FontWeight.w800,
                  height: 1.08,
                  letterSpacing: -1.5,
                ),
              ),
              const SizedBox(height: 22),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: Text(
                  'O GABIRU ARTES 3D é o sistema all-in-one que une produção, custos, estoque e finanças em um só lugar. Automatize cálculos, acompanhe ordens e tome decisões com dados reais.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: width >= 600 ? 18 : 16,
                    height: 1.55,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  FilledButton.icon(
                    onPressed: () => Navigator.pushNamed(context, '/register'),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: const Text('Começar grátis'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      final state = context
                          .findAncestorStateOfType<_LandingScreenState>();
                      if (state != null) state._scrollTo(state._plansKey);
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text('Ver planos'),
                  ),
                ],
              ),
              const SizedBox(height: 26),
              const Wrap(
                alignment: WrapAlignment.center,
                spacing: 22,
                runSpacing: 9,
                children: [
                  _Highlight('Controle de produção em tempo real'),
                  _Highlight('Cálculo automático de custos'),
                  _Highlight('Gestão financeira integrada'),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Highlight extends StatelessWidget {
  const _Highlight(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.check_circle_outline, size: 17, color: Colors.green),
      const SizedBox(width: 6),
      Text(
        text,
        style: TextStyle(
          fontSize: 13,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );
}

class _Features extends StatelessWidget {
  const _Features();

  static const items = [
    (
      Icons.factory_outlined,
      'Produção',
      'Kanban de ordens de produção com drag-and-drop, controle de status e prioridades.',
    ),
    (
      Icons.calculate_outlined,
      'Cálculo de Custos',
      'Precificação automática com material, energia, mão de obra e depreciação.',
    ),
    (
      Icons.inventory_2_outlined,
      'Estoque',
      'Controle de filamentos, insumos e peças com alertas de estoque mínimo.',
    ),
    (
      Icons.account_balance_wallet_outlined,
      'Financeiro',
      'Contas a pagar e receber, fluxo de caixa e relatórios financeiros.',
    ),
    (
      Icons.receipt_long_outlined,
      'Orçamentos',
      'Crie orçamentos profissionais e converta em ordens de produção.',
    ),
    (
      Icons.bar_chart_outlined,
      'Relatórios',
      'Dashboard com métricas, vendas, lucratividade e desempenho.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 86),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1280),
        child: Column(
          children: [
            const Text(
              'Tudo que você precisa em um só lugar',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: -.6,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Recursos pensados para otimizar cada etapa da sua operação de impressão 3D.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 48),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 960
                    ? 3
                    : constraints.maxWidth >= 560
                    ? 2
                    : 1;
                const gap = 18.0;
                final cardWidth =
                    (constraints.maxWidth - (columns - 1) * gap) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: items
                      .map(
                        (item) => SizedBox(
                          width: cardWidth,
                          height: 238,
                          child: Card(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: BorderSide(
                                color: Theme.of(
                                  context,
                                ).colorScheme.outlineVariant,
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 48,
                                    height: 48,
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: .1),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(item.$1, size: 24),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    item.$2,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    item.$3,
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 1.4,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
  );
}

class _Pricing extends StatelessWidget {
  const _Pricing();

  static const plans = [
    (
      'Gratuito',
      'Para começar a organizar sua operação',
      'R\$ 0',
      'Começar grátis',
      false,
      [
        '1 usuário',
        'Até 10 produtos',
        '1 impressora',
        'Controle de estoque',
        'Orçamentos básicos',
      ],
    ),
    (
      'Profissional',
      'Para empresas em crescimento',
      'R\$ 89',
      'Assinar Profissional',
      true,
      [
        'Até 5 usuários',
        'Produtos ilimitados',
        'Até 5 impressoras',
        'Cálculo avançado de custos',
        'Relatórios completos',
        'Suporte prioritário',
      ],
    ),
    (
      'Enterprise',
      'Para operações de grande porte',
      'R\$ 199',
      'Falar com vendas',
      false,
      [
        'Usuários ilimitados',
        'Tudo ilimitado',
        'Impressoras ilimitadas',
        'API e integrações',
        'Suporte dedicado',
        'White-label',
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF15171B)
        : const Color(0xFFFAFAFA);
    return ColoredBox(
      color: muted,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 86),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1180),
            child: Column(
              children: [
                const Text(
                  'Planos simples e transparentes',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.6,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Escolha o plano ideal para o tamanho da sua operação. Cancele quando quiser.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 48),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 900 ? 3 : 1;
                    const gap = 18.0;
                    final cardWidth = columns == 3
                        ? (constraints.maxWidth - 2 * gap) / 3
                        : math.min(constraints.maxWidth, 430.0);
                    return Wrap(
                      alignment: WrapAlignment.center,
                      spacing: gap,
                      runSpacing: 22,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: plans
                          .map(
                            (plan) => SizedBox(
                              width: cardWidth,
                              child: Transform.scale(
                                scale: plan.$5 && columns == 3 ? 1.035 : 1,
                                child: _PlanCard(plan: plan),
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
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan});

  final (String, String, String, String, bool, List<String>) plan;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    alignment: Alignment.topCenter,
    children: [
      Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: plan.$5
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                plan.$1,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                plan.$2,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    plan.$3,
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6, left: 4),
                    child: Text(
                      '/mês',
                      style: TextStyle(
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              plan.$5
                  ? FilledButton(
                      onPressed: () =>
                          Navigator.pushNamed(context, '/register'),
                      child: Text(plan.$4),
                    )
                  : OutlinedButton(
                      onPressed: () =>
                          Navigator.pushNamed(context, '/register'),
                      child: Text(plan.$4),
                    ),
              const SizedBox(height: 22),
              ...plan.$6.map(
                (feature) => Padding(
                  padding: const EdgeInsets.only(bottom: 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.check, color: Colors.green, size: 17),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          feature,
                          style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      if (plan.$5)
        Positioned(
          top: -13,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '★  Mais popular',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
    ],
  );
}

class _Footer extends StatelessWidget {
  const _Footer({required this.onFeatures, required this.onPlans});

  final VoidCallback onFeatures;
  final VoidCallback onPlans;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 42),
    decoration: BoxDecoration(
      border: Border(
        top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1280),
        child: Column(
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 28,
              runSpacing: 24,
              children: [
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    BrandLogo(height: 40),
                    SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'GABIRU ARTES 3D',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'ERP para impressão 3D',
                          style: TextStyle(fontSize: 11),
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: 22,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pushNamed(context, '/login'),
                      child: const Text('Entrar'),
                    ),
                    TextButton(
                      onPressed: () =>
                          Navigator.pushNamed(context, '/register'),
                      child: const Text('Cadastrar'),
                    ),
                    TextButton(
                      onPressed: onFeatures,
                      child: const Text('Recursos'),
                    ),
                    TextButton(onPressed: onPlans, child: const Text('Planos')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 26),
            const Divider(),
            const SizedBox(height: 22),
            Text(
              '© ${DateTime.now().year} GABIRU ARTES 3D. Todos os direitos reservados.',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
