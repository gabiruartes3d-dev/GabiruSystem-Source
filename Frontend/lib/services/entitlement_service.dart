import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';

class EntitlementService extends ChangeNotifier {
  static const _licenseKey = 'gabiru_offline_license_v1';
  static const _deviceKey = 'gabiru_device_id_v1';
  static const _secureStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(migrateWithBackup: true),
  );
  static const _modulus =
      'sckE3evajYuUaGs8e99j9CiZuHNQGQeP55ijubBLHrxw8SL5xII0EdVCH+Jft3EcL5QqxVndSSr+9Ybl4pR8uNl0QckETj13EVToSsjCs0YQY/klyvccpduj/RUd2CDDAD77lOyrlhovKCMOaZlLXwCkxW1voP4rfASq6G7ytoJ8flwcLWe2giugIi4pREW9pR2puUtZ96nK74Tv5B7nqUCuQn5zSFlMAxmw/Nxaukhi9FyyU/NeOkKRx9UzbT+arfGQe3HsqoWfe3pgJYthJZLCFdbXVB7ukhyQ17ctcTAICx0RxY7WmoKPcWi6+dtMNT6lA/bxnzZf86lRFoBmeQ==';
  static const _exponent = 'AQAB';

  String? _token;
  String? _deviceId;
  Map<String, dynamic>? _claims;

  bool get localOfflineMode =>
      _claims?['entitlements'] is List &&
      (_claims!['entitlements'] as List).contains('localOfflineMode') &&
      !isExpired;
  bool get isExpired {
    final expiry = DateTime.tryParse(_claims?['expires_at']?.toString() ?? '');
    return expiry == null || expiry.isBefore(DateTime.now().toUtc());
  }

  DateTime? get expiresAt =>
      DateTime.tryParse(_claims?['expires_at']?.toString() ?? '');
  String get deviceId => _deviceId ?? '';

  Future<void> initialize() async {
    _deviceId = await _read(_deviceKey);
    if (_deviceId == null || _deviceId!.isEmpty) {
      _deviceId = _randomId();
      await _write(_deviceKey, _deviceId!);
    }
    _token = await _read(_licenseKey);
    if (_token != null) _claims = await _verify(_token!);
    notifyListeners();
  }

  Future<bool> refresh(ApiClient api) async {
    final result = Map<String, dynamic>.from(
      await api.request(
            '/api/license/offline',
            method: 'POST',
            body: {'deviceId': deviceId},
          )
          as Map,
    );
    final token = result['license']?.toString();
    if (token == null || token.isEmpty) return false;
    final claims = await _verify(token);
    if (claims == null) {
      throw StateError('A licença recebida não possui uma assinatura válida.');
    }
    _token = token;
    _claims = claims;
    await _write(_licenseKey, token);
    notifyListeners();
    return localOfflineMode;
  }

  Future<void> clearLicense() async {
    _token = null;
    _claims = null;
    await _delete(_licenseKey);
    notifyListeners();
  }

  Future<Map<String, dynamic>?> _verify(String token) async {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final publicKey = RsaPublicKey(
        e: base64Decode(_exponent),
        n: base64Decode(_modulus),
      );
      final valid = await RsaSsaPkcs1v15.sha256().verify(
        utf8.encode('${parts[0]}.${parts[1]}'),
        signature: Signature(_base64UrlDecode(parts[2]), publicKey: publicKey),
      );
      if (!valid) return null;
      final claims = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(_base64UrlDecode(parts[1]))) as Map,
      );
      if (claims['device_id']?.toString() != deviceId) return null;
      return claims;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _read(String key) async {
    final preferences = await SharedPreferences.getInstance();
    if (!kIsWeb) {
      try {
        return await _secureStorage.read(key: key) ??
            preferences.getString(key);
      } catch (_) {}
    }
    return preferences.getString(key);
  }

  Future<void> _write(String key, String value) async {
    final preferences = await SharedPreferences.getInstance();
    if (!kIsWeb) {
      try {
        await _secureStorage.write(key: key, value: value);
        await preferences.remove(key);
        return;
      } catch (_) {}
    }
    await preferences.setString(key, value);
  }

  Future<void> _delete(String key) async {
    final preferences = await SharedPreferences.getInstance();
    if (!kIsWeb) {
      try {
        await _secureStorage.delete(key: key);
      } catch (_) {}
    }
    await preferences.remove(key);
  }

  List<int> _base64UrlDecode(String value) {
    final normalized = value.padRight(
      value.length + ((4 - value.length % 4) % 4),
      '=',
    );
    return base64Url.decode(normalized);
  }

  String _randomId() {
    final random = Random.secure();
    return List<int>.generate(
      16,
      (_) => random.nextInt(256),
    ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  }
}
