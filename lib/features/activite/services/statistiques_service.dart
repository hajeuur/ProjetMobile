import '../models/activity.dart';
import '../models/activity_goal.dart';
import '../models/daily_report.dart';
import '../repositories/activity_goal_repository.dart';
import '../repositories/activity_repository.dart';
import '../repositories/daily_report_repository.dart';
import 'preferences_activite.dart';
import 'statistiques.dart';

/// Les données d'un membre sur une période (déjà prêtes pour les écrans).
class DonneesPeriode {
  const DonneesPeriode({
    required this.jours,
    required this.activites,
    required this.objectif,
  });

  /// Un élément par jour, du plus ancien au plus récent (jours vides à 0).
  final List<JourStat> jours;

  /// Toutes les activités de la période, de la plus ancienne à la plus
  /// récente.
  final List<Activity> activites;
  final ActivityGoal objectif;
}

/// Lit la base (tables de la Gestion 6 uniquement) et les pas passifs,
/// puis assemble les jours avec les fonctions pures de statistiques.dart.
class StatistiquesService {
  StatistiquesService({
    ActivityRepository? activites,
    DailyReportRepository? bilans,
    ActivityGoalRepository? objectifs,
    PasPassifsSource? pasPassifs,
  }) : _activites = activites ?? ActivityRepository(),
       _bilans = bilans ?? DailyReportRepository(),
       _objectifs = objectifs ?? ActivityGoalRepository(),
       _pasPassifs = pasPassifs ?? PreferencesActivite();

  final ActivityRepository _activites;
  final DailyReportRepository _bilans;
  final ActivityGoalRepository _objectifs;
  final PasPassifsSource _pasPassifs;

  /// Les [nombreDeJours] jours qui finissent le jour de [dernierJour].
  Future<DonneesPeriode> charger({
    required int memberId,
    required DateTime dernierJour,
    required int nombreDeJours,
  }) async {
    final jours = joursDePeriode(dernierJour, nombreDeJours);
    final activites = await _activites.getEntre(
      memberId,
      jours.first,
      jours.last,
    );
    final bilans = await _bilans.getEntre(memberId, jours.first, jours.last);
    final passifs = <String, int>{};
    for (final jour in jours) {
      final pas = await _pasPassifs.pasPassifs(memberId, jour);
      if (pas != null) passifs[cleDuJour(jour)] = pas;
    }
    return DonneesPeriode(
      jours: construireJours(
        jours: jours,
        activites: activites,
        pasPassifs: passifs,
        bilans: bilans,
      ),
      activites: activites,
      objectif: await _objectifs.getOuDefaut(memberId),
    );
  }
}
