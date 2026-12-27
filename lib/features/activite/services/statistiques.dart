import 'dart:math';

import '../models/activity.dart';
import '../models/activity_type.dart';
import '../models/daily_report.dart';
import 'compteur_pas_journalier.dart';

// =============================================================================
// Calculs des statistiques et du tableau de bord (fonctions PURES)
// =============================================================================
//
// Comme energy_calculator.dart : aucun accès à la base ni à la date du jour,
// tout est passé en paramètre. Les tests sont dans test/statistiques_test.dart.

/// Les chiffres d'UN jour.
class JourStat {
  const JourStat({
    required this.jour,
    this.pas = 0,
    this.etages = 0,
    this.aDesDonnees = false,
    this.bilan,
  });

  final DateTime jour;

  /// max(pas passifs, somme des pas des activités), ou les pas du bilan.
  final int pas;
  final int etages;

  /// false = ni activité, ni pas passifs, ni bilan (jour « vide »).
  final bool aDesDonnees;

  /// Bilan énergétique du jour, s'il a été généré.
  final DailyReport? bilan;

  double? get depensees => bilan?.caloriesDepensees;
  double? get consommees => bilan?.caloriesConsommees;
  double? get ecart => bilan?.ecart;
}

/// Les [nombre] jours qui finissent par [dernier] (inclus), du plus ancien
/// au plus récent. DateTime(a, m, j - i) gère les changements de mois.
List<DateTime> joursDePeriode(DateTime dernier, int nombre) {
  final fin = jourSeul(dernier);
  return [
    for (var i = nombre - 1; i >= 0; i--)
      DateTime(fin.year, fin.month, fin.day - i),
  ];
}

/// Construit les chiffres de chaque jour de [jours].
///
/// - Pas = max(pas passifs, somme des pas des activités), comme partout.
/// - Un jour sans activité ni pas passifs reprend les pas de son bilan.
/// - Un jour sans aucune donnée vaut 0 (aDesDonnees = false).
List<JourStat> construireJours({
  required List<DateTime> jours,
  required List<Activity> activites,
  required Map<String, int> pasPassifs, // clé : cleDuJour(jour)
  required List<DailyReport> bilans,
}) {
  final bilanParJour = {for (final b in bilans) cleDuJour(b.date): b};
  return [
    for (final jour in jours)
      () {
        final cle = cleDuJour(jour);
        final duJour = activites
            .where((a) => cleDuJour(a.debut) == cle)
            .toList();
        final passifs = pasPassifs[cle];
        final bilan = bilanParJour[cle];
        final pasActivites = duJour.fold<int>(0, (t, a) => t + a.pas);
        final etages = duJour.fold<int>(0, (t, a) => t + a.etages);
        final aDesActivites = duJour.isNotEmpty || passifs != null;
        return JourStat(
          jour: jour,
          pas: aDesActivites
              ? pasEffectifs(pasPassifs: passifs, pasActivites: pasActivites)
              : (bilan?.pas ?? 0),
          etages: aDesActivites ? etages : (bilan?.etages ?? 0),
          aDesDonnees: aDesActivites || bilan != null,
          bilan: bilan,
        );
      }(),
  ];
}

// -----------------------------------------------------------------------------
// Objectif de pas
// -----------------------------------------------------------------------------

/// Résumé de l'objectif de pas sur une période.
class ResumeObjectif {
  const ResumeObjectif({
    required this.joursAtteints,
    required this.nombreDeJours,
    required this.meilleureSerie,
  });

  final int joursAtteints;
  final int nombreDeJours;

  /// Plus grand nombre de jours CONSÉCUTIFS où l'objectif est atteint.
  final int meilleureSerie;

  /// Pourcentage arrondi (0 s'il n'y a aucun jour).
  int get pourcentage =>
      nombreDeJours == 0 ? 0 : (joursAtteints * 100 / nombreDeJours).round();
}

/// [pasParJour] : du plus ancien au plus récent. Un objectif ≤ 0 n'est
/// jamais « atteint » (évite 100 % sans rien faire).
ResumeObjectif resumerObjectif(List<int> pasParJour, int objectif) {
  var atteints = 0;
  var serie = 0;
  var meilleure = 0;
  for (final pas in pasParJour) {
    if (objectif > 0 && pas >= objectif) {
      atteints++;
      serie++;
      meilleure = max(meilleure, serie);
    } else {
      serie = 0;
    }
  }
  return ResumeObjectif(
    joursAtteints: atteints,
    nombreDeJours: pasParJour.length,
    meilleureSerie: meilleure,
  );
}

// -----------------------------------------------------------------------------
// Répartition par catégorie (camembert)
// -----------------------------------------------------------------------------

/// Ce que mesure le camembert.
enum MesureRepartition {
  temps('Temps'),
  calories('Calories');

  const MesureRepartition(this.libelle);
  final String libelle;
}

/// Une part du camembert.
class PartCategorie {
  const PartCategorie(this.categorie, this.valeur, this.pourcentage);
  final CategorieActivite categorie;

  /// Minutes (temps) ou kcal (calories).
  final double valeur;
  final double pourcentage;
}

/// Répartition des activités par catégorie, de la plus grande part à la
/// plus petite. Les catégories à 0 sont retirées. Liste vide si rien.
List<PartCategorie> repartitionParCategorie(
  List<Activity> activites,
  MesureRepartition mesure,
) {
  final totaux = <CategorieActivite, double>{};
  for (final a in activites) {
    final categorie = ActivityType.depuisCle(a.type).categorie;
    final valeur = mesure == MesureRepartition.temps
        ? a.dureeEffective.inSeconds / 60
        : a.calories;
    if (valeur <= 0) continue;
    totaux[categorie] = (totaux[categorie] ?? 0) + valeur;
  }
  final total = totaux.values.fold<double>(0, (t, v) => t + v);
  if (total <= 0) return [];
  final parts = [
    for (final e in totaux.entries)
      PartCategorie(e.key, e.value, e.value * 100 / total),
  ]..sort((a, b) => b.valeur.compareTo(a.valeur));
  return parts;
}

// -----------------------------------------------------------------------------
// Chiffres clés
// -----------------------------------------------------------------------------

class ChiffresCles {
  const ChiffresCles({
    required this.totalPas,
    required this.distanceKm,
    required this.caloriesActivites,
    required this.tempsActif,
    required this.nombreDeJours,
    required this.nombreActivites,
  });

  final int totalPas;
  final double distanceKm;
  final double caloriesActivites;
  final Duration tempsActif;
  final int nombreDeJours;
  final int nombreActivites;

  int get pasParJour =>
      nombreDeJours == 0 ? 0 : (totalPas / nombreDeJours).round();
  Duration get tempsActifParJour => nombreDeJours == 0
      ? Duration.zero
      : Duration(seconds: tempsActif.inSeconds ~/ nombreDeJours);
}

/// Total de pas des [jours] (déjà sans double comptage) et totaux des
/// [activites] de la période.
ChiffresCles calculerChiffresCles(
  List<JourStat> jours,
  List<Activity> activites,
) {
  return ChiffresCles(
    totalPas: jours.fold(0, (t, j) => t + j.pas),
    distanceKm: activites.fold(0.0, (t, a) => t + (a.distanceKm ?? 0)),
    caloriesActivites: activites.fold(0.0, (t, a) => t + a.calories),
    tempsActif: activites.fold(Duration.zero, (t, a) => t + a.dureeEffective),
    nombreDeJours: jours.length,
    nombreActivites: activites.length,
  );
}

// -----------------------------------------------------------------------------
// Tableau de bord du jour
// -----------------------------------------------------------------------------

/// Intensité qui a duré le plus longtemps (activités dont l'intensité est
/// connue). null si aucune activité n'a d'intensité.
/// En cas d'égalité, la plus forte l'emporte.
Intensite? intensiteDominante(List<Activity> activites) {
  final durees = <Intensite, int>{};
  for (final a in activites) {
    final intensite = a.intensite;
    if (intensite == null) continue;
    durees[intensite] = (durees[intensite] ?? 0) + a.dureeEffective.inSeconds;
  }
  Intensite? dominante;
  for (final intensite in Intensite.values) {
    final duree = durees[intensite];
    if (duree == null) continue;
    if (dominante == null || duree >= durees[dominante]!) dominante = intensite;
  }
  return dominante;
}

/// Temps actif total (durée active des séances, sans les pauses).
Duration tempsActif(List<Activity> activites) =>
    activites.fold(Duration.zero, (t, a) => t + a.dureeEffective);

/// Progression entre 0 et 1 (pour l'anneau). Objectif ≤ 0 → 0.
double progression(int valeur, int objectif) =>
    objectif <= 0 ? 0 : (valeur / objectif).clamp(0, 1).toDouble();

// -----------------------------------------------------------------------------
// Affichage des nombres
// -----------------------------------------------------------------------------

/// « 12345 » → « 12 345 » (espace insécable fine, comme en français).
String formaterEntier(num valeur) {
  final texte = valeur.round().abs().toString();
  final groupes = <String>[];
  for (var fin = texte.length; fin > 0; fin -= 3) {
    groupes.insert(0, texte.substring(max(0, fin - 3), fin));
  }
  return '${valeur.round() < 0 ? '−' : ''}${groupes.join(' ')}';
}

/// Valeur courte pour les axes des graphiques : 850, « 8k », « 12,5k ».
String formaterCompact(double valeur) {
  if (valeur.abs() < 1000) return valeur.round().toString();
  final milliers = valeur / 1000;
  final texte = milliers == milliers.roundToDouble()
      ? milliers.round().toString()
      : milliers.toStringAsFixed(1).replaceAll('.', ',');
  return '${texte}k';
}
