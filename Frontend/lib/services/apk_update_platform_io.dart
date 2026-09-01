import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

typedef DownloadProgress = void Function(int received, int total);

class BackgroundDownloadStatus {
  const BackgroundDownloadStatus({
    required this.id,
    required this.status,
    required this.received,
    required this.total,
    this.path,
    this.reason,
  });

  final int id;
  final String status;
  final int received;
  final int total;
  final String? path;
  final int? reason;

  bool get completed => status == 'successful';
  bool get failed => status == 'failed' || status == 'missing';
}

class ApkUpdatePlatform {
  static const _channel = MethodChannel('br.com.gabiru/app_update');

  Future<BackgroundDownloadStatus> startBackgroundDownload(
    Uri uri,
    String fileName,
  ) async {
    final raw = await _channel.invokeMapMethod<String, dynamic>(
      'startBackgroundDownload',
      {'url': uri.toString(), 'fileName': fileName},
    );
    final id = (raw?['id'] as num?)?.toInt() ?? 0;
    return BackgroundDownloadStatus(
      id: id,
      status: 'pending',
      received: 0,
      total: 0,
      path: raw?['path']?.toString(),
    );
  }

  Future<BackgroundDownloadStatus> backgroundDownloadStatus(int id) async {
    final raw = await _channel.invokeMapMethod<String, dynamic>(
      'backgroundDownloadStatus',
      {'id': id},
    );
    return BackgroundDownloadStatus(
      id: (raw?['id'] as num?)?.toInt() ?? id,
      status: raw?['status']?.toString() ?? 'missing',
      received: (raw?['received'] as num?)?.toInt() ?? 0,
      total: (raw?['total'] as num?)?.toInt() ?? 0,
      path: raw?['path']?.toString(),
      reason: (raw?['reason'] as num?)?.toInt(),
    );
  }

  Future<void> cancelBackgroundDownload(int id) =>
      _channel.invokeMethod<void>('cancelBackgroundDownload', {'id': id});

  Future<String> download(
    Uri uri,
    String fileName,
    DownloadProgress onProgress,
  ) async {
    if (uri.scheme != 'https') {
      throw const FormatException('O APK deve ser baixado por HTTPS.');
    }
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}${Platform.pathSeparator}updates');
    await directory.create(recursive: true);
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final target = File('${directory.path}${Platform.pathSeparator}$safeName');
    final partial = File('${target.path}.part');
    for (final item in directory.listSync().whereType<File>()) {
      if (item.path != target.path && item.path != partial.path) {
        try {
          await item.delete();
        } catch (_) {}
      }
    }

    var downloaded = await partial.exists() ? await partial.length() : 0;
    final request = http.Request('GET', uri)
      // GitHub Releases redireciona o arquivo para um endereço temporário.
      // A integridade continua protegida pela checagem SHA-256 ao término.
      ..followRedirects = true
      ..maxRedirects = 5;
    if (downloaded > 0) request.headers['Range'] = 'bytes=$downloaded-';
    final response = await request.send().timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.partialContent) {
      throw HttpException(
        'O servidor recusou o download (${response.statusCode}).',
      );
    }
    if (response.statusCode == HttpStatus.ok && downloaded > 0) {
      await partial.delete();
      downloaded = 0;
    }
    final total = response.contentLength == null
        ? 0
        : downloaded + response.contentLength!;
    final sink = partial.openWrite(
      mode: downloaded > 0 ? FileMode.append : FileMode.write,
    );
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        downloaded += chunk.length;
        onProgress(downloaded, total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (total > 0 && downloaded != total) {
      throw const HttpException('O download terminou incompleto.');
    }
    if (await target.exists()) await target.delete();
    await partial.rename(target.path);
    return target.path;
  }

  Future<bool> validate(String path, String expectedSha256) async {
    final file = File(path);
    if (!await file.exists() || expectedSha256.trim().isEmpty) return false;
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase() ==
        expectedSha256.trim().toLowerCase();
  }

  Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  Future<bool> canInstallPackages() async =>
      await _channel.invokeMethod<bool>('canInstallPackages') ?? false;

  Future<void> openInstallSettings() =>
      _channel.invokeMethod<void>('openInstallSettings');

  Future<void> install(String path) =>
      _channel.invokeMethod<void>('installApk', {'path': path});
}
