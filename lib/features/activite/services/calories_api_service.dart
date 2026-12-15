import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_key_store.dart';

/// Les raisons possibles d'un échec de l'API (chacune a un message court
/// et discret à afficher).
enum ErreurApi {
  pasDeCle('pas de clé API'),
  horsLigne('hors ligne'),
  delaiDepasse('l’API ne répond pas'),
  cleRefusee('clé API refusée'),
  quotaAtteint('quota de l’API atteint'),
  activiteInconnue('activité inconnue de l’API'),
  requeteInvalide('requête refusée par l’API'),
  erreurServeur('erreur du serveur de l’API'),
  reponseInvalide('réponse de l’API illisible');

  const ErreurApi(this.message);
  final String message;
}

class ApiCaloriesException implements Exception {
  const ApiCaloriesException(this.erreur, [this.detail]);
  final ErreurApi erreur;
  final String? detail;

  @override
  String toString() =>
      detail == null ? erreur.message : '${erreur.message} ($detail)';
}

/// Résultat utile de l'API : calories par heure pour un poids donné.
class ReponseApiCalories {
  const ReponseApiCalories({required this.kcalParHeure, required this.nom});
  final double kcalParHeure;
  final String nom; // ex. « Walking 3.0 mph, moderate »
}

/// Appel à l'API Ninjas « Calories Burned ».
///
/// Documentation (https://api-ninjas.com/api/caloriesburned) :
///   GET https://api.api-ninjas.com/v1/caloriesburned
///   - activity : nom de l'activité en ANGLAIS (peut être partiel)
///   - weight   : poids en LIVRES (pounds), entre 50 et 500
///   - duration : durée en MINUTES (≥ 1)
///   - en-tête X-Api-Key : la clé du compte
/// Réponse : un tableau JSON (10 résultats au plus, le meilleur d'abord) :
///   [{"name": "...", "calories_per_hour": 674,
///     "duration_minutes": 60, "total_calories": 674}, ...]
class CaloriesApiService {
  CaloriesApiService({
    http.Client? client,
    ApiKeyStore? cles,
    this.delaiMax = const Duration(seconds: 8),
  }) : _client = client ?? http.Client(),
       _cles = cles ?? const SecureApiKeyStore();

  static const String urlBase = 'https://api.api-ninjas.com/v1/caloriesburned';

  /// 1 kg = 2,20462 livres.
  static const double livresParKg = 2.20462;

  final http.Client _client;
  final ApiKeyStore _cles;

  /// Délai maximum d'attente de la réponse (8 s demandées).
  final Duration delaiMax;

  /// Convertit des kg en livres, dans les limites de l'API (50 à 500).
  static int kgEnLivres(double kg) => (kg * livresParKg).round().clamp(50, 500);

  /// Calories par heure pour [terme] (anglais) et un poids en kg.
  /// Lève [ApiCaloriesException] en cas d'échec.
  Future<ReponseApiCalories> kcalParHeure({
    required String terme,
    required double poidsKg,
    String? cleImposee, // pour tester une clé avant de l'enregistrer
  }) async {
    final cle = cleImposee ?? await _cles.lire();
    if (cle == null || cle.isEmpty) {
      throw const ApiCaloriesException(ErreurApi.pasDeCle);
    }

    final url = Uri.parse(urlBase).replace(
      queryParameters: {
        'activity': terme,
        'weight': '${kgEnLivres(poidsKg)}',
        // 60 minutes : calories_per_hour et total_calories sont égaux, et
        // on recalcule nous-mêmes pour la vraie durée.
        'duration': '60',
      },
    );

    final http.Response reponse;
    try {
      reponse = await _client
          .get(url, headers: {'X-Api-Key': cle})
          .timeout(delaiMax);
    } on TimeoutException {
      throw const ApiCaloriesException(ErreurApi.delaiDepasse);
    } on SocketException {
      throw const ApiCaloriesException(ErreurApi.horsLigne);
    } on http.ClientException {
      // Pas de réseau, DNS introuvable, connexion coupée…
      throw const ApiCaloriesException(ErreurApi.horsLigne);
    }

    switch (reponse.statusCode) {
      case 200:
        break;
      case 400:
        throw ApiCaloriesException(
          ErreurApi.requeteInvalide,
          _messageErreur(reponse.body),
        );
      case 401:
      case 403:
        throw const ApiCaloriesException(ErreurApi.cleRefusee);
      case 429:
        throw const ApiCaloriesException(ErreurApi.quotaAtteint);
      default:
        throw ApiCaloriesException(
          ErreurApi.erreurServeur,
          'code ${reponse.statusCode}',
        );
    }

    return _lireReponse(reponse.body);
  }

  /// Lit le tableau JSON et garde le premier résultat (le meilleur).
  static ReponseApiCalories _lireReponse(String corps) {
    final Object? json;
    try {
      json = jsonDecode(corps);
    } on FormatException {
      throw const ApiCaloriesException(ErreurApi.reponseInvalide);
    }
    if (json is! List) {
      throw const ApiCaloriesException(ErreurApi.reponseInvalide);
    }
    if (json.isEmpty) {
      throw const ApiCaloriesException(ErreurApi.activiteInconnue);
    }
    final premier = json.first;
    if (premier is! Map || premier['calories_per_hour'] is! num) {
      throw const ApiCaloriesException(ErreurApi.reponseInvalide);
    }
    return ReponseApiCalories(
      kcalParHeure: (premier['calories_per_hour'] as num).toDouble(),
      nom: premier['name']?.toString() ?? '',
    );
  }

  /// L'API renvoie ses erreurs sous la forme {"error": "..."}.
  static String? _messageErreur(String corps) {
    try {
      final json = jsonDecode(corps);
      if (json is Map && json['error'] != null) return '${json['error']}';
    } catch (_) {}
    return null;
  }
}
