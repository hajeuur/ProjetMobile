import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Où est rangée la clé de l'API Ninjas.
///
/// RÈGLE : la clé n'est JAMAIS écrite dans le code ni envoyée sur Git.
/// Chaque utilisateur la saisit dans l'écran Réglages, et elle est stockée
/// chiffrée sur le téléphone (flutter_secure_storage → Android Keystore).
///
/// C'est une interface : les tests utilisent une fausse version en mémoire.
abstract class ApiKeyStore {
  Future<String?> lire();
  Future<void> ecrire(String cle);
  Future<void> effacer();
}

/// Version réelle : stockage sécurisé du téléphone.
class SecureApiKeyStore implements ApiKeyStore {
  const SecureApiKeyStore();

  static const FlutterSecureStorage _stockage = FlutterSecureStorage();
  static const String _nom = 'api_ninjas_cle';

  @override
  Future<String?> lire() async {
    try {
      final cle = await _stockage.read(key: _nom);
      return (cle == null || cle.trim().isEmpty) ? null : cle.trim();
    } catch (_) {
      // Stockage illisible (rare) : on fait comme s'il n'y avait pas de clé.
      return null;
    }
  }

  @override
  Future<void> ecrire(String cle) =>
      _stockage.write(key: _nom, value: cle.trim());

  @override
  Future<void> effacer() => _stockage.delete(key: _nom);
}

/// Affiche une clé sans la révéler : « ••••••••a1b2 ».
String masquerCle(String cle) {
  if (cle.length <= 4) return '••••';
  return '••••••••${cle.substring(cle.length - 4)}';
}
