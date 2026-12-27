import '../models/activity_type.dart';
import 'sensor_calculs.dart';

// =============================================================================
// Détection AUTOMATIQUE d'une marche ou d'une course (classe PURE, testée
// dans test/suivi_arriere_plan_test.dart).
//
// Le service en arrière-plan fait une mesure par minute environ :
//   - le nombre de pas pendant la minute (podomètre) → la CADENCE ;
//   - la variation de l'accéléromètre sur une courte fenêtre → l'INTENSITÉ.
// Des minutes actives qui se suivent forment une « période ». Si elle dure
// plus de 3 minutes, elle devient une activité marche ou course.
// =============================================================================

/// Une mesure du service (environ une minute).
class MesureMinute {
  const MesureMinute({
    required this.debut,
    required this.fin,
    required this.pas,
    this.variation,
  });

  final DateTime debut;
  final DateTime fin;
  final int pas;

  /// Écart-type de l'accélération (m/s²), null si l'accéléromètre est
  /// désactivé ou absent.
  final double? variation;

  Duration get duree => fin.difference(debut);

  /// Pas par minute.
  double get cadence {
    final minutes = duree.inMilliseconds / 60000;
    return minutes <= 0 ? 0 : pas / minutes;
  }
}

/// Une période de marche ou de course détectée.
class PeriodeDetectee {
  const PeriodeDetectee({
    required this.cleType,
    required this.debut,
    required this.fin,
    required this.dureeActive,
    required this.pas,
    required this.intensite,
  });

  /// 'marche' ou 'course' (clés du catalogue).
  final String cleType;
  final DateTime debut;
  final DateTime fin;

  /// Durée des minutes actives (sans les courtes pauses).
  final Duration dureeActive;
  final int pas;
  final Intensite intensite;
}

class DetecteurActiviteAuto {
  /// La période doit durer PLUS de 3 minutes.
  static const Duration dureeMinimale = Duration(minutes: 3);

  /// Cadence minimale d'une marche (pas par minute).
  static const double cadenceMarche = 60;

  /// Cadence d'une course. Une course lente (≥ 120 pas/min) est aussi
  /// reconnue si l'accéléromètre mesure une intensité forte.
  static const double cadenceCourse = 140;
  static const double cadenceCourseLente = 120;

  /// Une pause plus courte que ça (feu rouge…) ne coupe pas la période.
  static const Duration pauseToleree = Duration(minutes: 2);

  final List<(MesureMinute, String)> _actives = [];

  /// true si une période est en cours (pour les tests et le service).
  bool get periodeEnCours => _actives.isNotEmpty;

  /// Classe une mesure : 'course', 'marche' ou null (pas assez de pas).
  static String? classer(MesureMinute m) {
    if (m.duree < const Duration(seconds: 20)) return null; // trop courte
    final cadence = m.cadence;
    final forte = (m.variation ?? 0) >= EstimateurIntensite.seuilForte;
    if (cadence >= cadenceCourse || (cadence >= cadenceCourseLente && forte)) {
      return 'course';
    }
    if (cadence >= cadenceMarche) return 'marche';
    return null;
  }

  /// Ajoute une mesure. Renvoie une période terminée et assez longue, ou
  /// null.
  ///
  /// [seanceEnCours] : pendant une séance en direct, on ne détecte rien
  /// (la séance enregistre déjà l'activité : pas de doublon).
  PeriodeDetectee? ajouter(MesureMinute mesure, {bool seanceEnCours = false}) {
    if (seanceEnCours) {
      oublier();
      return null;
    }
    final type = classer(mesure);
    if (type != null) {
      _actives.add((mesure, type));
      return null;
    }
    // Minute calme : la période continue si la pause est courte.
    if (_actives.isEmpty) return null;
    if (mesure.fin.difference(_actives.last.$1.fin) < pauseToleree) {
      return null;
    }
    return terminer();
  }

  /// Termine la période en cours (ex. arrêt du service). Renvoie la
  /// période si elle dure plus de 3 minutes, sinon null.
  PeriodeDetectee? terminer() {
    if (_actives.isEmpty) return null;
    final mesures = List.of(_actives);
    _actives.clear();

    final dureeActive = mesures.fold<Duration>(
      Duration.zero,
      (total, m) => total + m.$1.duree,
    );
    if (dureeActive <= dureeMinimale) return null;

    // Type : course si la majorité du temps actif est de la course.
    final dureeCourse = mesures
        .where((m) => m.$2 == 'course')
        .fold<Duration>(Duration.zero, (total, m) => total + m.$1.duree);
    final course = dureeCourse * 2 >= dureeActive;

    // Intensité : moyenne des variations de l'accéléromètre si on en a,
    // sinon une valeur typique (course forte, marche moyenne).
    final variations = mesures
        .map((m) => m.$1.variation)
        .whereType<double>()
        .toList();
    final Intensite intensite;
    if (variations.isEmpty) {
      intensite = course ? Intensite.forte : Intensite.moyenne;
    } else {
      final moyenne = variations.reduce((a, b) => a + b) / variations.length;
      intensite = moyenne >= EstimateurIntensite.seuilForte
          ? Intensite.forte
          : moyenne >= EstimateurIntensite.seuilMoyenne
          ? Intensite.moyenne
          : Intensite.faible;
    }

    return PeriodeDetectee(
      cleType: course ? 'course' : 'marche',
      debut: mesures.first.$1.debut,
      fin: mesures.last.$1.fin,
      dureeActive: dureeActive,
      pas: mesures.fold(0, (total, m) => total + m.$1.pas),
      intensite: intensite,
    );
  }

  /// Abandonne la période en cours (début d'une séance en direct).
  void oublier() => _actives.clear();
}
