import '../models/activity_type.dart';
import '../repositories/calories_cache_repository.dart';
import 'calories_api_service.dart';
import 'calories_estimator.dart';

/// D'où vient la valeur des calories (affiché sous le champ Calories).
enum SourceCalories {
  api('API Ninjas'),
  cache('cache'),
  met('Estimation MET');

  const SourceCalories(this.libelle);
  final String libelle;
}

/// Un « taux » de calories : combien de kcal par heure pour une activité et
/// un poids, et d'où vient ce chiffre.
///
/// On résout le taux une seule fois (cache / API / MET), puis les calories
/// se recalculent instantanément quand la durée ou l'intensité change, sans
/// rappeler l'API.
class TauxCalorique {
  const TauxCalorique({
    required this.kcalParHeure,
    required this.source,
    this.message,
  });

  /// Calories par heure à intensité moyenne.
  final double kcalParHeure;
  final SourceCalories source;

  /// Message discret si l'API a échoué (ex. « hors ligne »), sinon null.
  final String? message;

  /// Calories pour une durée et une intensité :
  ///     kcal/h × coefficient d'intensité × durée (heures)
  /// Le coefficient ne s'applique qu'aux activités qui ont le champ
  /// intensité (même règle que la formule MET).
  int calories({
    required ActivityType type,
    required Intensite intensite,
    required Duration duree,
  }) {
    final coefficient = type.aLeChamp(ChampActivite.intensite)
        ? intensite.coefficient
        : 1.0;
    return (kcalParHeure * coefficient * duree.inSeconds / 3600).round();
  }

  /// Texte affiché sous les calories, par exemple :
  /// « Source : API Ninjas », « Source : cache »,
  /// « Source : Estimation MET — hors ligne » ou
  /// « Source : Estimation MET — pas de clé API ».
  /// La raison n'est écrite qu'une fois (pas de « hors ligne » répété).
  String get texteSource => message == null
      ? 'Source : ${source.libelle}'
      : 'Source : ${source.libelle} — $message';
}

/// Choisit la meilleure source pour les calories, dans cet ordre :
///   1. le cache local (s'il a moins de 30 jours) ;
///   2. l'API Ninjas (si réseau et clé) → la réponse est mise en cache ;
///   3. la formule MET hors ligne (toujours disponible).
/// Un échec de l'API ne lève JAMAIS d'erreur : on passe à l'étape suivante
/// avec un message discret.
class CaloriesService {
  CaloriesService({
    CaloriesApiService? api,
    CaloriesCacheRepository? cache,
    DateTime Function()? horloge,
  }) : _api = api ?? CaloriesApiService(),
       _cache = cache ?? CaloriesCacheRepository(),
       _horloge = horloge ?? DateTime.now;

  /// Au-delà, la réponse en cache est redemandée à l'API.
  static const Duration dureeValiditeCache = Duration(days: 30);

  final CaloriesApiService _api;
  final CaloriesCacheRepository _cache;
  final DateTime Function() _horloge; // remplaçable dans les tests

  CaloriesCacheRepository get cache => _cache;
  CaloriesApiService get api => _api;

  /// Taux MET immédiat (sans attente) : MET × poids.
  static TauxCalorique tauxMet(
    ActivityType type,
    double? poidsKg, {
    String? message,
  }) {
    final poids = (poidsKg == null || poidsKg <= 0)
        ? CaloriesEstimator.poidsParDefaut
        : poidsKg;
    return TauxCalorique(
      kcalParHeure: type.met * poids,
      source: SourceCalories.met,
      message: message,
    );
  }

  Future<TauxCalorique> taux(ActivityType type, double? poidsKg) async {
    final terme = type.termeApi;
    if (terme == null) {
      // Activité absente de l'API (immobile, autre) : formule MET.
      return tauxMet(type, poidsKg);
    }
    final poidsArrondi =
        ((poidsKg == null || poidsKg <= 0)
                ? CaloriesEstimator.poidsParDefaut
                : poidsKg)
            .round();

    // 1. Cache
    try {
      final entree = await _cache.lire(terme, poidsArrondi);
      if (entree != null &&
          _horloge().difference(entree.dateMaj) < dureeValiditeCache) {
        return TauxCalorique(
          kcalParHeure: entree.kcalParHeure,
          source: SourceCalories.cache,
        );
      }
    } catch (_) {
      // Problème de lecture du cache : on continue avec l'API.
    }

    // 2. API
    try {
      final reponse = await _api.kcalParHeure(
        terme: terme,
        poidsKg: poidsArrondi.toDouble(),
      );
      try {
        await _cache.enregistrer(
          EntreeCacheCalories(
            terme: terme,
            poidsKg: poidsArrondi,
            kcalParHeure: reponse.kcalParHeure,
            nomApi: reponse.nom,
            dateMaj: _horloge(),
          ),
        );
      } catch (_) {
        // Impossible d'écrire le cache : la valeur reste utilisable.
      }
      return TauxCalorique(
        kcalParHeure: reponse.kcalParHeure,
        source: SourceCalories.api,
      );
    } on ApiCaloriesException catch (erreur) {
      // 3. Formule MET hors ligne, avec un message discret.
      return tauxMet(type, poidsKg, message: erreur.erreur.message);
    } catch (_) {
      return tauxMet(type, poidsKg, message: 'API indisponible');
    }
  }
}
