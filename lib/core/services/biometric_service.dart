import 'package:local_auth/local_auth.dart';

/// Device authentication wrapper (biometric, face, device PIN, or pattern).
class BiometricService {
  BiometricService({LocalAuthentication? auth})
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  /// True when the device has any screen lock (biometric, face, PIN, or pattern).
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Prompts the system lock screen (biometric, face, device PIN, or pattern).
  Future<bool> authenticate({String reason = 'Unlock Vault'}) async {
    try {
      if (!await isAvailable()) return false;
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}
