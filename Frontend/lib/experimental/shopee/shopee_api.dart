import '../../core/api_client.dart';
import '../../offline/local_database.dart';

/// Usa a sessão existente, mas nunca adiciona operações à fila offline.
class ShopeeApi {
  const ShopeeApi(this.api);
  final ApiClient api;
  static const _base = '/api/integrations/shopee';

  Future<bool> enabled() async {
    if (!api.hasToken || !api.isOnline || api.dataMode == DataMode.localOnly) {
      return false;
    }
    final result = await api.request('/api/experimental/features');
    return result is Map && result['shopeeIntegration'] == true;
  }

  Future<dynamic> request(String path, {String method = 'GET', Object? body}) {
    if (!api.isOnline || api.dataMode == DataMode.localOnly) {
      throw StateError(
        'A integração experimental precisa de conexão e do modo online.',
      );
    }
    return api.request('$_base$path', method: method, body: body);
  }

  Future<Map<String, dynamic>> settings() async =>
      Map<String, dynamic>.from(await request('/settings') as Map);
  Future<Map<String, dynamic>> products(int skip) async =>
      Map<String, dynamic>.from(await request('/products?skip=$skip') as Map);
  Future<Map<String, dynamic>> detail(String id) async =>
      Map<String, dynamic>.from(
        await request('/products/${Uri.encodeComponent(id)}') as Map,
      );
  Future<List<Map<String, dynamic>>> logs(int skip) async =>
      (await request('/logs?skip=$skip') as List)
          .map((value) => Map<String, dynamic>.from(value as Map))
          .toList();
  Future<void> saveSettings(Map<String, dynamic> settings) async {
    await request('/settings', method: 'PATCH', body: settings);
  }

  Future<void> saveDraft(String id, Map<String, dynamic> draft) async {
    await request(
      '/products/${Uri.encodeComponent(id)}/draft',
      method: 'POST',
      body: draft,
    );
  }
}

String shopeeError(Object error) {
  if (error is ApiException) {
    if (error.statusCode == 404) {
      return 'Integração desativada ou registro indisponível. Atualize esta área.';
    }
    if (error.statusCode == 401 || error.statusCode == 403) {
      return 'Sua conta não tem acesso a esta integração no momento.';
    }
    if (error.statusCode == 429) {
      return 'Muitas solicitações. Aguarde um minuto e tente novamente.';
    }
    return error.message;
  }
  if (error is StateError) return error.message.toString();
  return 'Não foi possível carregar a integração. Confira a conexão e tente novamente.';
}

String shopeeStatus(Object? value) => switch (value) {
  'configured' => 'Configurada',
  'connected' => 'Conectada',
  'error' => 'Erro',
  'published' => 'Publicado',
  'pending' => 'Pendente',
  'disabled' => 'Desativado',
  'not_published' => 'Não publicado',
  _ => 'Não configurada',
};
