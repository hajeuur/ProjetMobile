import '../models/activity.dart';
import '../models/activity_type.dart';
import '../repositories/activity_repository.dart';
import 'calories_service.dart';
import 'detecteur_activite_auto.dart';
import 'preferences_activite.dart';
import 'sensor_calculs.dart';

/// Transforme une période détectée en activité (table activities,
/// source 'capteur'), avec le même calcul de calories que le formulaire :
/// cache → API Ninjas → formule MET.
class EnregistreurActiviteAuto {
  EnregistreurActiviteAuto({
    ActivityRepository? activites,
    CaloriesService? calories,
  }) : _activites = activites ?? ActivityRepository(),
       _calories = calories ?? CaloriesService();

  /// Texte affiché sous l'activité dans la liste.
  static const String description = 'Détectée automatiquement';

  final ActivityRepository _activites;
  final CaloriesService _calories;

  /// Enregistre la période. Renvoie l'activité créée, ou null si une
  /// activité du membre existe déjà sur ce créneau (séance en direct,
  /// saisie manuelle…) : on ne compte jamais deux fois.
  Future<Activity?> enregistrer(
    PeriodeDetectee periode,
    MembreSuivi membre,
  ) async {
    if (await _activites.existeChevauchement(
      membre.id,
      periode.debut,
      periode.fin,
    )) {
      return null;
    }

    final type = ActivityType.depuisCle(periode.cleType);
    final taux = await _calories.taux(type, membre.poidsKg);
    final calories = taux.calories(
      type: type,
      intensite: periode.intensite,
      duree: periode.dureeActive,
    );

    final activite = Activity(
      memberId: membre.id,
      type: type.cle,
      debut: periode.debut,
      fin: periode.fin,
      pas: periode.pas,
      calories: calories.toDouble(),
      source: 'capteur',
      caloriesEstimees: true,
      distanceKm: distanceKm(
        pas: periode.pas,
        tailleCm: membre.tailleCm,
        course: periode.cleType == 'course',
      ),
      intensite: type.aLeChamp(ChampActivite.intensite)
          ? periode.intensite
          : null,
      description: description,
      dureeActiveSecondes: periode.dureeActive.inSeconds,
    );
    final id = await _activites.create(activite);
    return Activity.fromMap({...activite.toMap(), 'id': id});
  }
}
