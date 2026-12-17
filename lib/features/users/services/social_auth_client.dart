import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_facebook_auth/flutter_facebook_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../models/user.dart';
import 'social_auth_config.dart';

/// Statut d'une tentative d'authentification auprès d'un fournisseur social.
enum SocialAuthStatus {
  success,
  canceled,
  notConfigured,
  unavailable,
  failed,
}

/// Informations minimales d'identité retournées par Google ou Facebook.
///
/// Ne contient jamais de jeton d'accès ou d'identité afin d'éviter tout
/// stockage ou journalisation involontaire.
class SocialAccountInfo {
  const SocialAccountInfo({
    required this.provider,
    required this.providerId,
    this.email,
    this.name,
  });

  final AuthProvider provider;
  final String providerId;
  final String? email;
  final String? name;

  SocialAccountInfo copyWith({
    AuthProvider? provider,
    String? providerId,
    String? email,
    String? name,
  }) =>
      SocialAccountInfo(
        provider: provider ?? this.provider,
        providerId: providerId ?? this.providerId,
        email: email ?? this.email,
        name: name ?? this.name,
      );
}

/// Résultat d'une authentification sociale côté client.
class SocialAuthResult {
  const SocialAuthResult._({
    required this.status,
    this.account,
    this.message,
  });

  const SocialAuthResult.success(SocialAccountInfo account)
      : this._(status: SocialAuthStatus.success, account: account);

  const SocialAuthResult.canceled([String? message])
      : this._(status: SocialAuthStatus.canceled, message: message);

  const SocialAuthResult.notConfigured(String message)
      : this._(status: SocialAuthStatus.notConfigured, message: message);

  const SocialAuthResult.unavailable(String message)
      : this._(status: SocialAuthStatus.unavailable, message: message);

  const SocialAuthResult.failed(String message)
      : this._(status: SocialAuthStatus.failed, message: message);

  final SocialAuthStatus status;
  final SocialAccountInfo? account;
  final String? message;
}

/// Abstraction de la connexion Google et Facebook permettant les tests hors appareil.
abstract interface class SocialAuthClient {
  SocialAuthConfig get config;

  bool isConfigured(AuthProvider provider);

  String? missingConfigMessage(AuthProvider provider);

  Future<SocialAuthResult> authenticate(AuthProvider provider);

  Future<void> signOut(AuthProvider provider);
}

/// Implémentation réelle s'appuyant sur `google_sign_in` (7.x) et `flutter_facebook_auth` (7.x).
class DeviceSocialAuthClient implements SocialAuthClient {
  DeviceSocialAuthClient({SocialAuthConfig? config})
      : config = config ?? SocialAuthConfig.fromEnvironment();

  @override
  final SocialAuthConfig config;

  Future<void>? _googleInitFuture;
  bool _googleInitialized = false;

  @override
  bool isConfigured(AuthProvider provider) {
    switch (provider) {
      case AuthProvider.google:
        return config.isGoogleConfigured;
      case AuthProvider.facebook:
        return config.isFacebookConfigured;
      case AuthProvider.email:
        return false;
    }
  }

  @override
  String? missingConfigMessage(AuthProvider provider) {
    switch (provider) {
      case AuthProvider.google:
        if (config.isGoogleConfigured) return null;
        return 'Clé GOOGLE_WEB_CLIENT_ID manquante dans env.json.';
      case AuthProvider.facebook:
        if (config.isFacebookConfigured) return null;
        return 'Clés FACEBOOK_APP_ID / FACEBOOK_CLIENT_TOKEN manquantes dans env.json.';
      case AuthProvider.email:
        return null;
    }
  }

  @override
  Future<SocialAuthResult> authenticate(AuthProvider provider) {
    switch (provider) {
      case AuthProvider.google:
        return _authenticateGoogle();
      case AuthProvider.facebook:
        return _authenticateFacebook();
      case AuthProvider.email:
        return Future.value(
          const SocialAuthResult.failed('Fournisseur social non pris en charge.'),
        );
    }
  }

  Future<void> _ensureGoogleInitialized() {
    if (_googleInitFuture != null) return _googleInitFuture!;
    final future = GoogleSignIn.instance
        .initialize(serverClientId: config.googleWebClientId.trim())
        .then((_) {
      _googleInitialized = true;
    }).catchError((Object error) {
      _googleInitFuture = null;
      throw error;
    });
    _googleInitFuture = future;
    return future;
  }

  Future<SocialAuthResult> _authenticateGoogle() async {
    if (!config.isGoogleConfigured) {
      return SocialAuthResult.notConfigured(
        missingConfigMessage(AuthProvider.google)!,
      );
    }
    if (kIsWeb) {
      return const SocialAuthResult.unavailable(
        'Connexion Google disponible uniquement sur mobile.',
      );
    }

    try {
      await _ensureGoogleInitialized();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        return const SocialAuthResult.unavailable(
          'La connexion Google n\'est pas prise en charge sur cet appareil.',
        );
      }

      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}

      final account = await GoogleSignIn.instance.authenticate();
      final email = account.email.trim();
      final displayName = account.displayName?.trim();
      return SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.google,
          providerId: account.id,
          email: email.isEmpty ? null : email,
          name: (displayName == null || displayName.isEmpty)
              ? null
              : displayName,
        ),
      );
    } on GoogleSignInException catch (e) {
      switch (e.code) {
        case GoogleSignInExceptionCode.canceled:
          return const SocialAuthResult.canceled('Connexion Google annulée.');
        case GoogleSignInExceptionCode.interrupted:
          return const SocialAuthResult.canceled('Connexion Google interrompue.');
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          return const SocialAuthResult.failed(
            'Configuration Google Sign-In invalide (vérifiez le client Web et le SHA-1).',
          );
        case GoogleSignInExceptionCode.uiUnavailable:
          return const SocialAuthResult.unavailable(
            'L\'interface Google Sign-In est momentanément indisponible.',
          );
        default:
          return const SocialAuthResult.failed(
            'Impossible de se connecter avec Google.',
          );
      }
    } on PlatformException {
      return const SocialAuthResult.failed(
        'Impossible de se connecter avec Google.',
      );
    } catch (_) {
      return const SocialAuthResult.failed(
        'Impossible de se connecter avec Google.',
      );
    }
  }

  Future<SocialAuthResult> _authenticateFacebook() async {
    if (!config.isFacebookConfigured) {
      return SocialAuthResult.notConfigured(
        missingConfigMessage(AuthProvider.facebook)!,
      );
    }

    try {
      final result = await FacebookAuth.instance.login(
        permissions: const ['email', 'public_profile'],
      );
      switch (result.status) {
        case LoginStatus.cancelled:
          return const SocialAuthResult.canceled('Connexion Facebook annulée.');
        case LoginStatus.operationInProgress:
          return const SocialAuthResult.failed(
            'Une connexion Facebook est déjà en cours.',
          );
        case LoginStatus.failed:
          return const SocialAuthResult.failed(
            'Échec de la connexion Facebook.',
          );
        case LoginStatus.success:
          final userData = await FacebookAuth.instance.getUserData(
            fields: 'id,name,email',
          );
          final tokenUserId = _extractUserIdFromToken(result.accessToken);
          final rawId = (userData['id'] as String?)?.trim();
          final providerId =
              (rawId != null && rawId.isNotEmpty) ? rawId : (tokenUserId ?? '');
          if (providerId.isEmpty) {
            return const SocialAuthResult.failed(
              'Identifiant Facebook introuvable.',
            );
          }

          final rawEmail = (userData['email'] as String?)?.trim();
          final rawName = (userData['name'] as String?)?.trim();
          return SocialAuthResult.success(
            SocialAccountInfo(
              provider: AuthProvider.facebook,
              providerId: providerId,
              email: (rawEmail != null && rawEmail.isNotEmpty) ? rawEmail : null,
              name: (rawName != null && rawName.isNotEmpty) ? rawName : null,
            ),
          );
      }
    } on PlatformException {
      return const SocialAuthResult.failed(
        'Échec de la connexion Facebook.',
      );
    } catch (_) {
      return const SocialAuthResult.failed(
        'Échec de la connexion Facebook.',
      );
    }
  }

  String? _extractUserIdFromToken(AccessToken? token) {
    if (token is ClassicToken) return token.userId.trim();
    if (token is LimitedToken) return token.userId.trim();
    return null;
  }

  @override
  Future<void> signOut(AuthProvider provider) async {
    try {
      switch (provider) {
        case AuthProvider.google:
          if (_googleInitialized) {
            await GoogleSignIn.instance.signOut();
          }
        case AuthProvider.facebook:
          if (config.isFacebookConfigured) {
            await FacebookAuth.instance.logOut();
          }
        case AuthProvider.email:
          break;
      }
    } catch (_) {}
  }
}

/// Faux client d'authentification sociale pour les tests sans appareil ni réseau.
class FakeSocialAuthClient implements SocialAuthClient {
  FakeSocialAuthClient({
    SocialAuthConfig? config,
    this.googleResult,
    this.facebookResult,
  }) : config = config ??
            const SocialAuthConfig(
              googleWebClientId: 'fake-google-web-client-id',
              facebookAppId: '1234567890',
              facebookClientToken: 'fake-fb-client-token',
            );

  @override
  SocialAuthConfig config;

  SocialAuthResult? googleResult;
  SocialAuthResult? facebookResult;
  final List<AuthProvider> authenticateCalls = [];
  final List<AuthProvider> signOutCalls = [];

  @override
  bool isConfigured(AuthProvider provider) {
    switch (provider) {
      case AuthProvider.google:
        return config.isGoogleConfigured;
      case AuthProvider.facebook:
        return config.isFacebookConfigured;
      case AuthProvider.email:
        return false;
    }
  }

  @override
  String? missingConfigMessage(AuthProvider provider) {
    switch (provider) {
      case AuthProvider.google:
        if (config.isGoogleConfigured) return null;
        return 'Clé GOOGLE_WEB_CLIENT_ID manquante dans env.json.';
      case AuthProvider.facebook:
        if (config.isFacebookConfigured) return null;
        return 'Clés FACEBOOK_APP_ID / FACEBOOK_CLIENT_TOKEN manquantes dans env.json.';
      case AuthProvider.email:
        return null;
    }
  }

  @override
  Future<SocialAuthResult> authenticate(AuthProvider provider) async {
    authenticateCalls.add(provider);
    if (!isConfigured(provider)) {
      return SocialAuthResult.notConfigured(
        missingConfigMessage(provider) ?? 'Fournisseur non configuré.',
      );
    }
    switch (provider) {
      case AuthProvider.google:
        return googleResult ??
            const SocialAuthResult.canceled('Connexion Google annulée.');
      case AuthProvider.facebook:
        return facebookResult ??
            const SocialAuthResult.canceled('Connexion Facebook annulée.');
      case AuthProvider.email:
        return const SocialAuthResult.failed('Fournisseur non pris en charge.');
    }
  }

  @override
  Future<void> signOut(AuthProvider provider) async {
    signOutCalls.add(provider);
  }
}
