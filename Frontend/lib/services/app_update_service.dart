import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api_client.dart';
import 'apk_update_platform_stub.dart'
    if (dart.library.io) 'apk_update_platform_io.dart';

enum AppUpdatePhase {
  idle,
  checking,
  available,
  downloading,
  validating,
  ready,
  permissionRequired,
  installing,
  current,
  error,
}

class AppVersionInfo {
  const AppVersionInfo({
    required this.versionName,
    required this.versionCode,
    required this.minimumVersionCode,
    required this.mandatory,
    required this.level,
    required this.apkUrl,
    required this.fileSize,
    required this.sha256,
    required this.releaseNotes,
    this.publishedAt,
  });

  final String versionName;
  final int versionCode;
  final int minimumVersionCode;
  final bool mandatory;
  final String level;
  final String apkUrl;
  final int fileSize;
  final String sha256;
  final List<String> releaseNotes;
  final DateTime? publishedAt;

  factory AppVersionInfo.fromMap(Map<String, dynamic> map) => AppVersionInfo(
    versionName:
        map['versionName']?.toString() ??
        map['latestVersion']?.toString() ??
        '',
    versionCode: int.tryParse('${map['versionCode']}') ?? 0,
    minimumVersionCode: int.tryParse('${map['minimumVersionCode']}') ?? 0,
    mandatory: map['mandatory'] == true,
    level:
        map['level']?.toString() ??
        (map['mandatory'] == true ? 'mandatory' : 'optional'),
    apkUrl: map['apkUrl']?.toString() ?? '',
    fileSize: int.tryParse('${map['fileSize']}') ?? 0,
    sha256: map['sha256']?.toString() ?? '',
    releaseNotes:
        (map['releaseNotes'] as List?)
            ?.map((item) => item.toString())
            .toList() ??
        const [],
    publishedAt: DateTime.tryParse(map['publishedAt']?.toString() ?? ''),
  );
}

class AppUpdateService extends ChangeNotifier {
  AppUpdateService(this.api, {ApkUpdatePlatform? platform})
    : _platform = platform ?? ApkUpdatePlatform();

  static const _lastCheckKey = 'gabiru_update_last_check';
  static const _downloadPathKey = 'gabiru_update_download_path';
  static const _downloadCodeKey = 'gabiru_update_download_code';
  static const _backgroundIdKey = 'gabiru_update_background_id';
  static const _backgroundCodeKey = 'gabiru_update_background_code';
  static const _logsKey = 'gabiru_update_logs';
  static const checkInterval = Duration(hours: 6);

  final ApiClient api;
  final ApkUpdatePlatform _platform;
  AppUpdatePhase phase = AppUpdatePhase.idle;
  AppVersionInfo? available;
  String installedVersion = '—';
  int installedVersionCode = 0;
  DateTime? lastCheck;
  int receivedBytes = 0;
  int totalBytes = 0;
  String? downloadedPath;
  String? error;
  Timer? _periodic;
  Timer? _downloadMonitor;
  int? _backgroundDownloadId;
  bool _pollingDownload = false;
  String downloadStatus = '';

  static const _playStoreDistribution = bool.fromEnvironment('PLAY_STORE');

  bool get supported =>
      !_playStoreDistribution &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;
  bool get hasUpdate =>
      available != null && available!.versionCode > installedVersionCode;
  bool get mandatory =>
      hasUpdate &&
      (available!.mandatory ||
          installedVersionCode < available!.minimumVersionCode);
  double get progress => totalBytes <= 0 ? 0 : receivedBytes / totalBytes;

  Future<void> initialize() async {
    // O catálogo contém APKs Android. A versão web é publicada pelo
    // navegador/GitHub Pages e não deve ser comparada a esse catálogo.
    if (!supported) {
      installedVersion = kIsWeb ? 'web' : 'gerenciada pela loja';
      installedVersionCode = 0;
      available = null;
      phase = AppUpdatePhase.current;
      notifyListeners();
      return;
    }
    try {
      final package = await PackageInfo.fromPlatform();
      installedVersion = package.version;
      installedVersionCode = int.tryParse(package.buildNumber) ?? 0;
    } catch (_) {
      installedVersion = 'desconhecida';
    }
    final preferences = await SharedPreferences.getInstance();
    lastCheck = DateTime.tryParse(preferences.getString(_lastCheckKey) ?? '');
    downloadedPath = preferences.getString(_downloadPathKey);
    _backgroundDownloadId = preferences.getInt(_backgroundIdKey);
    _periodic = Timer.periodic(checkInterval, (_) => unawaited(check()));
    // A primeira verificação acontece antes de liberar a navegação. Assim,
    // versões marcadas como obrigatórias não deixam o usuário entrar no app.
    if (api.isOnline) await check(force: true);
  }

  Future<AppVersionInfo?> check({bool force = false}) async {
    if (!supported) {
      available = null;
      phase = AppUpdatePhase.current;
      notifyListeners();
      return null;
    }
    if (!api.isOnline) return available;
    if (!force &&
        lastCheck != null &&
        DateTime.now().difference(lastCheck!) < checkInterval) {
      return available;
    }
    phase = AppUpdatePhase.checking;
    error = null;
    notifyListeners();
    try {
      final raw = await api.request('/api/app/version');
      lastCheck = DateTime.now();
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_lastCheckKey, lastCheck!.toIso8601String());
      if (raw is! Map) {
        available = null;
        phase = AppUpdatePhase.current;
        return null;
      }
      final info = AppVersionInfo.fromMap(Map<String, dynamic>.from(raw));
      if (info.versionCode < installedVersionCode) {
        throw StateError(
          'O servidor informou uma versão inferior à instalada.',
        );
      }
      if (info.versionCode == installedVersionCode) {
        available = null;
        phase = AppUpdatePhase.current;
        await _log('Aplicativo já atualizado');
        return null;
      }
      final uri = Uri.tryParse(info.apkUrl);
      if (uri == null || uri.scheme != 'https' || info.sha256.length != 64) {
        throw const FormatException(
          'Os dados da atualização no servidor são inválidos.',
        );
      }
      available = info;
      phase = AppUpdatePhase.available;
      await _log('Atualização ${info.versionName} encontrada');
      final cachedCode = preferences.getInt(_downloadCodeKey);
      if (downloadedPath != null && cachedCode == info.versionCode) {
        if (await _platform.validate(downloadedPath!, info.sha256)) {
          phase = AppUpdatePhase.ready;
        } else {
          await _clearDownloaded();
        }
      }
      final backgroundCode = preferences.getInt(_backgroundCodeKey);
      if (_backgroundDownloadId != null &&
          backgroundCode == info.versionCode &&
          phase != AppUpdatePhase.ready) {
        phase = AppUpdatePhase.downloading;
        downloadStatus = 'Retomando download em segundo plano...';
        _startDownloadMonitor();
      }
      return info;
    } catch (exception) {
      error = exception.toString();
      phase = AppUpdatePhase.error;
      await _log('Falha ao verificar atualização: $exception');
      return null;
    } finally {
      notifyListeners();
    }
  }

  Future<void> download() async {
    final info = available;
    if (info == null || !supported || phase == AppUpdatePhase.downloading) {
      return;
    }
    phase = AppUpdatePhase.downloading;
    error = null;
    receivedBytes = 0;
    totalBytes = info.fileSize;
    notifyListeners();
    await _log('Download ${info.versionName} iniciado');
    try {
      if (supported) {
        final started = await _platform.startBackgroundDownload(
          Uri.parse(info.apkUrl),
          'GabiruSystem-v${info.versionName}.apk',
        );
        _backgroundDownloadId = started.id;
        downloadedPath = started.path;
        final preferences = await SharedPreferences.getInstance();
        await preferences.setInt(_backgroundIdKey, started.id);
        await preferences.setInt(_backgroundCodeKey, info.versionCode);
        downloadStatus =
            'Download em segundo plano. O Android continuará automaticamente quando a conexão voltar.';
        _startDownloadMonitor();
        notifyListeners();
        return;
      }
      final path = await _platform.download(
        Uri.parse(info.apkUrl),
        'GabiruSystem-v${info.versionName}.apk',
        (received, total) {
          receivedBytes = received;
          totalBytes = total > 0 ? total : info.fileSize;
          notifyListeners();
        },
      );
      phase = AppUpdatePhase.validating;
      notifyListeners();
      if (!await _platform.validate(path, info.sha256)) {
        await _platform.delete(path);
        throw const FormatException(
          'Falha ao validar a atualização. Tente novamente.',
        );
      }
      downloadedPath = path;
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_downloadPathKey, path);
      await preferences.setInt(_downloadCodeKey, info.versionCode);
      phase = AppUpdatePhase.ready;
      await _log('Download concluído e hash SHA-256 validado');
    } catch (exception) {
      error = exception.toString();
      phase = AppUpdatePhase.error;
      await _log('Download falhou: $exception');
    }
    notifyListeners();
  }

  void _startDownloadMonitor() {
    _downloadMonitor?.cancel();
    unawaited(_pollBackgroundDownload());
    _downloadMonitor = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_pollBackgroundDownload()),
    );
  }

  Future<void> _pollBackgroundDownload() async {
    final id = _backgroundDownloadId;
    final info = available;
    if (id == null || info == null || _pollingDownload) return;
    _pollingDownload = true;
    try {
      final status = await _platform.backgroundDownloadStatus(id);
      receivedBytes = status.received;
      totalBytes = status.total > 0 ? status.total : info.fileSize;
      downloadedPath = status.path ?? downloadedPath;
      downloadStatus = switch (status.status) {
        'pending' => 'Aguardando o Android iniciar o download...',
        'paused' =>
          'Download pausado. Ele continuará automaticamente quando houver conexão.',
        'running' => 'Baixando em segundo plano...',
        _ => downloadStatus,
      };
      if (status.completed) {
        _downloadMonitor?.cancel();
        final path = downloadedPath;
        if (path == null) {
          throw const FormatException(
            'O Android não retornou o arquivo baixado.',
          );
        }
        phase = AppUpdatePhase.validating;
        notifyListeners();
        if (!await _platform.validate(path, info.sha256)) {
          await _platform.delete(path);
          throw const FormatException(
            'Falha ao validar a atualização. Tente novamente.',
          );
        }
        final preferences = await SharedPreferences.getInstance();
        await preferences.setString(_downloadPathKey, path);
        await preferences.setInt(_downloadCodeKey, info.versionCode);
        await preferences.remove(_backgroundIdKey);
        await preferences.remove(_backgroundCodeKey);
        _backgroundDownloadId = null;
        phase = AppUpdatePhase.ready;
        downloadStatus = 'Download concluído e validado.';
        await _log('Download em segundo plano concluído e SHA-256 validado');
      } else if (status.failed) {
        _downloadMonitor?.cancel();
        throw StateError(
          'O Android não conseguiu concluir o download (código ${status.reason ?? 'desconhecido'}).',
        );
      }
    } catch (exception) {
      error = exception.toString();
      phase = AppUpdatePhase.error;
      await _log('Download em segundo plano falhou: $exception');
    } finally {
      _pollingDownload = false;
      notifyListeners();
    }
  }

  Future<void> install() async {
    final path = downloadedPath;
    if (path == null || !supported) return;
    try {
      if (!await _platform.canInstallPackages()) {
        phase = AppUpdatePhase.permissionRequired;
        notifyListeners();
        await _platform.openInstallSettings();
        return;
      }
      phase = AppUpdatePhase.installing;
      notifyListeners();
      await _log('Instalação solicitada');
      await _platform.install(path);
    } catch (exception) {
      error = exception.toString();
      phase = AppUpdatePhase.error;
      await _log('Falha ao solicitar instalação: $exception');
      notifyListeners();
    }
  }

  Future<void> _clearDownloaded() async {
    if (downloadedPath != null) await _platform.delete(downloadedPath!);
    downloadedPath = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_downloadPathKey);
    await preferences.remove(_downloadCodeKey);
    await preferences.remove(_backgroundIdKey);
    await preferences.remove(_backgroundCodeKey);
    _backgroundDownloadId = null;
  }

  Future<void> _log(String message) async {
    final preferences = await SharedPreferences.getInstance();
    final logs = (jsonDecode(preferences.getString(_logsKey) ?? '[]') as List)
        .map((item) => item.toString())
        .toList();
    logs.add('${DateTime.now().toIso8601String()} $message');
    if (logs.length > 100) logs.removeRange(0, logs.length - 100);
    await preferences.setString(_logsKey, jsonEncode(logs));
  }

  @override
  void dispose() {
    _periodic?.cancel();
    _downloadMonitor?.cancel();
    super.dispose();
  }
}
