/// Configuration d'initialisation du premier administrateur lue depuis
/// `--dart-define-from-file=env.json`.
///
/// Aucun mot de passe ni identifiant administrateur ne doit être codé en dur.
class AdminSeedConfig {
  const AdminSeedConfig({
    this.name = '',
    this.email = '',
    this.password = '',
  });

  factory AdminSeedConfig.fromEnvironment() => const AdminSeedConfig(
        name: String.fromEnvironment('ADMIN_NAME'),
        email: String.fromEnvironment('ADMIN_EMAIL'),
        password: String.fromEnvironment('ADMIN_PASSWORD'),
      );

  static const String defaultAdminName = 'Administrateur';

  final String name;
  final String email;
  final String password;

  bool get isConfigured =>
      email.trim().isNotEmpty && password.isNotEmpty;

  String get effectiveName {
    final trimmed = name.trim();
    return trimmed.isEmpty ? defaultAdminName : trimmed;
  }

  String? get missingConfigMessage => isConfigured
      ? null
      : 'Administrateur initial non configuré (ADMIN_EMAIL et ADMIN_PASSWORD '
          'dans env.json via --dart-define-from-file=env.json).';
}
