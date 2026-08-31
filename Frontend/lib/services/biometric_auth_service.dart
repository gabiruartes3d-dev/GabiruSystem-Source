import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

class BiometricAuthService {
  BiometricAuthService({LocalAuthentication? authentication})
    : _authentication = authentication ?? LocalAuthentication();

  final LocalAuthentication _authentication;

  bool get _isMobilePlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<bool> isAvailable() async {
    if (!_isMobilePlatform) return false;
    try {
      if (!await _authentication.canCheckBiometrics) return false;
      return (await _authentication.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticate({required String reason}) async {
    if (!await isAvailable()) {
      throw StateError(
        'Nenhuma digital está cadastrada neste aparelho. Configure a biometria nas opções do Android e tente novamente.',
      );
    }
    try {
      return await _authentication.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException catch (error) {
      throw StateError(_messageFor(error.code));
    }
  }

  String _messageFor(LocalAuthExceptionCode code) => switch (code) {
    LocalAuthExceptionCode.noBiometricHardware =>
      'Este aparelho não possui um leitor biométrico compatível.',
    LocalAuthExceptionCode.noBiometricsEnrolled =>
      'Cadastre uma digital nas configurações do Android antes de continuar.',
    LocalAuthExceptionCode.temporaryLockout =>
      'A biometria foi bloqueada temporariamente. Aguarde e tente novamente.',
    LocalAuthExceptionCode.biometricLockout =>
      'A biometria foi bloqueada. Desbloqueie o aparelho com sua senha e tente novamente.',
    _ => 'Não foi possível confirmar sua digital.',
  };
}
