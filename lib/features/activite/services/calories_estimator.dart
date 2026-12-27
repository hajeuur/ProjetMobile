import '../models/activity_type.dart';

/// Estimation des calories dépensées pendant une activité.
///
/// Formule (Compendium of Physical Activities) :
///     calories = MET × coefficient d'intensité × poids (kg) × durée (heures)
class CaloriesEstimator {
  CaloriesEstimator._(); // pas d'instance : uniquement des méthodes statiques

  /// Poids utilisé si celui du membre n'est pas renseigné.
  static const double poidsParDefaut = 70;

  /// Renvoie les calories estimées, arrondies à l'unité.
  static int estimer({
    required ActivityType type,
    required Intensite intensite,
    required double? poidsKg,
    required Duration duree,
  }) {
    final poids = (poidsKg == null || poidsKg <= 0) ? poidsParDefaut : poidsKg;
    final heures = duree.inSeconds / 3600;
    return (type.metAjuste(intensite) * poids * heures).round();
  }
}
