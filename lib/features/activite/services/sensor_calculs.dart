import 'dart:math';

import '../models/activity_type.dart';

// =============================================================================
// Calculs à partir des capteurs (classes et fonctions PURES, sans capteur
// réel : on leur donne des valeurs, elles répondent. Testées dans
// test/sensor_calculs_test.dart).
// =============================================================================

/// Accélération de la pesanteur (m/s²). Téléphone immobile : norme ≈ 9,81.
const double gravite = 9.81;

/// Norme du vecteur accélération : √(x² + y² + z²), en m/s².
double normeAcceleration(double x, double y, double z) =>
    sqrt(x * x + y * y + z * z);

// -----------------------------------------------------------------------------
// Distance et rythme
// -----------------------------------------------------------------------------

/// Longueur d'un pas = taille × coefficient (formule courante) :
///   - marche, randonnée : 0,415 × taille
///   - course            : 0,65 × taille
const double coefficientPasMarche = 0.415;
const double coefficientPasCourse = 0.65;

/// Taille utilisée si celle du membre est inconnue (en cm).
const double tailleParDefautCm = 170;

/// Distance parcourue en km = pas × longueur d'un pas.
double distanceKm({
  required int pas,
  required double? tailleCm,
  required bool course,
}) {
  final taille = (tailleCm == null || tailleCm <= 0)
      ? tailleParDefautCm
      : tailleCm;
  final coefficient = course ? coefficientPasCourse : coefficientPasMarche;
  final longueurPasMetres = taille / 100 * coefficient;
  return pas * longueurPasMetres / 1000;
}

/// Rythme en minutes par km (ex. 9.5 = 9 min 30 s par km).
/// null si la distance est trop petite pour être significative (< 10 m).
double? rythmeMinParKm(Duration dureeActive, double km) {
  if (km < 0.01) return null;
  return dureeActive.inSeconds / 60 / km;
}

/// Formate un rythme : 9.5 → « 9'30" /km ».
String formaterRythme(double? minParKm) {
  if (minParKm == null) return '—';
  final totalSecondes = (minParKm * 60).round();
  final minutes = totalSecondes ~/ 60;
  final secondes = (totalSecondes % 60).toString().padLeft(2, '0');
  return "$minutes'$secondes\" /km";
}

// -----------------------------------------------------------------------------
// Intensité estimée avec l'accéléromètre
// -----------------------------------------------------------------------------

/// Estime l'intensité à partir de la VARIATION de la norme de l'accélération
/// sur une fenêtre glissante de quelques secondes.
///
/// On calcule l'écart-type de la norme (en m/s²) :
///   - téléphone immobile ou mouvements lents : écart-type < 1,0   → faible
///   - marche, mouvements réguliers           : 1,0 à 3,0          → moyenne
///   - course, sauts, mouvements brusques     : > 3,0              → forte
/// Ces seuils sont des ordres de grandeur, à ajuster après des essais.
class EstimateurIntensite {
  EstimateurIntensite({this.fenetre = const Duration(seconds: 4)});

  static const double seuilMoyenne = 1.0;
  static const double seuilForte = 3.0;

  /// Durée de la fenêtre glissante.
  final Duration fenetre;
  final List<(DateTime, double)> _mesures = [];

  /// Ajoute une mesure (norme en m/s²) prise à [instant].
  void ajouter(double norme, DateTime instant) {
    _mesures.add((instant, norme));
    // On oublie les mesures plus anciennes que la fenêtre.
    final limite = instant.subtract(fenetre);
    _mesures.removeWhere((mesure) => mesure.$1.isBefore(limite));
  }

  /// Écart-type de la norme sur la fenêtre (0 s'il y a moins de 2 mesures).
  double get ecartType {
    if (_mesures.length < 2) return 0;
    final moyenne =
        _mesures.fold<double>(0, (s, m) => s + m.$2) / _mesures.length;
    final variance =
        _mesures.fold<double>(0, (s, m) => s + pow(m.$2 - moyenne, 2)) /
        _mesures.length;
    return sqrt(variance);
  }

  Intensite get intensite {
    final variation = ecartType;
    if (variation >= seuilForte) return Intensite.forte;
    if (variation >= seuilMoyenne) return Intensite.moyenne;
    return Intensite.faible;
  }
}

// -----------------------------------------------------------------------------
// Détection de pas avec l'accéléromètre (si pas de podomètre)
// -----------------------------------------------------------------------------

/// Compte les pas en détectant les PICS de la norme de l'accélération.
///
/// À chaque pas, le corps « rebondit » : la norme monte au-dessus de la
/// pesanteur (≈ 9,81) puis redescend. Principe :
///   1. on lisse la norme (moyenne glissante) pour enlever les tremblements ;
///   2. un pas est compté quand la norme lissée dépasse [seuilHaut] ;
///   3. il faut ensuite redescendre sous [seuilBas] avant le pas suivant
///      (hystérésis : un même pic n'est pas compté deux fois) ;
///   4. deux pas sont séparés d'au moins [intervalleMin] (au maximum
///      ≈ 3 pas par seconde, même en courant).
class DetecteurDePas {
  /// Seuil de détection d'un pic : pesanteur + 1,0 m/s².
  static const double seuilHaut = gravite + 1.0;

  /// Seuil de « retour au calme » entre deux pics.
  static const double seuilBas = gravite;

  /// Temps minimum entre deux pas.
  static const Duration intervalleMin = Duration(milliseconds: 300);

  /// Poids de la nouvelle mesure dans le lissage (0 à 1).
  static const double lissage = 0.3;

  double? _normeLissee;
  bool _dansUnPic = false;
  DateTime? _dernierPas;

  /// Ajoute une mesure ; renvoie true si un nouveau pas est détecté.
  bool ajouter(double norme, DateTime instant) {
    final precedente = _normeLissee ?? norme;
    final lissee = precedente + lissage * (norme - precedente);
    _normeLissee = lissee;

    if (!_dansUnPic && lissee > seuilHaut) {
      _dansUnPic = true;
      final dernier = _dernierPas;
      if (dernier == null || instant.difference(dernier) >= intervalleMin) {
        _dernierPas = instant;
        return true;
      }
    } else if (_dansUnPic && lissee < seuilBas) {
      _dansUnPic = false;
    }
    return false;
  }
}

// -----------------------------------------------------------------------------
// Étages avec le baromètre
// -----------------------------------------------------------------------------

/// Compte les étages MONTÉS à partir de la pression atmosphérique.
///
/// Près du sol, la pression baisse d'environ 0,12 hPa par mètre d'altitude.
/// Un étage ≈ 3 m ≈ 0,36 hPa. On compte un étage chaque fois que la pression
/// (lissée) a baissé de 0,36 hPa depuis la référence, puis on déplace la
/// référence. En descente, la référence suit sans compter d'étage.
class CompteurEtages {
  static const double hPaParEtage = 0.36;

  /// Tolérance (≈ 25 cm) : la pression lissée s'approche de la vraie valeur
  /// sans jamais l'atteindre exactement. Sans cette marge, une montée
  /// d'exactement 3 étages ne serait comptée que pour 2.
  static const double marge = 0.03;

  /// Lissage fort : la pression mesurée « bruite » de quelques centièmes.
  static const double lissage = 0.1;

  double? _pressionLissee;
  double? _reference;
  int etages = 0;

  double? get pressionLissee => _pressionLissee;

  /// Ajoute une mesure de pression (hPa).
  ///
  /// [compter] = false pendant une pause : on suit quand même la pression
  /// (pour que le lissage reste à jour), mais la référence suit aussi,
  /// donc les étages montés pendant la pause ne sont pas comptés.
  void ajouter(double pression, {bool compter = true}) {
    final precedente = _pressionLissee ?? pression;
    final lissee = precedente + lissage * (pression - precedente);
    _pressionLissee = lissee;
    _reference ??= lissee;

    if (!compter) {
      _reference = lissee;
      return;
    }

    // Montée : la pression a baissé d'au moins un étage.
    while (_reference! - lissee >= hPaParEtage - marge) {
      etages++;
      _reference = _reference! - hPaParEtage;
    }
    // Descente : on suit sans compter.
    while (lissee - _reference! >= hPaParEtage - marge) {
      _reference = _reference! + hPaParEtage;
    }
  }
}
