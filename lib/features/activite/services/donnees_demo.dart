import 'dart:math';

import '../models/activity.dart';
import '../models/activity_type.dart';
import '../models/daily_report.dart';
import '../models/member.dart';
import '../repositories/activity_goal_repository.dart';
import '../repositories/activity_repository.dart';
import '../repositories/daily_report_repository.dart';
import '../repositories/member_reader.dart';
import 'calories_estimator.dart';
import 'daily_report_service.dart';
import 'energy_calculator.dart';

/// Marque des données de démonstration : début de la description des
/// activités, et première ligne de la recommandation des bilans.
const String marqueDemo = '[démo]';

/// Résultat d'une génération ou d'une suppression.
class ResultatDemo {
  const ResultatDemo({required this.activites, required this.bilans});
  final int activites;
  final int bilans;
}

/// Données de démonstration pour la soutenance : 30 jours d'activités et
/// de bilans réalistes et variés, pour TOUS les membres du foyer.
///
/// Règles de sécurité (les vraies données ne sont jamais touchées) :
///   - tout ce qui est créé est marqué « [démo] » ;
///   - aujourd'hui n'est pas généré (il garde les vraies données du jour) ;
///   - une activité qui chevaucherait une vraie activité n'est pas créée ;
///   - un jour qui a déjà un vrai bilan garde son bilan ;
///   - la suppression ne vise QUE ce qui commence par « [démo] ».
class DonneesDemo {
  DonneesDemo({
    ActivityRepository? activites,
    DailyReportRepository? bilans,
    ActivityGoalRepository? objectifs,
    MemberReader? membres,
    Random? hasard,
  }) : _activites = activites ?? ActivityRepository(),
       _bilans = bilans ?? DailyReportRepository(),
       _objectifs = objectifs ?? ActivityGoalRepository(),
       _membres = membres ?? MemberReader(),
       _hasard = hasard ?? Random();

  final ActivityRepository _activites;
  final DailyReportRepository _bilans;
  final ActivityGoalRepository _objectifs;
  final MemberReader _membres;
  final Random _hasard;

  /// Ids des membres de l'utilisateur connecté : la démo ne touche que
  /// ses données, jamais celles d'un autre compte.
  Future<List<int>> _idsMembres() async =>
      [for (final m in await _membres.getMembers()) m.id];

  /// Nombre d'activités de démonstration présentes (utilisateur connecté).
  Future<int> compter() async =>
      _activites.compterMarquees(marqueDemo, memberIds: await _idsMembres());

  /// Supprime UNIQUEMENT les données marquées « [démo] » de l'utilisateur
  /// connecté.
  Future<ResultatDemo> supprimer() async {
    final ids = await _idsMembres();
    final activites = await _activites.supprimerMarquees(marqueDemo, memberIds: ids);
    final bilans = await _bilans.supprimerMarques(marqueDemo, memberIds: ids);
    return ResultatDemo(activites: activites, bilans: bilans);
  }

  /// Génère [jours] jours de démonstration qui finissent HIER.
  /// Les anciennes données de démo sont d'abord supprimées (pas de doublon).
  Future<ResultatDemo> generer({DateTime? aujourdhui, int jours = 30}) async {
    await supprimer();
    final auj = jourSeul(aujourdhui ?? DateTime.now());
    var nbActivites = 0;
    var nbBilans = 0;
    for (final membre in await _membres.getMembers()) {
      final objectif = await _objectifs.getOuDefaut(membre.id);
      final pasParJour = <int>[]; // pour la règle des 3 jours
      for (var i = jours; i >= 1; i--) {
        final jour = DateTime(auj.year, auj.month, auj.day - i);
        final creees = await _genererJour(membre, jour);
        nbActivites += creees.length;
        final pas = creees.fold<int>(0, (t, a) => t + a.pas);
        pasParJour.add(pas);
        if (await _genererBilan(
          membre,
          jour,
          creees,
          pasParJour,
          objectif.pasVises,
        )) {
          nbBilans++;
        }
      }
    }
    return ResultatDemo(activites: nbActivites, bilans: nbBilans);
  }

  // ---------------------------------------------------------------------------
  // Activités d'un jour
  // ---------------------------------------------------------------------------

  /// Une journée type : une marche presque tous les jours, et parfois un
  /// sport (plus souvent le week-end). Environ 1 jour sur 10 sans rien.
  Future<List<Activity>> _genererJour(Member membre, DateTime jour) async {
    if (_hasard.nextDouble() < 0.1) return []; // jour de repos
    final weekEnd = jour.weekday >= DateTime.saturday;
    final creees = <Activity>[];

    // Marche du matin (trajet) : 15 à 40 min.
    if (_hasard.nextDouble() < 0.85) {
      await _ajouter(creees, membre, _marche(membre, jour, 8, 15, 40));
    }
    // Marche du soir, plus longue le week-end.
    if (_hasard.nextDouble() < (weekEnd ? 0.8 : 0.45)) {
      await _ajouter(
        creees,
        membre,
        _marche(membre, jour, 18, weekEnd ? 40 : 20, weekEnd ? 90 : 45),
      );
    }
    // Escaliers (étages saisis à la main : le A04 n'a pas de baromètre).
    if (_hasard.nextDouble() < 0.2) {
      final minutes = _entre(5, 12);
      await _ajouter(
        creees,
        membre,
        _activite(
          membre,
          'escaliers',
          _heure(jour, 13, 0),
          minutes,
          etages: _entre(6, 20),
        ),
      );
    }
    // Un sport à midi ou en fin d'après-midi.
    if (_hasard.nextDouble() < (weekEnd ? 0.6 : 0.35)) {
      await _ajouter(creees, membre, _sport(membre, jour, weekEnd));
    }
    return creees;
  }

  Activity _marche(
    Member membre,
    DateTime jour,
    int heure,
    int minMinutes,
    int maxMinutes,
  ) {
    final minutes = _entre(minMinutes, maxMinutes);
    final pas = minutes * _entre(95, 118); // cadence d'une marche
    final foulee = (membre.taille ?? 165) * 0.415 / 100; // en mètres
    return _activite(
      membre,
      'marche',
      _heure(jour, heure, _entre(0, 30)),
      minutes,
      pas: pas,
      distanceKm: double.parse((pas * foulee / 1000).toStringAsFixed(2)),
      source: _hasard.nextBool() ? 'capteur' : 'manuel',
    );
  }

  Activity _sport(Member membre, DateTime jour, bool weekEnd) {
    // (clé, minutes min, minutes max)
    const sports = [
      ('course', 20, 45),
      ('velo', 30, 75),
      ('natation', 25, 50),
      ('yoga', 30, 60),
      ('musculation', 40, 70),
      ('football', 60, 90),
      ('danse', 30, 60),
      ('tennis', 45, 90),
      ('badminton', 40, 70),
    ];
    final (cle, min, max) = sports[_hasard.nextInt(sports.length)];
    final minutes = _entre(min, max);
    final debut = _heure(jour, weekEnd ? 10 : 17, _entre(0, 45));
    switch (cle) {
      case 'course':
        final pas = minutes * _entre(150, 168);
        return _activite(
          membre,
          cle,
          debut,
          minutes,
          pas: pas,
          distanceKm: double.parse(
            (minutes / 60 * _entre(8, 12)).toStringAsFixed(2),
          ),
        );
      case 'velo':
        return _activite(
          membre,
          cle,
          debut,
          minutes,
          distanceKm: double.parse(
            (minutes / 60 * _entre(14, 22)).toStringAsFixed(1),
          ),
          intensite: _intensite(),
        );
      case 'natation':
        return _activite(
          membre,
          cle,
          debut,
          minutes,
          distanceKm: _entre(8, 25) * 100 / 1000, // 800 à 2 500 m
        );
      default:
        return _activite(membre, cle, debut, minutes, intensite: _intensite());
    }
  }

  Activity _activite(
    Member membre,
    String cle,
    DateTime debut,
    int minutes, {
    int pas = 0,
    int etages = 0,
    double? distanceKm,
    Intensite? intensite,
    String source = 'manuel',
  }) {
    final type = ActivityType.depuisCle(cle);
    final duree = Duration(minutes: minutes);
    return Activity(
      memberId: membre.id,
      type: cle,
      debut: debut,
      fin: debut.add(duree),
      pas: pas,
      etages: etages,
      distanceKm: distanceKm,
      intensite: type.aLeChamp(ChampActivite.intensite) ? intensite : null,
      calories: CaloriesEstimator.estimer(
        type: type,
        intensite: intensite ?? Intensite.moyenne,
        poidsKg: membre.poids,
        duree: duree,
      ).toDouble(),
      source: source,
      description: marqueDemo,
    );
  }

  /// Enregistre l'activité, sauf si elle chevauche une activité existante
  /// (vraie, ou déjà générée ce jour-là).
  Future<void> _ajouter(
    List<Activity> creees,
    Member membre,
    Activity activite,
  ) async {
    if (await _activites.existeChevauchement(
      membre.id,
      activite.debut,
      activite.fin,
    )) {
      return;
    }
    await _activites.create(activite);
    creees.add(activite);
  }

  // ---------------------------------------------------------------------------
  // Bilan d'un jour
  // ---------------------------------------------------------------------------

  /// Crée le bilan de démo du jour. Rien si le profil est incomplet (pas de
  /// BMR) ou si un vrai bilan existe déjà ce jour-là.
  Future<bool> _genererBilan(
    Member membre,
    DateTime jour,
    List<Activity> activites,
    List<int> pasParJour,
    int pasVises,
  ) async {
    if (await _bilans.getByMemberAndDate(membre.id, jour) != null) return false;
    final double bmr;
    try {
      bmr = DailyReportService.bmrDuMembre(membre, jour);
    } on ProfilIncompletException {
      return false;
    }
    final precedent = await _bilans.getPrecedent(membre.id, jour);
    final objectif = calculerObjectifDuJour(
      bmr: bmr,
      niveauActivite: membre.niveauActivite ?? niveauActiviteParDefaut,
      objectifPrecedent: precedent?.objectifDuJour,
      ecartPrecedent: precedent?.ecart,
    );
    final depensees = calculerCaloriesDepensees(
      bmr,
      activites.map((a) => a.calories),
    );
    // Consommées : autour des dépensées, parfois un excès ou un manque.
    final consommees = (depensees + _entre(-550, 600)).roundToDouble();
    final ecart = calculerEcart(consommees: consommees, depensees: depensees);
    final pas = pasParJour.last;
    final recommandations = calculerRecommandations(
      pasTroisDerniersJours: pasParJour.reversed.take(3).toList(),
      ecart: ecart,
      pasDuJour: pas,
      pasVises: pasVises,
    );
    await _bilans.upsert(
      DailyReport(
        memberId: membre.id,
        date: jour,
        pas: pas,
        etages: activites.fold(0, (t, a) => t + a.etages),
        caloriesDepensees: depensees,
        caloriesConsommees: consommees,
        objectifDuJour: objectif,
        ecart: ecart,
        recommandation: [marqueDemo, ...recommandations].join('\n'),
      ),
    );
    return true;
  }

  // ---------------------------------------------------------------------------
  // Outils
  // ---------------------------------------------------------------------------

  /// Entier entre [min] et [max] inclus.
  int _entre(int min, int max) => min + _hasard.nextInt(max - min + 1);

  DateTime _heure(DateTime jour, int heure, int minute) =>
      DateTime(jour.year, jour.month, jour.day, heure, minute);

  Intensite _intensite() =>
      Intensite.values[_hasard.nextInt(Intensite.values.length)];
}
