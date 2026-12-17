import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

/// Disponibilité matérielle et logicielle de la biométrie sur l'appareil.
enum BiometricAvailability {
  available,
  noSensor,
  nothingEnrolled,
  unavailable,
}

/// Résultat d'une tentative d'authentification biométrique.
enum BiometricAuthOutcome {
  success,
  noSensor,
  nothingEnrolled,
  lockedOut,
  canceled,
  unavailable,
  failed,
}

/// Abstraction de l'authentification biométrique locale (empreinte / visage)
/// permettant l'exécution des tests sans capteur physique.
abstract interface class BiometricAuthenticator {
  Future<BiometricAvailability> checkAvailability();

  Future<BiometricAuthOutcome> authenticate({required String reason});
}

/// Implémentation réelle s'appuyant sur `local_auth` (Android choisit
/// automatiquement entre empreinte et reconnaissance faciale).
class LocalBiometricAuthenticator implements BiometricAuthenticator {
  LocalBiometricAuthenticator({LocalAuthentication? auth})
      : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  static const String label = 'Empreinte / reconnaissance faciale';

  @override
  Future<BiometricAvailability> checkAvailability() async {
    if (kIsWeb) return BiometricAvailability.noSensor;
    try {
      final hasHardware = await _auth.canCheckBiometrics;
      if (!hasHardware) return BiometricAvailability.noSensor;
      final enrolled = await _auth.getAvailableBiometrics();
      if (enrolled.isEmpty) return BiometricAvailability.nothingEnrolled;
      return BiometricAvailability.available;
    } on LocalAuthException catch (e) {
      return _mapAvailabilityError(e.code);
    } on PlatformException {
      return BiometricAvailability.unavailable;
    } catch (_) {
      return BiometricAvailability.unavailable;
    }
  }

  @override
  Future<BiometricAuthOutcome> authenticate({required String reason}) async {
    final availability = await checkAvailability();
    switch (availability) {
      case BiometricAvailability.noSensor:
        return BiometricAuthOutcome.noSensor;
      case BiometricAvailability.nothingEnrolled:
        return BiometricAuthOutcome.nothingEnrolled;
      case BiometricAvailability.unavailable:
        return BiometricAuthOutcome.unavailable;
      case BiometricAvailability.available:
        break;
    }

    try {
      final didAuthenticate = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
        authMessages: const <AuthMessages>[
          AndroidAuthMessages(
            signInTitle: label,
            signInHint: 'Vérifiez votre identité pour continuer',
            cancelButton: 'Utiliser le mot de passe',
          ),
        ],
      );
      return didAuthenticate
          ? BiometricAuthOutcome.success
          : BiometricAuthOutcome.canceled;
    } on LocalAuthException catch (e) {
      return _mapAuthException(e.code);
    } on PlatformException {
      return BiometricAuthOutcome.failed;
    } catch (_) {
      return BiometricAuthOutcome.failed;
    }
  }

  BiometricAvailability _mapAvailabilityError(LocalAuthExceptionCode code) {
    switch (code) {
      case LocalAuthExceptionCode.noBiometricHardware:
        return BiometricAvailability.noSensor;
      case LocalAuthExceptionCode.noBiometricsEnrolled:
      case LocalAuthExceptionCode.noCredentialsSet:
        return BiometricAvailability.nothingEnrolled;
      default:
        return BiometricAvailability.unavailable;
    }
  }

  BiometricAuthOutcome _mapAuthException(LocalAuthExceptionCode code) {
    switch (code) {
      case LocalAuthExceptionCode.noBiometricHardware:
        return BiometricAuthOutcome.noSensor;
      case LocalAuthExceptionCode.noBiometricsEnrolled:
      case LocalAuthExceptionCode.noCredentialsSet:
        return BiometricAuthOutcome.nothingEnrolled;
      case LocalAuthExceptionCode.temporaryLockout:
      case LocalAuthExceptionCode.biometricLockout:
        return BiometricAuthOutcome.lockedOut;
      case LocalAuthExceptionCode.userCanceled:
      case LocalAuthExceptionCode.systemCanceled:
      case LocalAuthExceptionCode.timeout:
      case LocalAuthExceptionCode.userRequestedFallback:
        return BiometricAuthOutcome.canceled;
      case LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable:
      case LocalAuthExceptionCode.uiUnavailable:
      case LocalAuthExceptionCode.authInProgress:
        return BiometricAuthOutcome.unavailable;
      default:
        return BiometricAuthOutcome.failed;
    }
  }
}

/// Faux authentificateur biométrique pour exécuter les tests sans appareil.
class FakeBiometricAuthenticator implements BiometricAuthenticator {
  FakeBiometricAuthenticator({
    this.availability = BiometricAvailability.available,
    this.nextOutcome = BiometricAuthOutcome.success,
  });

  BiometricAvailability availability;
  BiometricAuthOutcome nextOutcome;
  int authenticateCalls = 0;
  String? lastReason;

  @override
  Future<BiometricAvailability> checkAvailability() async => availability;

  @override
  Future<BiometricAuthOutcome> authenticate({required String reason}) async {
    authenticateCalls++;
    lastReason = reason;
    switch (availability) {
      case BiometricAvailability.noSensor:
        return BiometricAuthOutcome.noSensor;
      case BiometricAvailability.nothingEnrolled:
        return BiometricAuthOutcome.nothingEnrolled;
      case BiometricAvailability.unavailable:
        return BiometricAuthOutcome.unavailable;
      case BiometricAvailability.available:
        return nextOutcome;
    }
  }
}
