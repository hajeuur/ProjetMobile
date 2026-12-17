/// Configuration EmailJS lue depuis `--dart-define-from-file=env.json`.
///
/// Aucune clé privée EmailJS (`accessToken`) ne doit être embarquée dans
/// l'application mobile. Seule la clé publique (`EMAILJS_PUBLIC_KEY`) est utilisée.
class EmailJsConfig {
  const EmailJsConfig({
    this.serviceId = '',
    this.templateId = '',
    this.publicKey = '',
  });

  factory EmailJsConfig.fromEnvironment() => const EmailJsConfig(
        serviceId: String.fromEnvironment('EMAILJS_SERVICE_ID'),
        templateId: String.fromEnvironment('EMAILJS_TEMPLATE_ID'),
        publicKey: String.fromEnvironment('EMAILJS_PUBLIC_KEY'),
      );

  final String serviceId;
  final String templateId;
  final String publicKey;

  bool get isConfigured =>
      serviceId.trim().isNotEmpty &&
      templateId.trim().isNotEmpty &&
      publicKey.trim().isNotEmpty;

  String? get missingConfigMessage => isConfigured
      ? null
      : 'EmailJS non configuré (EMAILJS_SERVICE_ID, EMAILJS_TEMPLATE_ID et '
          'EMAILJS_PUBLIC_KEY dans env.json via --dart-define-from-file=env.json).';
}
