// =============================================================================
// Calculs du bilan énergétique (fonctions PURES)
// =============================================================================
//
// « Pure » veut dire : le résultat dépend uniquement des paramètres, sans
// base de données, sans date du jour cachée, sans réseau. C'est ce qui permet
// de les tester facilement (voir test/energy_calculator_test.dart).
//
// Vocabulaire :
//   - BMR (Basal Metabolic Rate) : calories brûlées au repos complet en 24 h.
//   - Calories dépensées : BMR + calories des activités du jour.
//   - Écart : calories consommées − calories dépensées.
//       écart > 0 → on a mangé plus que dépensé (surplus)
//       écart < 0 → on a dépensé plus que mangé (déficit)
//   - Objectif du jour : calories à consommer visées pour la journée.

/// Seuil de la règle « 3 jours de suite sous 4 000 pas ».
const int seuilPasFaible = 4000;

/// Seuil de la règle sur l'écart (en kcal).
const double seuilEcart = 400;

/// L'objectif ne peut pas varier de plus de 10 % d'un jour à l'autre.
const double variationMaxObjectif = 0.10;

/// Niveau d'activité utilisé si le profil n'en a pas (1.2 = sédentaire).
const double niveauActiviteParDefaut = 1.2;

/// Âge en années révolues à la [date] donnée.
///
/// Exemple : née le 01/01/2004 → 22 ans le 15/12/2026.
int calculerAge(DateTime naissance, DateTime date) {
  var age = date.year - naissance.year;
  // Si l'anniversaire n'est pas encore passé cette année, on retire 1.
  final anniversairePasse =
      date.month > naissance.month ||
      (date.month == naissance.month && date.day >= naissance.day);
  if (!anniversairePasse) age--;
  return age;
}

/// BMR selon la formule de Mifflin-St Jeor (1990) :
///
///     BMR = 10 × poids (kg) + 6,25 × taille (cm) − 5 × âge + 5     (homme)
///     BMR = 10 × poids (kg) + 6,25 × taille (cm) − 5 × âge − 161   (femme)
///
/// [sexe] : 'homme' ou 'femme' (toute autre valeur est traitée comme femme).
double calculerBmr({
  required double poidsKg,
  required double tailleCm,
  required int age,
  required String sexe,
}) {
  final base = 10 * poidsKg + 6.25 * tailleCm - 5 * age;
  final estHomme = sexe.trim().toLowerCase() == 'homme';
  return estHomme ? base + 5 : base - 161;
}

/// Calories dépensées = BMR + somme des calories des activités du jour
/// (ces calories sont déjà estimées par MET dans chaque activité).
double calculerCaloriesDepensees(
  double bmr,
  Iterable<double> caloriesActivites,
) {
  var total = bmr;
  for (final calories in caloriesActivites) {
    total += calories;
  }
  return total;
}

/// Écart = consommées − dépensées.
double calculerEcart({required double consommees, required double depensees}) {
  return consommees - depensees;
}

/// Objectif de calories à consommer pour la journée.
///
/// - Premier jour (aucun bilan précédent) : BMR × niveau d'activité.
/// - Ensuite : objectif précédent − écart précédent.
///   Exemple : objectif 2000, écart +300 (trop mangé) → 1700.
///   Mais la variation est limitée à ±10 % de l'objectif précédent
///   (ici entre 1800 et 2200) → 1800.
double calculerObjectifDuJour({
  required double bmr,
  required double niveauActivite,
  double? objectifPrecedent,
  double? ecartPrecedent,
}) {
  if (objectifPrecedent == null || ecartPrecedent == null) {
    return bmr * niveauActivite;
  }
  final propose = objectifPrecedent - ecartPrecedent;
  final minimum = objectifPrecedent * (1 - variationMaxObjectif);
  final maximum = objectifPrecedent * (1 + variationMaxObjectif);
  return propose.clamp(minimum, maximum).toDouble();
}

/// Recommandations par règles simples.
///
/// [pasTroisDerniersJours] : pas d'aujourd'hui, d'hier et d'avant-hier.
/// Un jour SANS DONNÉES (ni activité ni bilan) vaut null : il ne compte pas.
/// S'il y a moins de 3 jours de données, la règle 1 ne s'applique pas
/// (on ne conseille pas de marcher à quelqu'un qui vient d'installer l'appli).
///
/// Règles :
///   1. 3 jours de suite sous 4 000 pas      → marche de 20 minutes
///   2. écart > +400 kcal                    → dîner léger
///   3. écart < −400 kcal                    → bien manger
///   4. objectif de pas du jour atteint      → bravo
/// Si aucune règle ne s'applique : message d'encouragement.
List<String> calculerRecommandations({
  required List<int?> pasTroisDerniersJours,
  required double ecart,
  required int pasDuJour,
  required int pasVises,
}) {
  final recommandations = <String>[];

  // On ne garde que les jours qui ont des données (les null sont retirés).
  final joursAvecDonnees = pasTroisDerniersJours
      .take(3)
      .whereType<int>()
      .toList();
  if (joursAvecDonnees.length == 3 &&
      joursAvecDonnees.every((pas) => pas < seuilPasFaible)) {
    recommandations.add(
      'Moins de 4 000 pas 3 jours de suite : '
      'faites une marche de 20 minutes.',
    );
  }

  if (ecart > seuilEcart) {
    recommandations.add(
      'Vous avez consommé ${ecart.round()} kcal de plus que dépensé : '
      'privilégiez un dîner léger.',
    );
  } else if (ecart < -seuilEcart) {
    recommandations.add(
      'Vous avez dépensé ${(-ecart).round()} kcal de plus que consommé : '
      'pensez à bien manger.',
    );
  }

  if (pasVises > 0 && pasDuJour >= pasVises) {
    recommandations.add(
      'Bravo ! Objectif de pas atteint ($pasDuJour / $pasVises).',
    );
  }

  if (recommandations.isEmpty) {
    recommandations.add('Journée équilibrée, continuez comme ça !');
  }
  return recommandations;
}
