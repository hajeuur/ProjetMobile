import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import '../models/activity_type.dart';
import '../models/member.dart';
import '../services/calories_estimator.dart';
import '../services/calories_service.dart';
import '../services/preferences_activite.dart';
import '../services/sensor_calculs.dart';
import '../services/sensor_service.dart';

/// Les étapes d'une séance en direct.
enum PhaseSeance { compteARebours, enCours, resume }

/// Un segment (un « tour ») de la séance.
class Segment {
  const Segment({required this.numero, required this.duree, required this.pas});
  final int numero;
  final Duration duree; // durée active du segment
  final int pas;
}

/// ViewModel de la séance en direct (architecture MVVM) :
/// compte à rebours → chrono + capteurs → résumé.
class ExerciseSessionViewModel extends ChangeNotifier {
  ExerciseSessionViewModel({
    required this.type,
    required this.membre,
    required this.caloriesService,
    SensorService? capteurs,
    Future<void> Function(bool enCours)? signalerSeance,
  }) : capteurs = capteurs ?? SensorService(),
       _signalerSeance = signalerSeance ?? _signalerSeanceAuService {
    // Quand les capteurs changent, l'écran doit se redessiner.
    this.capteurs.addListener(notifyListeners);
  }

  final ActivityType type;
  final Member membre;
  final SensorService capteurs;
  final CaloriesService caloriesService;

  /// Prévient le service en arrière-plan qu'une séance est en cours : il
  /// ne détecte alors aucune marche ou course (pas de doublon).
  final Future<void> Function(bool enCours) _signalerSeance;

  static Future<void> _signalerSeanceAuService(bool enCours) async {
    try {
      await PreferencesActivite().signalerSeance(enCours: enCours);
    } catch (_) {
      // Préférences indisponibles (tests) : sans importance.
    }
  }

  /// Taux de calories du résumé (cache → API → MET), null pendant la
  /// recherche ou pendant la séance.
  TauxCalorique? _tauxResume;
  bool rechercheCaloriesEnCours = false;

  /// Temps de repos proposé après une série de musculation.
  static const Duration dureeRepos = Duration(seconds: 90);

  final Stopwatch _chrono = Stopwatch(); // ne compte pas pendant les pauses
  Timer? _minuteur; // une fois par seconde
  Timer? _minuteurCompteARebours;

  PhaseSeance phase = PhaseSeance.compteARebours;
  int compteARebours = 3; // 3, 2, 1
  DateTime? debut;
  DateTime? fin;

  /// Secondes actives passées à chaque intensité (pour l'intensité dominante).
  final Map<Intensite, int> _secondesParIntensite = {};

  final List<Segment> segments = [];
  Duration _dureeAuDernierSegment = Duration.zero;
  int _pasAuDernierSegment = 0;

  int series = 0; // musculation
  DateTime? _finRepos;

  bool _libere = false;

  // ---------------------------------------------------------------------------
  // Valeurs affichées
  // ---------------------------------------------------------------------------

  Duration get dureeActive => _chrono.elapsed;
  bool get enCours => _chrono.isRunning;

  int get pas => capteurs.pas;
  int get etages => capteurs.etages;

  /// Course : pas plus longs.
  bool get estCourse => type.cle == 'course';

  /// Les activités où l'on affiche pas + distance + rythme.
  bool get afficheDistance =>
      type.aLeChamp(ChampActivite.pas) &&
      type.aLeChamp(ChampActivite.distanceKm);

  bool get afficheEtages => type.aLeChamp(ChampActivite.etages);
  bool get estMusculation => type.cle == 'musculation';

  /// Les autres activités affichent l'intensité estimée.
  bool get afficheIntensite => !afficheDistance && !afficheEtages;

  double get distance =>
      distanceKm(pas: pas, tailleCm: membre.taille, course: estCourse);

  double? get rythme => rythmeMinParKm(dureeActive, distance);

  /// Intensité des dernières secondes (accéléromètre).
  Intensite get intensiteDuMoment => capteurs.intensite;

  /// Intensité la plus fréquente pendant la séance (celle qu'on enregistre).
  Intensite get intensiteDominante {
    if (_secondesParIntensite.isEmpty) return capteurs.intensite;
    return _secondesParIntensite.entries
        .reduce((a, b) => a.value >= b.value ? a : b)
        .key;
  }

  /// Calories :
  ///   - pendant la séance : formule MET en direct (pas de réseau) ;
  ///   - au résumé : taux du cache ou de l'API Ninjas s'il est disponible.
  /// Toujours calculées sur la durée ACTIVE (sans les pauses).
  int get calories {
    final taux = _tauxResume;
    if (taux != null) {
      return taux.calories(
        type: type,
        intensite: intensiteDominante,
        duree: dureeActive,
      );
    }
    return CaloriesEstimator.estimer(
      type: type,
      intensite: intensiteDominante,
      poidsKg: membre.poids,
      duree: dureeActive,
    );
  }

  /// Texte affiché sous les calories.
  String get texteSourceCalories {
    if (phase != PhaseSeance.resume) return 'Estimation MET en direct';
    if (rechercheCaloriesEnCours) return 'Recherche des calories…';
    return (_tauxResume ?? CaloriesService.tauxMet(type, membre.poids))
        .texteSource;
  }

  /// Temps de repos restant (musculation), ou null.
  Duration? get reposRestant {
    final finRepos = _finRepos;
    if (finRepos == null) return null;
    final reste = finRepos.difference(DateTime.now());
    return reste.isNegative ? null : reste;
  }

  // ---------------------------------------------------------------------------
  // Déroulement
  // ---------------------------------------------------------------------------

  /// Compte à rebours 3-2-1, puis démarrage du chrono et des capteurs.
  void lancerCompteARebours() {
    phase = PhaseSeance.compteARebours;
    compteARebours = 3;
    notifyListeners();
    _minuteurCompteARebours = Timer.periodic(const Duration(seconds: 1), (t) {
      if (compteARebours > 1) {
        compteARebours--;
        notifyListeners();
      } else {
        t.cancel();
        _demarrer();
      }
    });
  }

  void _demarrer() {
    phase = PhaseSeance.enCours;
    debut = DateTime.now();
    _chrono.start();
    capteurs.demarrer();
    _signalerSeance(true);
    _minuteur = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_chrono.isRunning) {
        // Une seconde de plus à l'intensité actuelle.
        final i = capteurs.intensite;
        _secondesParIntensite[i] = (_secondesParIntensite[i] ?? 0) + 1;
      }
      notifyListeners(); // chrono, calories, repos…
    });
    notifyListeners();
  }

  void pauseOuReprendre() {
    if (_chrono.isRunning) {
      _chrono.stop();
      capteurs.pause();
    } else {
      _chrono.start();
      capteurs.reprendre();
    }
    notifyListeners();
  }

  /// Enregistre un segment (tour) : durée et pas depuis le segment précédent.
  void ajouterSegment() {
    segments.add(
      Segment(
        numero: segments.length + 1,
        duree: dureeActive - _dureeAuDernierSegment,
        pas: pas - _pasAuDernierSegment,
      ),
    );
    _dureeAuDernierSegment = dureeActive;
    _pasAuDernierSegment = pas;
    notifyListeners();
  }

  /// Musculation : +1 série, puis minuteur de repos.
  void ajouterSerie() {
    series++;
    _finRepos = DateTime.now().add(dureeRepos);
    notifyListeners();
  }

  void passerRepos() {
    _finRepos = null;
    notifyListeners();
  }

  /// Fin de la séance : on arrête tout et on passe au résumé.
  void terminer() {
    _chrono.stop();
    _minuteur?.cancel();
    capteurs.arreter();
    _finRepos = null;
    fin = DateTime.now();
    phase = PhaseSeance.resume;
    notifyListeners();
    _chercherTauxResume();
  }

  /// Cherche le taux de calories pour le résumé, sans bloquer l'écran.
  Future<void> _chercherTauxResume() async {
    rechercheCaloriesEnCours = true;
    notifyListeners();
    final taux = await caloriesService.taux(type, membre.poids);
    if (_libere) return; // l'écran a été fermé entre-temps
    _tauxResume = taux;
    rechercheCaloriesEnCours = false;
    notifyListeners();
  }

  /// L'activité à enregistrer (source « capteur »).
  Activity construireActivite() {
    final debutSeance = debut ?? DateTime.now();
    return Activity(
      memberId: membre.id,
      type: type.cle,
      debut: debutSeance,
      fin: fin ?? DateTime.now(),
      // Pas et étages mesurés : ils comptent dans les Objectifs et les Bilans.
      pas: pas,
      etages: etages,
      distanceKm: afficheDistance ? distance : null,
      intensite: type.aLeChamp(ChampActivite.intensite)
          ? intensiteDominante
          : null,
      calories: calories.toDouble(),
      caloriesEstimees: true,
      source: 'capteur',
      dureeActiveSecondes: dureeActive.inSeconds,
    );
  }

  @override
  void dispose() {
    if (_libere) return;
    _libere = true;
    // Fin de la séance seulement à la fermeture de l'écran : l'activité est
    // enregistrée depuis le résumé, la détection reste coupée jusque-là.
    if (debut != null) _signalerSeance(false);
    _minuteurCompteARebours?.cancel();
    _minuteur?.cancel();
    capteurs.removeListener(notifyListeners);
    capteurs.dispose(); // arrête l'écoute des capteurs
    super.dispose();
  }
}
