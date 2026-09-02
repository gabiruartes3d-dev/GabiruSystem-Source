import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/biometric_auth_service.dart';
import '../services/app_update_service.dart';
import '../services/entitlement_service.dart';
import '../services/notification_service.dart';
import '../offline/local_database.dart';
import 'calculations.dart';
import 'api_client.dart';
import 'formatters.dart';
import 'plan_catalog.dart';

class AppController extends ChangeNotifier {
  AppController(
    this.api, {
    BiometricAuthService? biometricAuth,
    EntitlementService? entitlementService,
    NotificationService? notificationService,
    AppUpdateService? appUpdateService,
  }) : _biometricAuth = biometricAuth ?? BiometricAuthService(),
       entitlements = entitlementService ?? EntitlementService(),
       notifications = notificationService ?? NotificationService(api),
       updates = appUpdateService ?? AppUpdateService(api);

  static const _themeKey = 'gabiru_dark_mode';
  static const _biometricEnabledKey = 'gabiru_biometric_enabled';
  static const _biometricEmailKey = 'gabiru_biometric_email';

  final ApiClient api;
  final BiometricAuthService _biometricAuth;
  final EntitlementService entitlements;
  final NotificationService notifications;
  final AppUpdateService updates;
  bool initializing = true;
  bool darkMode = false;
  bool biometricAvailable = false;
  bool biometricEnabled = false;
  bool requiresBiometricUnlock = false;
  String? biometricEmail;
  Map<String, dynamic>? user;
  Map<String, Map<String, dynamic>> _planPrices = {};
  Map<String, dynamic>? company;

  bool get isAuthenticated => user != null;
  bool get isAdmin => user?['role'] == 'admin';
  bool get isSaasOwner => user?['donoDoSAAS'] == true;
  bool get canFormatStore {
    final userId = user?['id']?.toString();
    final creatorId = company?['created_by_id']?.toString();
    return company != null &&
        (isSaasOwner || (userId?.isNotEmpty == true && creatorId == userId));
  }

  String get planTier =>
      PlanCatalog.normalize(company?['plan_tier']?.toString());
  PlanDefinition planFor(String? tier) {
    final base = PlanCatalog.get(tier);
    final price = _planPrices[base.tier];
    final finalPrice = asDouble(price?['finalPrice'] ?? price?['final_price']);
    if (finalPrice <= 0 && base.monthlyPrice > 0) return base;
    return PlanDefinition(
      tier: base.tier,
      name: base.name,
      description: base.description,
      monthlyPrice: finalPrice,
      maxUsers: base.maxUsers,
      features: base.features,
      highlights: base.highlights,
      entityLimits: base.entityLimits,
    );
  }
  List<PlanDefinition> get availablePlans => PlanCatalog.all.values
      .where((plan) => _planPrices[plan.tier]?['available'] != false)
      .map((plan) => planFor(plan.tier))
      .toList();
  String? planDiscountLabel(String tier) =>
      _planPrices[tier]?['discountLabel']?.toString() ??
      _planPrices[tier]?['discount_label']?.toString();
  PlanDefinition get currentPlan =>
      isSaasOwner ? planFor('enterprise') : planFor(planTier);
  bool canUsePlanFeature(String feature) =>
      isSaasOwner || currentPlan.has(feature);
  bool get hasPremiumFeatures =>
      canUsePlanFeature(PlanFeature.localOfflineMode);
  bool get canUseLocalDataMode => entitlements.localOfflineMode;
  bool get needsCompany => isAuthenticated && user?['company_id'] == null;
  bool get canLoginWithBiometrics =>
      requiresBiometricUnlock &&
      biometricEnabled &&
      biometricAvailable &&
      api.hasToken;

  Future<void> bootstrap() async {
    await api.initialize();
    await notifications.initialize();
    await updates.initialize();
    await entitlements.initialize();
    if (api.dataMode == DataMode.localOnly && !entitlements.localOfflineMode) {
      await api.setDataMode(DataMode.onlineSync);
    }
    final preferences = await SharedPreferences.getInstance();
    darkMode = preferences.getBool(_themeKey) ?? false;
    biometricEnabled = preferences.getBool(_biometricEnabledKey) ?? false;
    biometricEmail = preferences.getString(_biometricEmailKey);
    await refreshBiometricAvailability(notify: false);
    await api.restoreToken();
    if (api.hasToken) {
      if (biometricEnabled && biometricAvailable) {
        requiresBiometricUnlock = true;
      } else {
        await _restoreSessionWithoutBiometrics();
      }
    }
    initializing = false;
    notifyListeners();
  }

  Future<void> _restoreSessionWithoutBiometrics() async {
    try {
      await refreshSession();
    } on ApiException catch (error) {
      if (error.statusCode == 401) await api.setToken(null);
    } catch (_) {
      // A tela de login continua disponível quando a API está offline.
    }
  }

  Future<void> refreshBiometricAvailability({bool notify = true}) async {
    biometricAvailable = await _biometricAuth.isAvailable();
    if (notify) notifyListeners();
  }

  Future<void> refreshSession() async {
    user = await api.me();
    await api.configureIdentity(
      userId: user?['id']?.toString() ?? user?['email']?.toString() ?? 'user',
      companyId: user?['company_id']?.toString(),
    );
    await notifications.configureIdentity(
      user?['id']?.toString() ?? user?['email']?.toString() ?? 'user',
    );
    await _loadCompany();
    await _loadPlanPrices();
    if (hasPremiumFeatures && api.isOnline) {
      try {
        await entitlements.refresh(api);
      } catch (_) {
        // Uma licença assinada ainda válida continua utilizável quando o
        // servidor de licenças estiver temporariamente indisponível.
      }
    }
    notifyListeners();
  }

  Future<void> _loadPlanPrices() async {
    try {
      final plans = await api.saasPlans();
      _planPrices = {
        for (final plan in plans) plan['tier'].toString(): plan,
      };
    } catch (_) {
      // Enquanto estiver offline, o catálogo padrão continua disponível.
    }
  }

  Future<void> _loadCompany() async {
    final companyId = user?['company_id']?.toString();
    if (companyId == null || companyId.isEmpty) {
      company = null;
      return;
    }
    try {
      company = await api.getEntity('Company', companyId);
    } on ApiException catch (error) {
      if (error.statusCode != 404) rethrow;
      company = null;
    }
  }

  Future<bool> login(
    String email,
    String password, {
    bool enableBiometrics = false,
  }) async {
    await api.login(email.trim(), password);
    var activated = false;
    if (enableBiometrics && biometricAvailable) {
      try {
        activated = await _biometricAuth.authenticate(
          reason:
              'Confirme sua digital para ativar o acesso rápido ao Gabiru System.',
        );
      } catch (_) {
        // O login por senha continua válido mesmo se o usuário cancelar ou se
        // o Android interromper a configuração biométrica.
        activated = false;
      }
    }
    await _saveBiometricPreference(
      enabled: activated,
      email: activated ? email.trim() : null,
    );
    requiresBiometricUnlock = false;
    await refreshSession();
    return activated;
  }

  Future<bool> loginWithBiometrics() async {
    if (!canLoginWithBiometrics) {
      throw StateError(
        'O acesso por digital ainda não está disponível neste aparelho.',
      );
    }
    final authenticated = await _biometricAuth.authenticate(
      reason: 'Use sua digital para entrar no Gabiru System.',
    );
    if (!authenticated) return false;

    try {
      await refreshSession();
      requiresBiometricUnlock = false;
      notifyListeners();
      return true;
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
        await api.setToken(null);
        await _saveBiometricPreference(enabled: false);
        requiresBiometricUnlock = false;
        notifyListeners();
        throw StateError(
          'Sua sessão expirou. Entre com e-mail e senha para ativar a digital novamente.',
        );
      }
      rethrow;
    }
  }

  Future<bool> enableBiometricLogin() async {
    await refreshBiometricAvailability(notify: false);
    if (!biometricAvailable || !isAuthenticated || !api.hasToken) {
      throw StateError(
        'A digital não está disponível ou não existe uma sessão válida neste aparelho.',
      );
    }
    final authenticated = await _biometricAuth.authenticate(
      reason:
          'Confirme sua digital para ativar o acesso rápido ao Gabiru System.',
    );
    if (!authenticated) return false;
    await _saveBiometricPreference(
      enabled: true,
      email: user?['email']?.toString(),
    );
    notifyListeners();
    return true;
  }

  Future<void> disableBiometricLogin() async {
    await _saveBiometricPreference(enabled: false);
    requiresBiometricUnlock = false;
    notifyListeners();
  }

  Future<void> _saveBiometricPreference({
    required bool enabled,
    String? email,
  }) async {
    biometricEnabled = enabled;
    biometricEmail = enabled ? email : null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_biometricEnabledKey, enabled);
    if (enabled && email?.isNotEmpty == true) {
      await preferences.setString(_biometricEmailKey, email!);
    } else {
      await preferences.remove(_biometricEmailKey);
    }
  }

  Future<void> handleOAuthCallback(Uri uri) async {
    final isAndroidGoogleCallback =
        uri.scheme == 'gabirusystem' &&
        uri.host == 'oauth' &&
        uri.path == '/callback';
    if (!isAndroidGoogleCallback) return;

    final ticket = uri.queryParameters['oauth_ticket'];
    if (ticket == null || ticket.isEmpty) return;
    await api.exchangeOAuthTicket(ticket);
    await refreshSession();
  }

  Future<Map<String, dynamic>> register(String email, String password) =>
      api.register(email.trim(), password);

  Future<void> verifyOtp(String email, String code) async {
    await api.verifyOtp(email.trim(), code.trim());
    await refreshSession();
  }

  Future<void> setupCompany(
    String name, {
    double hourlyRate = defaultCompanyHourlyRate,
  }) async {
    final created = await api.createEntity('Company', {
      'name': name.trim(),
      'hourly_rate': round2(hourlyRate),
      'default_margin': 30,
    });
    user = await api.updateMe({'company_id': created['id']});
    company = created;
    await api.configureIdentity(
      userId: user?['id']?.toString() ?? user?['email']?.toString() ?? 'user',
      companyId: created['id']?.toString(),
    );
    await notifications.configureIdentity(
      user?['id']?.toString() ?? user?['email']?.toString() ?? 'user',
    );
    notifyListeners();
  }

  Future<Map<String, dynamic>> formatStore() async {
    final companyId = company?['id']?.toString();
    if (companyId == null || companyId.isEmpty) {
      throw StateError('Nenhuma loja está configurada para esta conta.');
    }
    if (!canFormatStore) {
      throw StateError(
        'Somente o responsável que criou a loja pode formatar o sistema.',
      );
    }

    final result = await api.formatStore(
      companyId: companyId,
      confirmation: 'FORMATAR',
    );
    final responseUser = result['user'];
    if (responseUser is! Map) {
      throw StateError('A API não confirmou o reinício da loja.');
    }
    user = Map<String, dynamic>.from(responseUser);
    company = null;
    await entitlements.clearLicense();
    await notifications.resetForFirstUse();
    await api.configureIdentity(
      userId: user?['id']?.toString() ?? user?['email']?.toString() ?? 'user',
      companyId: null,
    );
    notifyListeners();
    return result;
  }

  Future<void> updateProfile(String fullName) async {
    user = await api.updateMe({'full_name': fullName.trim()});
    notifyListeners();
  }

  Future<void> updateCompany(Map<String, dynamic> values) async {
    final id = company?['id']?.toString();
    if (id == null) return;
    company = await api.updateEntity('Company', id, values);
    if (values.containsKey('hourly_rate')) {
      final hourlyRate = companyHourlyRate(company);
      final products = await api.list('Product');
      for (final product in products) {
        final productId = product['id']?.toString();
        if (productId == null || productId.isEmpty) continue;
        await api.updateEntity(
          'Product',
          productId,
          repriceProductForHourlyRate(product, hourlyRate),
        );
      }
    }
    notifyListeners();
  }

  Future<void> logout() async {
    await api.logout();
    await _saveBiometricPreference(enabled: false);
    requiresBiometricUnlock = false;
    user = null;
    company = null;
    notifyListeners();
  }

  Future<void> toggleTheme(bool value) async {
    darkMode = value;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_themeKey, value);
    notifyListeners();
  }

  Future<int> changeDataMode(
    DataMode mode, {
    bool copyCachedData = false,
    DataMergeStrategy? mergeStrategy,
  }) async {
    if (mode == DataMode.localOnly && !canUseLocalDataMode) {
      if (!hasPremiumFeatures) {
        throw StateError(
          'Modo Local é um recurso disponível em um plano específico.',
        );
      }
      if (!api.isOnline) {
        throw StateError(
          'Conecte-se à internet uma vez para ativar a licença deste aparelho.',
        );
      }
      await entitlements.refresh(api);
      if (!entitlements.localOfflineMode) {
        throw StateError('Não foi possível validar a licença Premium.');
      }
    }
    final copied =
        mode == DataMode.onlineSync &&
            api.dataMode == DataMode.localOnly &&
            mergeStrategy != null
        ? (await api.migrateLocalDataToOnline(mergeStrategy)).imported
        : await api.setDataMode(mode, copyCachedData: copyCachedData);
    notifyListeners();
    return copied;
  }
}
