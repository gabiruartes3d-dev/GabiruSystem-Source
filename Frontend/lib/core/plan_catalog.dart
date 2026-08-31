class PlanFeature {
  static const orders = 'orders';
  static const production = 'production';
  static const financial = 'financial';
  static const vendors = 'vendors';
  static const kits = 'kits';
  static const marketplace = 'marketplace';
  static const reports = 'reports';
  static const audit = 'audit';
  static const localOfflineMode = 'localOfflineMode';
}

class PlanDefinition {
  const PlanDefinition({
    required this.tier,
    required this.name,
    required this.description,
    required this.monthlyPrice,
    required this.maxUsers,
    required this.features,
    required this.highlights,
    this.entityLimits = const {},
  });

  final String tier;
  final String name;
  final String description;
  final double monthlyPrice;
  final int? maxUsers;
  final Set<String> features;
  final List<String> highlights;
  final Map<String, int> entityLimits;

  bool has(String feature) => features.contains(feature);
}

class PlanCatalog {
  static const _starterFeatures = {
    PlanFeature.orders,
    PlanFeature.production,
    PlanFeature.financial,
    PlanFeature.vendors,
  };
  static const _proFeatures = {
    ..._starterFeatures,
    PlanFeature.kits,
    PlanFeature.marketplace,
    PlanFeature.reports,
    PlanFeature.audit,
    PlanFeature.localOfflineMode,
  };

  static const all = <String, PlanDefinition>{
    'free': PlanDefinition(
      tier: 'free',
      name: 'Gratuito',
      description: 'Para conhecer o sistema e organizar uma operação pequena.',
      monthlyPrice: 0,
      maxUsers: 1,
      features: {},
      entityLimits: {
        'Product': 10,
        'Client': 25,
        'Equipment': 1,
        'Printer': 1,
        'Quote': 30,
      },
      highlights: [
        '1 usuário',
        'Até 10 produtos e 25 clientes',
        '1 equipamento',
        'Até 30 orçamentos',
        'Estoque e cálculo de custos',
      ],
    ),
    'starter': PlanDefinition(
      tier: 'starter',
      name: 'Starter',
      description: 'Para quem começou a vender e precisa controlar a produção.',
      monthlyPrice: 49.90,
      maxUsers: 3,
      features: _starterFeatures,
      entityLimits: {
        'Product': 100,
        'Client': 250,
        'Equipment': 3,
        'Printer': 3,
        'Quote': 500,
        'CustomerOrder': 250,
        'Order': 250,
        'ProductionOrder': 250,
      },
      highlights: [
        'Até 3 usuários',
        '100 produtos, 250 clientes e 3 equipamentos',
        'Pedidos, vendas e ordens de produção',
        'Financeiro e vendedores',
        'Até 500 orçamentos',
      ],
    ),
    'pro': PlanDefinition(
      tier: 'pro',
      name: 'Profissional',
      description: 'Para empresas em crescimento e operações mais completas.',
      monthlyPrice: 99.90,
      maxUsers: 5,
      features: _proFeatures,
      entityLimits: {'Equipment': 5, 'Printer': 5},
      highlights: [
        'Até 5 usuários e 5 equipamentos',
        'Produtos, clientes e operações ilimitados',
        'Kits e taxas de marketplace',
        'Relatórios e auditoria',
        'Modo local/offline licenciado',
      ],
    ),
    'enterprise': PlanDefinition(
      tier: 'enterprise',
      name: 'Enterprise',
      description: 'Para operações grandes que não podem ter limites.',
      monthlyPrice: 249.90,
      maxUsers: null,
      features: _proFeatures,
      highlights: [
        'Usuários e equipamentos ilimitados',
        'Todos os recursos do Profissional',
        'Todos os cadastros ilimitados',
        'Operação completa sem limites de volume',
        'Atendimento comercial dedicado',
      ],
    ),
  };

  static String normalize(String? tier) {
    final value = tier?.toLowerCase();
    if (value == 'premium') return 'pro';
    return all.containsKey(value) ? value! : 'free';
  }

  static PlanDefinition get(String? tier) => all[normalize(tier)]!;
}
