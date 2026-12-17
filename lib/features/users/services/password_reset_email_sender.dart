import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'emailjs_config.dart';

/// Erreur lisible lors de l'envoi d'un e-mail de réinitialisation.
class PasswordResetEmailException implements Exception {
  const PasswordResetEmailException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Interface d'envoi de code de réinitialisation (permet les tests sans réseau).
abstract interface class PasswordResetEmailSender {
  bool get isConfigured;
  String? get missingConfigMessage;

  Future<void> sendResetCode({
    required String toEmail,
    required String toName,
    required String code,
    required int expiresInMinutes,
  });
}

/// Client REST EmailJS (`/api/v1.0/email/send`) utilisant uniquement la clé publique.
///
/// Ne stocke ni ne transmet aucune clé privée EmailJS.
class EmailJsPasswordResetSender implements PasswordResetEmailSender {
  EmailJsPasswordResetSender({
    EmailJsConfig? config,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  })  : _config = config ?? EmailJsConfig.fromEnvironment(),
        _client = client ?? http.Client();

  static final Uri endpoint = Uri.parse('https://api.emailjs.com/api/v1.0/email/send');

  final EmailJsConfig _config;
  final http.Client _client;
  final Duration timeout;

  @override
  bool get isConfigured => _config.isConfigured;

  @override
  String? get missingConfigMessage => _config.missingConfigMessage;

  @override
  Future<void> sendResetCode({
    required String toEmail,
    required String toName,
    required String code,
    required int expiresInMinutes,
  }) async {
    if (!isConfigured) {
      throw PasswordResetEmailException(
        missingConfigMessage ?? 'EmailJS non configuré.',
      );
    }

    final payload = jsonEncode({
      'service_id': _config.serviceId.trim(),
      'template_id': _config.templateId.trim(),
      'user_id': _config.publicKey.trim(),
      'template_params': {
        'to_email': toEmail,
        'to_name': toName,
        'reset_code': code,
        'expires_minutes': '$expiresInMinutes',
        'app_name': 'PanierMalin',
      },
    });

    try {
      final response = await _client
          .post(
            endpoint,
            headers: const {'Content-Type': 'application/json'},
            body: payload,
          )
          .timeout(timeout);

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw PasswordResetEmailException(
          "Impossible d'envoyer le code par e-mail (erreur ${response.statusCode}).",
        );
      }
    } on PasswordResetEmailException {
      rethrow;
    } on TimeoutException {
      throw const PasswordResetEmailException(
        "Délai dépassé lors de l'envoi de l'e-mail. Vérifiez votre connexion internet.",
      );
    } catch (_) {
      throw const PasswordResetEmailException(
        "Impossible d'envoyer l'e-mail de réinitialisation. Vérifiez votre connexion internet.",
      );
    }
  }
}
