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
  Future<BackgroundDownloadStatus> startBackgroundDownload(
    Uri uri,
    String fileName,
  ) => throw UnsupportedError('Download disponível somente no Android.');
  Future<BackgroundDownloadStatus> backgroundDownloadStatus(int id) async =>
      BackgroundDownloadStatus(
        id: id,
        status: 'missing',
        received: 0,
        total: 0,
      );
  Future<void> cancelBackgroundDownload(int id) async {}
  Future<String> download(
    Uri uri,
    String fileName,
    DownloadProgress onProgress,
  ) => throw UnsupportedError('Download de APK disponível somente no Android.');

  Future<bool> validate(String path, String expectedSha256) async => false;
  Future<void> delete(String path) async {}
  Future<bool> canInstallPackages() async => false;
  Future<void> openInstallSettings() async {}
  Future<void> install(String path) async =>
      throw UnsupportedError('Instalação disponível somente no Android.');
}
