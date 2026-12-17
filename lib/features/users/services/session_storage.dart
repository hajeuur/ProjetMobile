import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persistance de la session utilisateur (uniquement l'identifiant du compte).
abstract interface class SessionStorage {
  Future<int?> readUserId();
  Future<void> writeUserId(int userId);
  Future<void> clear();

  /// Identifiant du compte ayant activé le déverrouillage biométrique sur cet appareil.
  Future<int?> readBiometricUserId();
  Future<void> writeBiometricUserId(int userId);
  Future<void> clearBiometricUserId();

  /// Époque de session associée au jeton local (utilisée pour la révocation globale).
  Future<int?> readSessionEpoch();
  Future<void> writeSessionEpoch(int epoch);
}

/// Implémentation sécurisée via Android Keystore / iOS Keychain.
class SecureSessionStorage implements SessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
            );

  static const String userIdKey = 'panier_malin_session_user_id';
  static const String biometricUserIdKey = 'panier_malin_biometric_user_id';
  static const String sessionEpochKey = 'panier_malin_session_epoch';

  final FlutterSecureStorage _storage;

  @override
  Future<int?> readUserId() async {
    final raw = await _storage.read(key: userIdKey);
    if (raw == null || raw.isEmpty) return null;
    return int.tryParse(raw);
  }

  @override
  Future<void> writeUserId(int userId) =>
      _storage.write(key: userIdKey, value: userId.toString());

  @override
  Future<void> clear() async {
    await _storage.delete(key: userIdKey);
    await _storage.delete(key: sessionEpochKey);
  }

  @override
  Future<int?> readBiometricUserId() async {
    final raw = await _storage.read(key: biometricUserIdKey);
    if (raw == null || raw.isEmpty) return null;
    return int.tryParse(raw);
  }

  @override
  Future<void> writeBiometricUserId(int userId) =>
      _storage.write(key: biometricUserIdKey, value: userId.toString());

  @override
  Future<void> clearBiometricUserId() =>
      _storage.delete(key: biometricUserIdKey);

  @override
  Future<int?> readSessionEpoch() async {
    final raw = await _storage.read(key: sessionEpochKey);
    if (raw == null || raw.isEmpty) return null;
    return int.tryParse(raw);
  }

  @override
  Future<void> writeSessionEpoch(int epoch) =>
      _storage.write(key: sessionEpochKey, value: epoch.toString());
}

/// Faux stockage en mémoire pour exécuter les tests sans appareil.
class InMemorySessionStorage implements SessionStorage {
  InMemorySessionStorage({
    int? initialUserId,
    int? initialBiometricUserId,
    int? initialSessionEpoch,
  })  : _userId = initialUserId,
        _biometricUserId = initialBiometricUserId,
        _sessionEpoch = initialSessionEpoch;

  int? _userId;
  int? _biometricUserId;
  int? _sessionEpoch;

  @override
  Future<int?> readUserId() async => _userId;

  @override
  Future<void> writeUserId(int userId) async {
    _userId = userId;
  }

  @override
  Future<void> clear() async {
    _userId = null;
    _sessionEpoch = null;
  }

  @override
  Future<int?> readBiometricUserId() async => _biometricUserId;

  @override
  Future<void> writeBiometricUserId(int userId) async {
    _biometricUserId = userId;
  }

  @override
  Future<void> clearBiometricUserId() async {
    _biometricUserId = null;
  }

  @override
  Future<int?> readSessionEpoch() async => _sessionEpoch;

  @override
  Future<void> writeSessionEpoch(int epoch) async {
    _sessionEpoch = epoch;
  }
}
