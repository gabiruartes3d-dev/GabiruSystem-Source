import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../offline/local_database.dart';
import 'url_cleaner.dart';

class ApiException implements Exception {
  ApiException(this.message, this.statusCode, [this.data]);

  final String message;
  final int statusCode;
  final Object? data;

  @override
  String toString() => message;
}

class _EntityListCacheEntry {
  const _EntityListCacheEntry(this.items, this.expiresAt);

  final List<Map<String, dynamic>> items;
  final DateTime expiresAt;
}

class ApiClient extends ChangeNotifier {
  ApiClient({http.Client? client, LocalDatabase? localDatabase})
    : _client = client ?? http.Client(),
      local = localDatabase ?? LocalDatabase();

  static const _tokenKey = 'gabiru_access_token';
  static const _dataModeKey = 'gabiru_data_mode';
  static const _cachedUserKey = 'gabiru_cached_user';
  static const _entityListCacheDuration = Duration(seconds: 45);
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(migrateWithBackup: true),
  );
  static const configuredBaseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://mongoloide.azurewebsites.net',
  );

  final http.Client _client;
  final LocalDatabase local;
  String? _token;
  String _scope = 'anonymous';
  String _identity = '';
  DataMode _dataMode = DataMode.onlineSync;
  bool _online = true;
  bool _synchronizing = false;
  int _entityListCacheGeneration = 0;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  SyncSnapshot _sync = const SyncSnapshot();
  final Map<String, _EntityListCacheEntry> _entityListCache = {};
  final Map<String, Future<List<Map<String, dynamic>>>> _entityListRequests =
      {};

  String get baseUrl => configuredBaseUrl.replaceFirst(RegExp(r'/$'), '');
  bool get hasToken => _token?.isNotEmpty == true;
  bool get isOnline => _online;
  bool get synchronizing => _synchronizing;
  DataMode get dataMode => _dataMode;
  SyncSnapshot get sync => _sync;
  bool get _useSecureStorage =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> initialize() async {
    final preferences = await SharedPreferences.getInstance();
    _dataMode = preferences.getString(_dataModeKey) == DataMode.localOnly.name
        ? DataMode.localOnly
        : DataMode.onlineSync;
    await local.initialize();
    local.configure(scope: _scope, mode: _dataMode);
    final connectivity = Connectivity();
    try {
      _setConnectivity(await connectivity.checkConnectivity());
      _connectivitySubscription = connectivity.onConnectivityChanged.listen((
        results,
      ) {
        final wasOffline = !_online;
        _setConnectivity(results);
        if (wasOffline && _online && _dataMode == DataMode.onlineSync) {
          unawaited(synchronize());
        }
      });
    } catch (_) {
      // Plugins de plataforma não existem no runner de testes. As falhas de
      // rede continuam sendo tratadas centralmente pelas requisições.
      _online = true;
    }
    _refreshSyncSnapshot();
  }

  Future<void> configureIdentity({
    required String userId,
    String? companyId,
  }) async {
    final nextScope = companyId?.trim().isNotEmpty == true
        ? companyId!.trim()
        : userId.trim();
    final nextIdentity = userId.trim();
    final scopeChanged = _scope != nextScope;
    final identityChanged = _identity != nextIdentity;
    _scope = nextScope;
    _identity = nextIdentity;
    if (scopeChanged || identityChanged) _invalidateEntityLists();
    local.configure(scope: _scope, mode: _dataMode);
    _refreshSyncSnapshot();
    if ((scopeChanged || identityChanged) &&
        _online &&
        _dataMode == DataMode.onlineSync) {
      unawaited(synchronize());
    }
  }

  Future<int> setDataMode(DataMode mode, {bool copyCachedData = false}) async {
    final modeChanged = _dataMode != mode;
    if (!modeChanged && !(mode == DataMode.localOnly && copyCachedData)) {
      return 0;
    }
    var copied = 0;
    if (mode == DataMode.localOnly && copyCachedData) {
      copied = await local.copyOnlineDataToLocalOnly();
    }
    _dataMode = mode;
    if (modeChanged) _invalidateEntityLists();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_dataModeKey, mode.name);
    local.configure(scope: _scope, mode: mode);
    _refreshSyncSnapshot();
    notifyListeners();
    return copied;
  }

  DataImportPreview previewLocalOnlyMigration() =>
      local.previewLocalOnlyMigration();

  Future<DataMigrationResult> migrateLocalDataToOnline(
    DataMergeStrategy strategy,
  ) async {
    if (_dataMode != DataMode.localOnly) {
      throw StateError('A migração só pode começar no modo somente local.');
    }
    if (!_online) {
      throw StateError('Conecte-se à internet para migrar os dados à nuvem.');
    }
    final result = await local.migrateLocalOnlyToOnline(strategy);
    await setDataMode(DataMode.onlineSync);
    await synchronize();
    return result;
  }

  void _setConnectivity(List<ConnectivityResult> results) {
    _online = !results.contains(ConnectivityResult.none);
    _refreshSyncSnapshot(
      phase: !_online && _dataMode == DataMode.onlineSync
          ? SyncPhase.offline
          : null,
    );
    notifyListeners();
  }

  void _refreshSyncSnapshot({SyncPhase? phase, String? message}) {
    _sync = SyncSnapshot(
      phase:
          phase ??
          (_dataMode == DataMode.localOnly
              ? SyncPhase.idle
              : _online
              ? SyncPhase.idle
              : SyncPhase.offline),
      pending: local.pendingCount,
      conflicts: local.conflictCount,
      lastSync: DateTime.tryParse(
        local.metadata('last_sync')?.toString() ?? '',
      ),
      message: message,
    );
  }

  Future<void> restoreToken() async {
    final preferences = await SharedPreferences.getInstance();
    final oauthTicket = Uri.base.queryParameters['oauth_ticket'];
    if (oauthTicket != null && oauthTicket.isNotEmpty) {
      await exchangeOAuthTicket(oauthTicket);
      clearOAuthParametersFromAddressBar();
      return;
    }
    if (!_useSecureStorage) {
      _token = preferences.getString(_tokenKey);
      return;
    }

    try {
      _token = await _secureStorage.read(key: _tokenKey);
      final legacyToken = preferences.getString(_tokenKey);
      if ((_token == null || _token!.isEmpty) &&
          legacyToken?.isNotEmpty == true) {
        _token = legacyToken;
        await _secureStorage.write(key: _tokenKey, value: legacyToken);
      }
      await preferences.remove(_tokenKey);
    } catch (_) {
      _token = preferences.getString(_tokenKey);
    }
  }

  Future<void> setToken(String? token) async {
    _token = token;
    final preferences = await SharedPreferences.getInstance();
    if (_useSecureStorage) {
      try {
        if (token == null || token.isEmpty) {
          await _secureStorage.delete(key: _tokenKey);
        } else {
          await _secureStorage.write(key: _tokenKey, value: token);
        }
        await preferences.remove(_tokenKey);
        return;
      } catch (_) {
        // Em aparelhos sem KeyStore disponível, mantém a compatibilidade com
        // a preferência local para não impedir o acesso do usuário.
      }
    }
    if (token == null || token.isEmpty) {
      await preferences.remove(_tokenKey);
    } else {
      await preferences.setString(_tokenKey, token);
    }
  }

  Map<String, String> _headers({bool jsonBody = true}) => {
    if (jsonBody) 'Content-Type': 'application/json',
    if (hasToken) 'Authorization': 'Bearer $_token',
  };

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? body,
    Duration timeout = const Duration(seconds: 18),
  }) async {
    final uri = Uri.parse('$baseUrl$path');
    final encodedBody = body == null ? null : jsonEncode(body);
    late http.Response response;
    switch (method) {
      case 'POST':
        response = await _client
            .post(uri, headers: _headers(), body: encodedBody)
            .timeout(timeout);
        break;
      case 'PATCH':
        response = await _client
            .patch(uri, headers: _headers(), body: encodedBody)
            .timeout(timeout);
        break;
      case 'DELETE':
        response = await _client
            .delete(uri, headers: _headers())
            .timeout(timeout);
        break;
      default:
        response = await _client.get(uri, headers: _headers()).timeout(timeout);
    }
    return _decode(response);
  }

  dynamic _decode(http.Response response) {
    final content = utf8.decode(response.bodyBytes);
    dynamic data;
    if (content.isNotEmpty) {
      try {
        data = jsonDecode(content);
      } on FormatException {
        data = content;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final map = data is Map ? data : const {};
      throw ApiException(
        (map['message'] ?? map['error'] ?? 'Erro HTTP ${response.statusCode}')
            .toString(),
        response.statusCode,
        data,
      );
    }
    return data;
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    final result = Map<String, dynamic>.from(
      await request(
            '/api/auth/login',
            method: 'POST',
            body: {'email': email, 'password': password},
          )
          as Map,
    );
    await setToken(result['access_token']?.toString());
    return result;
  }

  Future<Map<String, dynamic>> register(String email, String password) async =>
      Map<String, dynamic>.from(
        await request(
              '/api/auth/register',
              method: 'POST',
              body: {'email': email, 'password': password},
            )
            as Map,
      );

  Future<Map<String, dynamic>> verifyOtp(String email, String code) async {
    final result = Map<String, dynamic>.from(
      await request(
            '/api/auth/verify-otp',
            method: 'POST',
            body: {'email': email, 'otpCode': code},
          )
          as Map,
    );
    await setToken(result['access_token']?.toString());
    return result;
  }

  Future<Map<String, dynamic>> resendOtp(String email) async =>
      Map<String, dynamic>.from(
        await request(
              '/api/auth/resend-otp',
              method: 'POST',
              body: {'email': email},
            )
            as Map,
      );

  Future<Map<String, dynamic>> me() async {
    final preferences = await SharedPreferences.getInstance();
    try {
      final result = Map<String, dynamic>.from(
        await request('/api/auth/me') as Map,
      );
      await preferences.setString(_cachedUserKey, jsonEncode(result));
      return result;
    } catch (error) {
      if (!_isRetryable(error)) rethrow;
      final cached = preferences.getString(_cachedUserKey);
      if (cached == null) rethrow;
      return Map<String, dynamic>.from(jsonDecode(cached) as Map);
    }
  }

  Future<Map<String, dynamic>> updateMe(Map<String, dynamic> values) async =>
      Map<String, dynamic>.from(
        await request('/api/auth/me', method: 'PATCH', body: values) as Map,
      );

  Future<Map<String, dynamic>> systemUsage() async =>
      Map<String, dynamic>.from(await request('/api/system/usage') as Map);

  Future<Map<String, dynamic>> asaasPaymentStatus() async =>
      Map<String, dynamic>.from(
        await request('/api/payments/asaas/status') as Map,
      );

  Future<List<Map<String, dynamic>>> saasPlans() async =>
      (await request('/api/saas/plans') as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

  Future<Map<String, dynamic>> createAsaasPixPayment(
    String planTier, {
    required String cpfCnpj,
  }) async => Map<String, dynamic>.from(
    await request(
          '/api/payments/asaas/pix',
          method: 'POST',
          body: {'planTier': planTier, 'cpfCnpj': cpfCnpj},
        )
        as Map,
  );

  Future<Map<String, dynamic>> cancelAsaasSubscription() async =>
      Map<String, dynamic>.from(
        await request('/api/payments/asaas/cancel', method: 'POST') as Map,
      );

  Future<Map<String, dynamic>> formatStore({
    required String companyId,
    required String confirmation,
  }) async {
    if (!_online) {
      throw StateError(
        'Conecte-se à internet para formatar a loja e apagar os arquivos do servidor.',
      );
    }
    if (_synchronizing) {
      throw StateError(
        'Aguarde a sincronização atual terminar antes de formatar a loja.',
      );
    }

    final previousScope = _scope;
    final result = Map<String, dynamic>.from(
      await request(
            '/api/store/format',
            method: 'POST',
            body: {'companyId': companyId, 'confirmation': confirmation},
            timeout: const Duration(minutes: 2),
          )
          as Map,
    );
    await local.clearScope(previousScope);
    if (_dataMode != DataMode.onlineSync) {
      await setDataMode(DataMode.onlineSync);
    } else {
      _refreshSyncSnapshot();
      notifyListeners();
    }
    final resetUser = result['user'];
    if (resetUser is Map) {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_cachedUserKey, jsonEncode(resetUser));
    }
    return result;
  }

  Future<Map<String, dynamic>> deleteSaasCompany(String companyId) async {
    if (_dataMode == DataMode.localOnly || !_online) {
      throw StateError(
        'Conecte-se à internet para excluir um cliente do SaaS com segurança.',
      );
    }
    final result = Map<String, dynamic>.from(
      await request(
            '/api/saas/companies/${Uri.encodeComponent(companyId)}',
            method: 'DELETE',
          )
          as Map,
    );
    await local.remove('Company', companyId);
    return result;
  }

  Future<void> logout() async {
    try {
      await request('/api/auth/logout', method: 'POST');
    } finally {
      await setToken(null);
      final preferences = await SharedPreferences.getInstance();
      await preferences.remove(_cachedUserKey);
    }
  }

  Future<Map<String, dynamic>> requestPasswordReset(String email) async =>
      Map<String, dynamic>.from(
        await request(
              '/api/auth/password/request',
              method: 'POST',
              body: {'email': email},
            )
            as Map,
      );

  Future<void> resetPassword(String token, String password) async {
    await request(
      '/api/auth/password/reset',
      method: 'POST',
      body: {'resetToken': token, 'newPassword': password},
    );
  }

  Future<Map<String, dynamic>> exchangeOAuthTicket(String ticket) async {
    final result = Map<String, dynamic>.from(
      await request(
            '/api/auth/oauth/exchange',
            method: 'POST',
            body: {'ticket': ticket},
          )
          as Map,
    );
    await setToken(result['access_token']?.toString());
    return result;
  }

  Uri googleLoginUri(String returnUrl, {bool android = false}) => Uri.parse(
    '$baseUrl/api/auth/oauth/google/start'
    '?returnUrl=${Uri.encodeQueryComponent(returnUrl)}'
    '${android ? '&client=android' : ''}',
  );

  Future<List<Map<String, dynamic>>> list(
    String entity, {
    String sort = '-created_date',
    int limit = 500,
    bool forceRefresh = false,
  }) async {
    final cached = _sortLocal(local.list(entity), sort).take(limit).toList();
    if (_dataMode == DataMode.localOnly) return cached;
    final path =
        '/api/entities/${Uri.encodeComponent(entity)}'
        '?sort=${Uri.encodeQueryComponent(sort)}&limit=$limit&skip=0';
    final generation = _entityListCacheGeneration;
    final requestKey = '$generation|$_identity|$_scope|$path';
    final remoteCache = _entityListCache[requestKey];
    if (!forceRefresh &&
        remoteCache != null &&
        remoteCache.expiresAt.isAfter(DateTime.now())) {
      return _mergeRemoteList(entity, remoteCache.items, cached, sort, limit);
    }

    final pending = _entityListRequests.putIfAbsent(
      requestKey,
      () => _requestEntityList(path),
    );
    try {
      final remote = await pending;
      if (generation == _entityListCacheGeneration) {
        _entityListCache[requestKey] = _EntityListCacheEntry(
          remote,
          DateTime.now().add(_entityListCacheDuration),
        );
      }
      return _mergeRemoteList(entity, remote, cached, sort, limit);
    } catch (error) {
      if (cached.isEmpty || !_isRetryable(error)) rethrow;
      _markOfflineError(error);
      return cached;
    } finally {
      if (identical(_entityListRequests[requestKey], pending)) {
        _entityListRequests.remove(requestKey);
      }
    }
  }

  Future<List<Map<String, dynamic>>> _requestEntityList(String path) async =>
      (await request(path) as List)
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();

  Future<List<Map<String, dynamic>>> _mergeRemoteList(
    String entity,
    List<Map<String, dynamic>> remote,
    List<Map<String, dynamic>> localRecords,
    String sort,
    int limit,
  ) async {
    final result = remote
        .map((record) => Map<String, dynamic>.from(record))
        .toList();
    final operations = local
        .operations()
        .where((operation) => operation['entity'] == entity)
        .toList();
    final deletedIds = operations
        .where((operation) => operation['operation'] == 'delete')
        .map((operation) => operation['record_id']?.toString())
        .toSet();
    result.removeWhere(
      (record) => deletedIds.contains(record['id']?.toString()),
    );
    for (final pending in localRecords.where(
      (record) => record['_pending_sync'] == true,
    )) {
      result.removeWhere(
        (record) => record['id']?.toString() == pending['id']?.toString(),
      );
      result.add(Map<String, dynamic>.from(pending));
    }
    await local.replaceAll(entity, result);
    return _sortLocal(result, sort).take(limit).toList();
  }

  void _invalidateEntityLists() {
    _entityListCacheGeneration++;
    _entityListCache.clear();
  }

  Future<Map<String, dynamic>> getEntity(String entity, String id) async {
    final cached = local.get(entity, id);
    if (_dataMode == DataMode.localOnly) {
      if (cached == null || cached['_deleted'] == true) {
        throw ApiException('Registro não encontrado.', 404);
      }
      return cached;
    }
    try {
      final result = Map<String, dynamic>.from(
        await request(
              '/api/entities/${Uri.encodeComponent(entity)}/${Uri.encodeComponent(id)}',
            )
            as Map,
      );
      await local.put(entity, result);
      return result;
    } catch (error) {
      if (cached == null || !_isRetryable(error)) rethrow;
      _markOfflineError(error);
      return cached;
    }
  }

  Future<Map<String, dynamic>> createEntity(
    String entity,
    Map<String, dynamic> values,
  ) async {
    final now = DateTime.now().toUtc().toIso8601String();
    final mutationId = LocalDatabase.randomLocalId();
    final localRecord = <String, dynamic>{
      ...values,
      'id': values['id']?.toString() ?? LocalDatabase.randomLocalId(),
      'created_date': values['created_date']?.toString() ?? now,
      'updated_date': now,
      'version': values['version'] ?? 0,
      '_client_mutation_id': mutationId,
      '_pending_sync': _dataMode == DataMode.onlineSync,
    };
    await local.put(entity, localRecord);
    _invalidateEntityLists();
    if (_dataMode == DataMode.localOnly) return localRecord;
    final operation = _newOperation(
      type: 'create',
      entity: entity,
      id: localRecord['id'].toString(),
      values: localRecord,
      mutationId: mutationId,
    );
    await local.enqueue(operation);
    return await _pushOperation(operation) ?? localRecord;
  }

  Future<Map<String, dynamic>> updateEntity(
    String entity,
    String id,
    Map<String, dynamic> values,
  ) async {
    final previous = local.get(entity, id) ?? <String, dynamic>{'id': id};
    final mutationId = LocalDatabase.randomLocalId();
    final localRecord = <String, dynamic>{
      ...previous,
      ...values,
      'id': id,
      'updated_date': DateTime.now().toUtc().toIso8601String(),
      '_client_mutation_id': mutationId,
      '_pending_sync': _dataMode == DataMode.onlineSync,
    };
    await local.put(entity, localRecord);
    _invalidateEntityLists();
    if (_dataMode == DataMode.localOnly) return localRecord;
    final operation = _newOperation(
      type: 'update',
      entity: entity,
      id: id,
      values: values,
      mutationId: mutationId,
      baseVersion: previous['version'],
    );
    await local.enqueue(operation);
    return await _pushOperation(operation) ?? localRecord;
  }

  Future<void> deleteEntity(String entity, String id) async {
    final previous = local.get(entity, id);
    await local.remove(entity, id);
    _invalidateEntityLists();
    if (_dataMode == DataMode.localOnly) return;
    final operation = _newOperation(
      type: 'delete',
      entity: entity,
      id: id,
      values: const {},
      mutationId: LocalDatabase.randomLocalId(),
      baseVersion: previous?['version'],
    );
    await local.enqueue(operation);
    await _pushOperation(operation);
  }

  Future<void> _syncCreditFinancialEntryLocally(
    Map<String, dynamic> order,
  ) async {
    final orderId = order['id']?.toString() ?? '';
    if (orderId.isEmpty) return;
    final entryId = 'sale-credit-$orderId';
    if (order['payment_method']?.toString() != 'fiado') {
      await local.remove('FinancialEntry', entryId);
      return;
    }

    final existing = local.get('FinancialEntry', entryId);
    final now = DateTime.now().toUtc().toIso8601String();
    final clientName = order['client_name']?.toString().trim();
    final orderNumber = order['order_number']?.toString().trim();
    final reference = orderNumber?.isNotEmpty == true
        ? orderNumber!
        : orderId
              .substring(0, orderId.length < 8 ? orderId.length : 8)
              .toUpperCase();
    final value = _numericValue(
      order['total_price'] ?? order['total_value'] ?? order['total'],
    );
    final entry = <String, dynamic>{
      ...?existing,
      'id': entryId,
      'type': 'receivable',
      'description':
          'Fiado - ${clientName?.isNotEmpty == true ? clientName : 'Cliente'} - Venda $reference',
      'category': 'Venda',
      'value': value,
      'due_date': order['credit_due_date'],
      'status': existing?['status']?.toString() ?? 'pending',
      'payment_method': 'fiado',
      'installments': 1,
      'order_id': orderId,
      'client_id': order['client_id'],
      'client_name': order['client_name'],
      'client_phone': order['client_phone'],
      'origin': 'sale_credit',
      'created_date': existing?['created_date']?.toString() ?? now,
      'updated_date': now,
      'version': existing?['version'] ?? 0,
      '_pending_sync': false,
    };
    await local.put('FinancialEntry', entry);
  }

  double _numericValue(Object? value) {
    if (value is num) return value.toDouble();
    final text = value?.toString().trim() ?? '';
    if (text.contains(',')) {
      return double.tryParse(text.replaceAll('.', '').replaceAll(',', '.')) ??
          0;
    }
    return double.tryParse(text) ?? 0;
  }

  Map<String, dynamic> _newOperation({
    required String type,
    required String entity,
    required String id,
    required Map<String, dynamic> values,
    required String mutationId,
    Object? baseVersion,
  }) => {
    'operation_id': mutationId,
    'operation': type,
    'entity': entity,
    'record_id': id,
    'values': values,
    'client_mutation_id': mutationId,
    'base_version': ?baseVersion,
    'created_at': DateTime.now().toUtc().toIso8601String(),
    'attempts': 0,
    'status': 'pending',
  };

  Future<Map<String, dynamic>?> _pushOperation(
    Map<String, dynamic> operation,
  ) async {
    if (!_online || _dataMode == DataMode.localOnly) {
      _refreshSyncSnapshot(phase: SyncPhase.offline);
      notifyListeners();
      return null;
    }
    final entity = operation['entity'].toString();
    _invalidateEntityLists();
    final id = operation['record_id'].toString();
    final type = operation['operation'].toString();
    final values = Map<String, dynamic>.from(
      operation['values'] as Map? ?? const {},
    );
    values['_client_mutation_id'] = operation['client_mutation_id'];
    if (operation['base_version'] != null) {
      values['_base_version'] = operation['base_version'];
    }
    try {
      Map<String, dynamic>? remote;
      if (type == 'create') {
        values['id'] = id;
        remote = Map<String, dynamic>.from(
          await request(
                '/api/entities/${Uri.encodeComponent(entity)}',
                method: 'POST',
                body: values,
              )
              as Map,
        );
      } else if (type == 'update') {
        remote = Map<String, dynamic>.from(
          await request(
                '/api/entities/${Uri.encodeComponent(entity)}/${Uri.encodeComponent(id)}',
                method: 'PATCH',
                body: values,
              )
              as Map,
        );
      } else {
        try {
          await request(
            '/api/entities/${Uri.encodeComponent(entity)}/${Uri.encodeComponent(id)}',
            method: 'DELETE',
          );
        } on ApiException catch (error) {
          // Excluir algo que o servidor já excluiu é sucesso idempotente. Isso
          // cobre a perda da resposta depois que a exclusão foi efetivada.
          if (error.statusCode != 404) rethrow;
        }
      }
      await local.removeOperation(operation['operation_id'].toString());
      if (remote != null) {
        remote.remove('_pending_sync');
        await local.put(entity, remote);
      }
      _refreshSyncSnapshot();
      notifyListeners();
      return remote;
    } on ApiException catch (error) {
      if (error.statusCode == 409) {
        operation['status'] = 'conflict';
        operation['server_record'] = error.data;
        operation['last_error'] = error.message;
        await local.updateOperation(operation);
        _refreshSyncSnapshot(
          phase: SyncPhase.conflict,
          message: 'Existe uma alteração que precisa ser revisada.',
        );
        notifyListeners();
        return null;
      }
      if (!_isRetryable(error)) {
        await local.removeOperation(operation['operation_id'].toString());
        _refreshSyncSnapshot(phase: SyncPhase.error, message: error.message);
        notifyListeners();
        rethrow;
      }
      await _markOperationRetry(operation, error);
      return null;
    } catch (error) {
      await _markOperationRetry(operation, error);
      return null;
    }
  }

  Future<void> _markOperationRetry(
    Map<String, dynamic> operation,
    Object error,
  ) async {
    operation['attempts'] = (operation['attempts'] as num? ?? 0).toInt() + 1;
    operation['last_error'] = error.toString();
    operation['status'] = 'pending';
    await local.updateOperation(operation);
    _markOfflineError(error);
  }

  void _markOfflineError(Object error) {
    _refreshSyncSnapshot(
      phase: _online ? SyncPhase.error : SyncPhase.offline,
      message: _online ? 'A sincronização será tentada novamente.' : null,
    );
    notifyListeners();
  }

  Future<void> synchronize() async {
    if (_synchronizing || !_online || _dataMode == DataMode.localOnly) return;
    _synchronizing = true;
    _refreshSyncSnapshot(phase: SyncPhase.syncing);
    notifyListeners();
    try {
      final pending = local
          .operations()
          .where((item) => item['status'] != 'conflict')
          .toList();
      for (final operation in pending) {
        await _pushOperation(operation);
      }
      final since = Uri.encodeQueryComponent(
        local.metadata('last_sync')?.toString() ??
            DateTime.fromMillisecondsSinceEpoch(0).toUtc().toIso8601String(),
      );
      final payload = Map<String, dynamic>.from(
        await request('/api/sync/changes?since=$since') as Map,
      );
      for (final raw in payload['items'] as List? ?? const []) {
        final change = Map<String, dynamic>.from(raw as Map);
        final entity = change['entity']?.toString() ?? '';
        final id = change['id']?.toString() ?? '';
        if (entity.isEmpty || id.isEmpty) continue;
        if (change['_deleted'] == true) {
          await local.remove(entity, id);
        } else {
          change.remove('entity');
          await local.put(entity, change);
        }
      }
      if ((payload['items'] as List? ?? const []).isNotEmpty) {
        _invalidateEntityLists();
      }
      final serverTime =
          payload['server_time']?.toString() ??
          DateTime.now().toUtc().toIso8601String();
      await local.setMetadata('last_sync', serverTime);
      _refreshSyncSnapshot(
        phase: local.conflictCount > 0 ? SyncPhase.conflict : SyncPhase.idle,
      );
    } catch (error) {
      _markOfflineError(error);
    } finally {
      _synchronizing = false;
      notifyListeners();
    }
  }

  List<Map<String, dynamic>> syncConflicts() => local
      .operations()
      .where((operation) => operation['status'] == 'conflict')
      .toList();

  List<Map<String, dynamic>> syncQueueOperations() => local.operations().map((
    operation,
  ) {
    final item = Map<String, dynamic>.from(operation);
    final entity = item['entity']?.toString() ?? '';
    final id = item['record_id']?.toString() ?? '';
    final record = entity.isEmpty || id.isEmpty ? null : local.get(entity, id);
    if (record != null) item['_local_record'] = record;
    return item;
  }).toList();

  Future<void> resolveConflict(
    String operationId, {
    required bool keepLocal,
  }) async {
    final operation = local
        .operations()
        .where((item) => item['operation_id'] == operationId)
        .firstOrNull;
    if (operation == null) return;
    final entity = operation['entity'].toString();
    final id = operation['record_id'].toString();
    if (keepLocal) {
      operation.remove('base_version');
      operation['status'] = 'pending';
      await local.updateOperation(operation);
      await _pushOperation(operation);
    } else {
      final server = operation['server_record'];
      if (server is Map) {
        final serverMap = Map<String, dynamic>.from(server);
        final record = serverMap['record'] is Map
            ? Map<String, dynamic>.from(serverMap['record'] as Map)
            : serverMap;
        await local.put(entity, record);
      } else {
        await local.remove(entity, id);
      }
      await local.removeOperation(operationId);
    }
    _refreshSyncSnapshot();
    notifyListeners();
  }

  bool _isRetryable(Object error) =>
      error is! ApiException ||
      error.statusCode >= 500 ||
      error.statusCode == 408;

  List<Map<String, dynamic>> _sortLocal(
    List<Map<String, dynamic>> records,
    String sort,
  ) {
    final descending = sort.startsWith('-');
    final field = sort.replaceFirst(RegExp(r'^[+-]'), '');
    records.sort((a, b) {
      final result = (a[field]?.toString() ?? '').compareTo(
        b[field]?.toString() ?? '',
      );
      return descending ? -result : result;
    });
    return records;
  }

  Future<String> upload(String fileName, Uint8List bytes) async {
    if (!_online || _dataMode == DataMode.localOnly) {
      throw ApiException(
        'O envio de imagens precisa de internet e do modo com sincronização.',
        503,
      );
    }
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/files'),
    );
    request.headers.addAll(_headers(jsonBody: false));
    request.files.add(
      http.MultipartFile.fromBytes('file', bytes, filename: fileName),
    );
    final streamed = await _client.send(request);
    final response = await http.Response.fromStream(streamed);
    final data = Map<String, dynamic>.from(_decode(response) as Map);
    return data['file_url']?.toString() ?? '';
  }

  Future<void> deleteUploadedFile(String fileUrl) async {
    if (!_online || _dataMode == DataMode.localOnly || fileUrl.trim().isEmpty) {
      return;
    }
    await request(
      '/api/files/delete',
      method: 'POST',
      body: {'file_url': fileUrl.trim()},
    );
  }

  Future<Map<String, dynamic>> optimizeExistingProductImages() async =>
      Map<String, dynamic>.from(
        await request('/api/products/optimize-existing-images', method: 'POST')
            as Map,
      );

  Future<Map<String, dynamic>> publishAppVersion({
    required String fileName,
    required Uint8List bytes,
    required String versionName,
    required int versionCode,
    required int minimumVersionCode,
    required String level,
    required bool mandatory,
    required List<String> releaseNotes,
  }) async {
    if (!_online || _dataMode == DataMode.localOnly) {
      throw ApiException(
        'Conecte-se à internet no modo sincronizado para publicar o APK.',
        503,
      );
    }
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/app/versions/publish'),
    );
    request.headers.addAll(_headers(jsonBody: false));
    request.fields.addAll({
      'versionName': versionName,
      'versionCode': '$versionCode',
      'minimumVersionCode': '$minimumVersionCode',
      'level': level,
      'mandatory': '$mandatory',
      'releaseNotes': jsonEncode(releaseNotes),
    });
    request.files.add(
      http.MultipartFile.fromBytes('apk', bytes, filename: fileName),
    );
    final streamed = await _client
        .send(request)
        .timeout(const Duration(minutes: 10));
    final response = await http.Response.fromStream(streamed);
    return Map<String, dynamic>.from(_decode(response) as Map);
  }

  @override
  void dispose() {
    _connectivitySubscription?.cancel();
    _client.close();
    super.dispose();
  }
}
