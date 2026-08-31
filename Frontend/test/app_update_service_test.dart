import 'package:flutter_test/flutter_test.dart';
import 'package:gabiru_app/services/app_update_service.dart';

void main() {
  test('interpreta versão do servidor pelo versionCode', () {
    final info = AppVersionInfo.fromMap({
      'versionName': '1.10.0',
      'versionCode': 15,
      'minimumVersionCode': 12,
      'mandatory': false,
      'level': 'recommended',
      'apkUrl': 'https://example.com/GabiruSystem-v1.10.0.apk',
      'fileSize': 52428800,
      'sha256': List.filled(64, 'a').join(),
      'releaseNotes': ['Nova central de notificações'],
      'publishedAt': '2026-08-14T15:00:00Z',
    });

    expect(info.versionName, '1.10.0');
    expect(info.versionCode, 15);
    expect(info.minimumVersionCode, 12);
    expect(info.releaseNotes.single, 'Nova central de notificações');
  });
}
