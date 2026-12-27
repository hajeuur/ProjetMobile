import '../models/daily_report.dart';
import '../models/member.dart';
import '../repositories/activity_goal_repository.dart';
import '../repositories/activity_repository.dart';
import '../repositories/daily_report_repository.dart';
import '../repositories/member_reader.dart';
import 'compteur_pas_journalier.dart';
import 'consumed_calories_source.dart';
import 'energy_calculator.dart';
import 'preferences_activite.dart';

/// Erreur affichée quand le profil d'un membre ne permet pas le calcul.
class ProfilIncompletException implements Exception {
  const ProfilIncompletException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Génère (ou régénère) le bilan énergétique d'un membre pour une date.
///
/// Étapes :
///   1. lire le profil du membre (lecture seule, Gestion 1) ;
///   2. lire les activités du jour → pas, étages, calories des activités ;
///   3. calculer BMR, calories dépensées, écart, objectif, recommandations ;
///   4. enregistrer le bilan (upsert : un seul bilan par membre et par jour).
class DailyReportService {
  DailyReportService({
    ActivityRepository? activityRepository,
    MemberReader? memberReader,
    ActivityGoalRepository? goalRepository,
    DailyReportRepository? reportRepository,
    PasPassifsSource? pasPassifs,
  }) : _activites = activityRepository ?? ActivityRepository(),
       _membres = memberReader ?? MemberReader(),
       _objectifs = goalRepository ?? ActivityGoalRepository(),
       _bilans = reportRepository ?? DailyReportRepository(),
       _pasPassifs = pasPassifs ?? PreferencesActivite();

  final ActivityRepository _activites;
  final MemberReader _membres;
  final ActivityGoalRepository _objectifs;
  final DailyReportRepository _bilans;

  /// Pas comptés en arrière-plan par le podomètre (toute la journée).
  final PasPassifsSource _pasPassifs;

  /// BMR d'un membre à une date. Lève [ProfilIncompletException] s'il manque
  /// le poids, la taille, la date de naissance ou le sexe.
  static double bmrDuMembre(Member membre, DateTime date) {
    final poids = membre.poids;
    final taille = membre.taille;
    final naissance = membre.dateNaissance;
    final sexe = membre.sexe;
    if (poids == null || taille == null || naissance == null || sexe == null) {
      throw ProfilIncompletException(
        'Complétez le profil de ${membre.prenom} dans « Mon foyer » : '
        'poids, taille, date de naissance et sexe sont nécessaires.',
      );
    }
    return calculerBmr(
      poidsKg: poids,
      tailleCm: taille,
      age: calculerAge(naissance, date),
      sexe: sexe,
    );
  }

  Future<DailyReport> genererBilan({
    required int memberId,
    required DateTime date,
    required ConsumedCaloriesSource sourceCalories,
  }) async {
    final jour = jourSeul(date);

    // 1. Profil du membre
    final membres = await _membres.getMembers();
    final membre = membres.where((m) => m.id == memberId).firstOrNull;
    if (membre == null) {
      throw ProfilIncompletException('Membre n°$memberId introuvable.');
    }
    final bmr = bmrDuMembre(membre, jour);

    // 2. Activités du jour
    final activitesDuJour = await _activites.getForDay(memberId, jour);
    // Pas = max(pas passifs, somme des pas des activités) : jamais compté
    // deux fois (les pas passifs comprennent déjà ceux des activités).
    final pas = pasEffectifs(
      pasPassifs: await _pasPassifs.pasPassifs(memberId, jour),
      pasActivites: activitesDuJour.fold<int>(0, (total, a) => total + a.pas),
    );
    final etages = activitesDuJour.fold<int>(0, (total, a) => total + a.etages);

    // Pas des 2 jours précédents (pour la règle « 3 jours sous 4 000 pas »).
    // Aujourd'hui a toujours des données : on est en train d'en faire le bilan.
    // (DateTime(année, mois, jour - 1) gère les changements de mois/année.)
    final hier = DateTime(jour.year, jour.month, jour.day - 1);
    final avantHier = DateTime(jour.year, jour.month, jour.day - 2);
    final pasHier = await _pasDuJour(memberId, hier);
    final pasAvantHier = await _pasDuJour(memberId, avantHier);

    // 3. Calculs (fonctions pures de energy_calculator.dart)
    final depensees = calculerCaloriesDepensees(
      bmr,
      activitesDuJour.map((a) => a.calories),
    );
    final consommees = await sourceCalories.caloriesConsommees(memberId, jour);
    final ecart = calculerEcart(consommees: consommees, depensees: depensees);

    final precedent = await _bilans.getPrecedent(memberId, jour);
    final objectif = calculerObjectifDuJour(
      bmr: bmr,
      niveauActivite: membre.niveauActivite ?? niveauActiviteParDefaut,
      objectifPrecedent: precedent?.objectifDuJour,
      ecartPrecedent: precedent?.ecart,
    );

    final objectifPas = await _objectifs.getOuDefaut(memberId);
    final recommandations = calculerRecommandations(
      pasTroisDerniersJours: [pas, pasHier, pasAvantHier],
      ecart: ecart,
      pasDuJour: pas,
      pasVises: objectifPas.pasVises,
    );

    // 4. Enregistrement (crée ou remplace le bilan de ce jour)
    await _bilans.upsert(
      DailyReport(
        memberId: memberId,
        date: jour,
        pas: pas,
        etages: etages,
        caloriesDepensees: depensees,
        caloriesConsommees: consommees,
        objectifDuJour: objectif,
        ecart: ecart,
        recommandation: recommandations.join('\n'),
      ),
    );
    // On relit pour renvoyer le bilan avec son identifiant.
    return (await _bilans.getByMemberAndDate(memberId, jour))!;
  }

  /// Pas d'un jour passé, ou null si ce jour n'a AUCUNE donnée
  /// (ni activité, ni pas passifs, ni bilan) : il ne compte alors pas dans
  /// la règle des 3 jours.
  Future<int?> _pasDuJour(int memberId, DateTime jour) async {
    final activites = await _activites.getForDay(memberId, jour);
    final passifs = await _pasPassifs.pasPassifs(memberId, jour);
    if (activites.isNotEmpty || passifs != null) {
      return pasEffectifs(
        pasPassifs: passifs,
        pasActivites: activites.fold<int>(0, (total, a) => total + a.pas),
      );
    }
    final bilan = await _bilans.getByMemberAndDate(memberId, jour);
    return bilan?.pas; // null s'il n'y a pas de bilan non plus
  }
}
