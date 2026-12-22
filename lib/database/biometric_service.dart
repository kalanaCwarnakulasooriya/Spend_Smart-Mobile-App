import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

/// Outcome of a biometric or device-credential authentication attempt.
enum BiometricAuthResult {
  /// The user successfully authenticated via fingerprint, face, or device PIN.
  authenticated,

  /// Authentication was canceled or did not match; the user may retry.
  failed,

  /// The device has no biometrics/PIN configured or does not support local auth.
  /// Callers should gracefully fall back rather than locking the user out.
  unavailable,
}

/// Singleton service wrapping `local_auth` to handle device capability checks
/// and biometric / PIN authentication with graceful fallback handling.
class BiometricService {
  /// Global singleton instance.
  static final BiometricService instance = BiometricService._internal();

  BiometricService._internal();

  final LocalAuthentication _auth = LocalAuthentication();

  /// Returns `true` if the device supports biometric authentication or device
  /// credentials (PIN, pattern, or passcode).
  Future<bool> isAuthenticationAvailable() async {
    if (kIsWeb) {
      return false;
    }

    try {
      final bool canCheckBiometrics = await _auth.canCheckBiometrics;
      final bool isDeviceSupported = await _auth.isDeviceSupported();
      return canCheckBiometrics || isDeviceSupported;
    } catch (error) {
      debugPrint('Biometric availability check failed: $error');
      return false;
    }
  }

  /// Prompts the user to authenticate using biometrics or device PIN/pattern.
  ///
  /// Returns [BiometricAuthResult.unavailable] when no biometrics or screen
  /// lock credentials are configured so callers can gracefully fall back.
  Future<BiometricAuthResult> authenticate({
    String reason = 'Authenticate to access SpendSmart',
  }) async {
    if (kIsWeb) {
      return BiometricAuthResult.unavailable;
    }

    try {
      final bool supported = await isAuthenticationAvailable();
      if (!supported) {
        return BiometricAuthResult.unavailable;
      }

      final bool didAuthenticate = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );

      return didAuthenticate
          ? BiometricAuthResult.authenticated
          : BiometricAuthResult.failed;
    } on LocalAuthException catch (error) {
      debugPrint('LocalAuthException (${error.code.name}): ${error.description}');

      // Gracefully fall back if hardware or device credentials are absent.
      switch (error.code) {
        case LocalAuthExceptionCode.noBiometricHardware:
        case LocalAuthExceptionCode.noCredentialsSet:
        case LocalAuthExceptionCode.noBiometricsEnrolled:
        case LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable:
        case LocalAuthExceptionCode.uiUnavailable:
          return BiometricAuthResult.unavailable;
        case LocalAuthExceptionCode.userCanceled:
        case LocalAuthExceptionCode.systemCanceled:
        case LocalAuthExceptionCode.timeout:
        case LocalAuthExceptionCode.authInProgress:
        case LocalAuthExceptionCode.temporaryLockout:
        case LocalAuthExceptionCode.biometricLockout:
        case LocalAuthExceptionCode.userRequestedFallback:
        case LocalAuthExceptionCode.deviceError:
        default:
          return BiometricAuthResult.failed;
      }
    } catch (error) {
      debugPrint('Unexpected biometric authentication error: $error');
      return BiometricAuthResult.unavailable;
    }
  }
}
