import 'package:flutter/material.dart';
import '../core/api_client.dart';
import 'shopee/shopee_api.dart';
import 'shopee/shopee_screen.dart';

/// Único registro de opções experimentais. Novos provedores entram aqui.
class ExperimentalOption {
  const ExperimentalOption(this.label, this.route, this.icon, this.builder);
  final String label;
  final String route;
  final IconData icon;
  final Widget Function() builder;
}

Future<List<ExperimentalOption>> loadExperimentalOptions(ApiClient api) async {
  try {
    if (!await ShopeeApi(api).enabled()) return const [];
    return [
      ExperimentalOption(
        'Integração Shopee',
        '/development/shopee',
        Icons.science_outlined,
        () => ShopeeScreen(api: api),
      ),
    ];
  } catch (_) {
    // Descoberta opcional não interfere no login, catálogo ou menu principal.
    return const [];
  }
}

Map<String, WidgetBuilder> experimentalRoutes(ApiClient api) => {
  '/development': (_) => _DevelopmentScreen(api: api),
  for (final entry in const {
    '': 0,
    '/settings': 1,
    '/products': 2,
    '/logs': 3,
  }.entries)
    '/development/shopee${entry.key}': (_) => Scaffold(
      appBar: AppBar(title: const Text('Integração Shopee')),
      body: ShopeeScreen(api: api, initialSection: entry.value),
    ),
};

class _DevelopmentScreen extends StatelessWidget {
  const _DevelopmentScreen({required this.api});
  final ApiClient api;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Opções em desenvolvimento')),
    body: FutureBuilder<List<ExperimentalOption>>(
      future: loadExperimentalOptions(api),
      builder: (context, snapshot) => ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Funcionalidades experimentais'),
          const SizedBox(height: 16),
          if (!snapshot.hasData)
            const LinearProgressIndicator()
          else if (snapshot.data!.isEmpty)
            const Text('Nenhuma opção experimental disponível.')
          else
            for (final option in snapshot.data!)
              Card(
                child: ListTile(
                  leading: Icon(option.icon),
                  title: Text(option.label),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pushNamed(context, option.route),
                ),
              ),
        ],
      ),
    ),
  );
}
