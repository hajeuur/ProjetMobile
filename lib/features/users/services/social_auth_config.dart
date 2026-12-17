/// Configuration des fournisseurs d'authentification sociale lue depuis `--dart-define-from-file=env.json`.
class SocialAuthConfig {
  const SocialAuthConfig({
    this.googleWebClientId = '',
    this.facebookAppId = '',
    this.facebookClientToken = '',
  });

  /// Lit les clés compilées via `--dart-define` / `--dart-define-from-file=env.json`.
  factory SocialAuthConfig.fromEnvironment() => const SocialAuthConfig(
        googleWebClientId: String.fromEnvironment('GOOGLE_WEB_CLIENT_ID'),
        facebookAppId: String.fromEnvironment('FACEBOOK_APP_ID'),
        facebookClientToken: String.fromEnvironment('FACEBOOK_CLIENT_TOKEN'),
      );

  /// Client ID OAuth Web Google passé comme `serverClientId` sur Android.
  final String googleWebClientId;

  /// Identifiant d'application Meta / Facebook.
  final String facebookAppId;

  /// Jeton client Meta / Facebook (Paramètres > Avancés > Sécurité).
  final String facebookClientToken;

  bool get isGoogleConfigured => googleWebClientId.trim().isNotEmpty;

  bool get isFacebookConfigured =>
      facebookAppId.trim().isNotEmpty && facebookClientToken.trim().isNotEmpty;
}
