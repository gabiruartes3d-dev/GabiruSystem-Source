import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:file_selector/file_selector.dart';

import '../offline/local_database.dart';

class LocalBackupService {
  LocalBackupService(this.database);

  final LocalDatabase database;

  Future<String?> exportEncrypted(String password) async {
    _validatePassword(password);
    final backup = await database.exportNamespace();
    final clear = utf8.encode(jsonEncode(backup));
    final salt = _randomBytes(16);
    final nonce = _randomBytes(12);
    final key = await _deriveKey(password, salt);
    final box = await AesGcm.with256bits().encrypt(
      clear,
      secretKey: key,
      nonce: nonce,
    );
    final envelope = utf8.encode(
      jsonEncode({
        'format': 'gabiru-encrypted-backup',
        'version': 1,
        'kdf': 'pbkdf2-sha256-150000',
        'salt': base64Encode(salt),
        'nonce': base64Encode(nonce),
        'ciphertext': base64Encode(box.cipherText),
        'mac': base64Encode(box.mac.bytes),
      }),
    );
    final location = await getSaveLocation(
      suggestedName:
          'GabiruSystem-backup-${DateTime.now().toIso8601String().substring(0, 10)}.gabiru',
    );
    if (location == null) return null;
    await XFile.fromData(
      Uint8List.fromList(envelope),
      name: 'GabiruSystem-backup.gabiru',
      mimeType: 'application/octet-stream',
    ).saveTo(location.path);
    return location.path;
  }

  Future<int?> importEncrypted(String password) async {
    final backup = await openEncrypted(password);
    return backup == null ? null : database.importNamespace(backup);
  }

  Future<Map<String, dynamic>?> openEncrypted(String password) async {
    _validatePassword(password);
    const group = XTypeGroup(
      label: 'Backup Gabiru',
      extensions: ['gabiru'],
      mimeTypes: ['application/octet-stream'],
    );
    final file = await openFile(acceptedTypeGroups: const [group]);
    if (file == null) return null;
    try {
      final envelope = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(await file.readAsBytes())) as Map,
      );
      if (envelope['format'] != 'gabiru-encrypted-backup' ||
          envelope['version'] != 1) {
        throw const FormatException('Formato de backup incompatível.');
      }
      final salt = base64Decode(envelope['salt'].toString());
      final nonce = base64Decode(envelope['nonce'].toString());
      final key = await _deriveKey(password, salt);
      final clear = await AesGcm.with256bits().decrypt(
        SecretBox(
          base64Decode(envelope['ciphertext'].toString()),
          nonce: nonce,
          mac: Mac(base64Decode(envelope['mac'].toString())),
        ),
        secretKey: key,
      );
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(clear)) as Map);
    } on SecretBoxAuthenticationError {
      throw const FormatException('Senha incorreta ou backup corrompido.');
    }
  }

  DataImportPreview preview(Map<String, dynamic> backup) =>
      database.previewImportNamespace(backup);

  Future<int> importLoaded(
    Map<String, dynamic> backup,
    DataMergeStrategy strategy,
  ) => database.importNamespace(backup, strategy: strategy);

  Future<SecretKey> _deriveKey(String password, List<int> salt) => Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 150000,
    bits: 256,
  ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);

  List<int> _randomBytes(int length) =>
      List<int>.generate(length, (_) => Random.secure().nextInt(256));

  void _validatePassword(String password) {
    if (password.length < 8) {
      throw const FormatException(
        'Use uma senha de backup com pelo menos 8 caracteres.',
      );
    }
  }
}
