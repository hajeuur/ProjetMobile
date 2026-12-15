import 'package:flutter/material.dart';

// ===========================================================================
// Catalogue des activités physiques
// ===========================================================================
//
// Les valeurs MET (« Metabolic Equivalent of Task ») sont des moyennes tirées
// du Compendium of Physical Activities (Ainsworth et al., mise à jour 2011 et
// version 2024 : https://pacompendium.com).
//
// 1 MET = l'énergie dépensée au repos (environ 1 kcal par kg et par heure).
// Une activité à 7 MET dépense donc environ 7 fois plus qu'au repos.
//
// Formule utilisée pour estimer les calories :
//     calories = MET × coefficient d'intensité × poids (kg) × durée (heures)

/// Les champs de saisie utiles selon l'activité.
enum ChampActivite {
  pas, // nombre de pas
  distanceKm, // distance en kilomètres
  distanceM, // distance en mètres (natation)
  etages, // étages montés
  intensite, // faible / moyenne / forte
  description, // texte libre (activité « autre »)
}

/// Intensité de l'effort : elle multiplie le MET moyen.
enum Intensite {
  faible('Faible', 0.75),
  moyenne('Moyenne', 1.0),
  forte('Forte', 1.25);

  const Intensite(this.libelle, this.coefficient);

  final String libelle;
  final double coefficient;

  /// Retrouve une intensité à partir du texte enregistré en base
  /// ('faible', 'moyenne', 'forte'). Renvoie null si inconnu ou vide.
  static Intensite? depuisNom(String? nom) {
    for (final intensite in values) {
      if (intensite.name == nom) return intensite;
    }
    return null;
  }
}

/// Les grandes familles d'activités (grille de l'écran Exercice).
enum CategorieActivite {
  cardio('Marche et cardio', Icons.directions_run),
  aquatique('Aquatique', Icons.pool),
  collectifs('Sports collectifs', Icons.sports_soccer),
  raquette('Raquette', Icons.sports_tennis),
  combat('Combat', Icons.sports_mma),
  force('Force et souplesse', Icons.fitness_center),
  loisirs('Danse et loisirs', Icons.celebration),
  autre('Autre', Icons.more_horiz);

  const CategorieActivite(this.libelle, this.icone);

  final String libelle;
  final IconData icone;
}

// Listes de champs réutilisées dans le catalogue (pour éviter les répétitions).
const _pasEtDistance = [ChampActivite.pas, ChampActivite.distanceKm];
const _distanceKm = [ChampActivite.distanceKm];
const _intensite = [ChampActivite.intensite];

/// Un type d'activité du catalogue.
class ActivityType {
  const ActivityType({
    required this.cle,
    required this.libelle,
    required this.icone,
    required this.categorie,
    required this.met,
    this.champs = _intensite, // par défaut : seulement l'intensité
    this.termeApi,
  });

  /// Valeur enregistrée dans la colonne `type` (sans accent ni espace).
  final String cle;

  /// Texte affiché à l'écran.
  final String libelle;
  final IconData icone;
  final CategorieActivite categorie;

  /// MET moyen (Compendium of Physical Activities).
  final double met;

  /// Champs à afficher dans le formulaire pour cette activité.
  final List<ChampActivite> champs;

  /// Terme de recherche ANGLAIS envoyé à l'API Ninjas (paramètre
  /// `activity`). L'API accepte un nom partiel : « skiing » trouve
  /// « downhill skiing ». null = activité absente de l'API (immobile,
  /// autre) : on utilise directement la formule MET.
  final String? termeApi;

  bool aLeChamp(ChampActivite champ) => champs.contains(champ);

  /// MET corrigé par l'intensité.
  /// Si l'activité n'a pas de champ « intensité » (ex. marche, natation),
  /// on garde le MET moyen.
  double metAjuste(Intensite intensite) {
    if (!aLeChamp(ChampActivite.intensite)) return met;
    return met * intensite.coefficient;
  }

  // -------------------------------------------------------------------------
  // Le catalogue complet (40 activités)
  // -------------------------------------------------------------------------
  static const List<ActivityType> tous = [
    // ----- Marche et cardio -----
    ActivityType(
      cle: 'marche',
      termeApi: 'walking',
      libelle: 'Marche',
      icone: Icons.directions_walk,
      categorie: CategorieActivite.cardio,
      met: 3.5,
      champs: _pasEtDistance,
    ),
    ActivityType(
      cle: 'course',
      termeApi: 'running',
      libelle: 'Course',
      icone: Icons.directions_run,
      categorie: CategorieActivite.cardio,
      met: 9.8,
      champs: _pasEtDistance,
    ),
    ActivityType(
      cle: 'randonnee',
      termeApi: 'hiking',
      libelle: 'Randonnée',
      icone: Icons.hiking,
      categorie: CategorieActivite.cardio,
      met: 6.0,
      champs: _pasEtDistance,
    ),
    ActivityType(
      cle: 'escaliers',
      termeApi: 'stair climbing',
      libelle: 'Escaliers',
      icone: Icons.stairs,
      categorie: CategorieActivite.cardio,
      met: 8.0,
      champs: [ChampActivite.etages, ChampActivite.pas],
    ),
    ActivityType(
      cle: 'velo',
      termeApi: 'cycling',
      libelle: 'Vélo',
      icone: Icons.directions_bike,
      categorie: CategorieActivite.cardio,
      met: 7.5,
      champs: _distanceKm,
    ),
    ActivityType(
      cle: 'velo_appartement',
      termeApi: 'stationary cycling',
      libelle: 'Vélo d’appartement',
      icone: Icons.pedal_bike,
      categorie: CategorieActivite.cardio,
      met: 6.8,
    ),
    ActivityType(
      cle: 'elliptique',
      termeApi: 'elliptical',
      libelle: 'Elliptique',
      icone: Icons.directions_run,
      categorie: CategorieActivite.cardio,
      met: 5.0,
    ),
    ActivityType(
      cle: 'rameur',
      termeApi: 'rowing machine',
      libelle: 'Rameur',
      icone: Icons.rowing,
      categorie: CategorieActivite.cardio,
      met: 7.0,
      champs: _distanceKm,
    ),
    ActivityType(
      cle: 'corde_a_sauter',
      termeApi: 'jumping rope',
      libelle: 'Corde à sauter',
      icone: Icons.sports,
      categorie: CategorieActivite.cardio,
      met: 11.8,
    ),
    ActivityType(
      cle: 'hiit',
      termeApi: 'circuit training',
      libelle: 'HIIT',
      icone: Icons.bolt,
      categorie: CategorieActivite.cardio,
      met: 8.0,
    ),

    // ----- Aquatique -----
    ActivityType(
      cle: 'natation',
      termeApi: 'swimming',
      libelle: 'Natation',
      icone: Icons.pool,
      categorie: CategorieActivite.aquatique,
      met: 6.0,
      champs: [ChampActivite.distanceM],
    ),
    ActivityType(
      cle: 'aquagym',
      termeApi: 'water aerobics',
      libelle: 'Aquagym',
      icone: Icons.water,
      categorie: CategorieActivite.aquatique,
      met: 5.5,
    ),

    // ----- Sports collectifs -----
    ActivityType(
      cle: 'football',
      termeApi: 'soccer',
      libelle: 'Football',
      icone: Icons.sports_soccer,
      categorie: CategorieActivite.collectifs,
      met: 7.0,
    ),
    ActivityType(
      cle: 'basketball',
      termeApi: 'basketball',
      libelle: 'Basketball',
      icone: Icons.sports_basketball,
      categorie: CategorieActivite.collectifs,
      met: 6.5,
    ),
    ActivityType(
      cle: 'handball',
      termeApi: 'handball',
      libelle: 'Handball',
      icone: Icons.sports_handball,
      categorie: CategorieActivite.collectifs,
      met: 8.0,
    ),
    ActivityType(
      cle: 'volleyball',
      termeApi: 'volleyball',
      libelle: 'Volleyball',
      icone: Icons.sports_volleyball,
      categorie: CategorieActivite.collectifs,
      met: 4.0,
    ),
    ActivityType(
      cle: 'rugby',
      termeApi: 'rugby',
      libelle: 'Rugby',
      icone: Icons.sports_rugby,
      categorie: CategorieActivite.collectifs,
      met: 8.3,
    ),

    // ----- Raquette -----
    ActivityType(
      cle: 'tennis',
      termeApi: 'tennis',
      libelle: 'Tennis',
      icone: Icons.sports_tennis,
      categorie: CategorieActivite.raquette,
      met: 7.3,
    ),
    ActivityType(
      cle: 'badminton',
      termeApi: 'badminton',
      libelle: 'Badminton',
      icone: Icons.sports_tennis,
      categorie: CategorieActivite.raquette,
      met: 5.5,
    ),
    ActivityType(
      cle: 'tennis_de_table',
      termeApi: 'table tennis',
      libelle: 'Tennis de table',
      icone: Icons.sports_tennis,
      categorie: CategorieActivite.raquette,
      met: 4.0,
    ),
    ActivityType(
      cle: 'padel',
      termeApi: 'racquetball',
      libelle: 'Padel',
      icone: Icons.sports_tennis,
      categorie: CategorieActivite.raquette,
      met: 6.0,
    ),

    // ----- Combat -----
    ActivityType(
      cle: 'boxe',
      termeApi: 'boxing',
      libelle: 'Boxe',
      icone: Icons.sports_mma,
      categorie: CategorieActivite.combat,
      met: 7.8,
    ),
    ActivityType(
      cle: 'arts_martiaux',
      termeApi: 'martial arts',
      libelle: 'Arts martiaux',
      icone: Icons.sports_martial_arts,
      categorie: CategorieActivite.combat,
      met: 10.3,
    ),
    ActivityType(
      cle: 'lutte',
      termeApi: 'wrestling',
      libelle: 'Lutte',
      icone: Icons.sports_kabaddi,
      categorie: CategorieActivite.combat,
      met: 6.0,
    ),
    ActivityType(
      cle: 'escrime',
      termeApi: 'fencing',
      libelle: 'Escrime',
      icone: Icons.sports_kabaddi,
      categorie: CategorieActivite.combat,
      met: 6.0,
    ),

    // ----- Force et souplesse -----
    ActivityType(
      cle: 'musculation',
      termeApi: 'weight lifting',
      libelle: 'Musculation',
      icone: Icons.fitness_center,
      categorie: CategorieActivite.force,
      met: 5.0,
    ),
    ActivityType(
      cle: 'gymnastique',
      termeApi: 'gymnastics',
      libelle: 'Gymnastique',
      icone: Icons.sports_gymnastics,
      categorie: CategorieActivite.force,
      met: 3.8,
    ),
    ActivityType(
      cle: 'pilates',
      termeApi: 'pilates',
      libelle: 'Pilates',
      icone: Icons.self_improvement,
      categorie: CategorieActivite.force,
      met: 3.0,
    ),
    ActivityType(
      cle: 'yoga',
      termeApi: 'yoga',
      libelle: 'Yoga',
      icone: Icons.self_improvement,
      categorie: CategorieActivite.force,
      met: 2.5,
    ),
    ActivityType(
      cle: 'etirements',
      termeApi: 'stretching',
      libelle: 'Étirements',
      icone: Icons.accessibility_new,
      categorie: CategorieActivite.force,
      met: 2.3,
    ),

    // ----- Danse et loisirs -----
    ActivityType(
      cle: 'danse',
      termeApi: 'dancing',
      libelle: 'Danse',
      icone: Icons.music_note,
      categorie: CategorieActivite.loisirs,
      met: 5.0,
    ),
    ActivityType(
      cle: 'bowling',
      termeApi: 'bowling',
      libelle: 'Bowling',
      icone: Icons.sports_baseball,
      categorie: CategorieActivite.loisirs,
      met: 3.8,
    ),
    ActivityType(
      cle: 'equitation',
      termeApi: 'horseback riding',
      libelle: 'Équitation',
      icone: Icons.pets,
      categorie: CategorieActivite.loisirs,
      met: 5.5,
    ),
    ActivityType(
      cle: 'golf',
      termeApi: 'golf',
      libelle: 'Golf',
      icone: Icons.sports_golf,
      categorie: CategorieActivite.loisirs,
      met: 4.8,
    ),
    ActivityType(
      cle: 'escalade',
      termeApi: 'rock climbing',
      libelle: 'Escalade',
      icone: Icons.terrain,
      categorie: CategorieActivite.loisirs,
      met: 8.0,
    ),
    ActivityType(
      cle: 'athletisme',
      termeApi: 'track and field',
      libelle: 'Athlétisme',
      icone: Icons.sports_score,
      categorie: CategorieActivite.loisirs,
      met: 6.0,
    ),
    ActivityType(
      cle: 'patinage',
      termeApi: 'ice skating',
      libelle: 'Patinage',
      icone: Icons.ice_skating,
      categorie: CategorieActivite.loisirs,
      met: 7.0,
    ),
    ActivityType(
      cle: 'ski',
      termeApi: 'skiing',
      libelle: 'Ski',
      icone: Icons.downhill_skiing,
      categorie: CategorieActivite.loisirs,
      met: 7.0,
    ),

    // ----- Autre -----
    ActivityType(
      cle: 'immobile',
      libelle: 'Immobile',
      icone: Icons.event_seat,
      categorie: CategorieActivite.autre,
      met: 1.3,
    ),
    ActivityType(
      cle: 'autre',
      libelle: 'Autre',
      icone: Icons.more_horiz,
      categorie: CategorieActivite.autre,
      met: 4.0,
      champs: [ChampActivite.intensite, ChampActivite.description],
    ),
  ];

  /// Retrouve un type à partir de sa clé.
  /// Si la clé est inconnue (ancienne donnée, capteur…), on renvoie « Autre ».
  static ActivityType depuisCle(String cle) {
    return tous.firstWhere((type) => type.cle == cle, orElse: () => tous.last);
  }

  /// Recherche dans le catalogue (sans tenir compte des majuscules ni des
  /// accents : « velo » trouve « Vélo »). Résultat trié par ordre alphabétique.
  static List<ActivityType> rechercher(
    String texte, {
    CategorieActivite? categorie,
  }) {
    final recherche = sansAccents(texte.trim());
    final resultat = tous.where((type) {
      if (categorie != null && type.categorie != categorie) return false;
      return sansAccents(type.libelle).contains(recherche);
    }).toList();
    resultat.sort(
      (a, b) => sansAccents(a.libelle).compareTo(sansAccents(b.libelle)),
    );
    return resultat;
  }
}

/// Met le texte en minuscules et enlève les accents (« Étirements » → « etirements »).
String sansAccents(String texte) {
  const remplacements = {
    'à': 'a',
    'â': 'a',
    'ä': 'a',
    'á': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'î': 'i',
    'ï': 'i',
    'í': 'i',
    'ô': 'o',
    'ö': 'o',
    'ó': 'o',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ú': 'u',
    'ç': 'c',
    'ñ': 'n',
    'œ': 'oe',
    'æ': 'ae',
  };
  final resultat = StringBuffer();
  for (final lettre in texte.toLowerCase().split('')) {
    resultat.write(remplacements[lettre] ?? lettre);
  }
  return resultat.toString();
}

/// Formate une date en « jj/mm/aaaa hh:mm » (sans package supplémentaire).
String formaterDateHeure(DateTime date) {
  String deuxChiffres(int n) => n.toString().padLeft(2, '0');
  return '${deuxChiffres(date.day)}/${deuxChiffres(date.month)}/${date.year} '
      '${deuxChiffres(date.hour)}:${deuxChiffres(date.minute)}';
}

/// Formate une durée en « 1 h 05 min », « 45 min » ou « 40 s ».
String formaterDuree(Duration duree) {
  if (duree.inMinutes == 0) return '${duree.inSeconds} s';
  final heures = duree.inHours;
  final minutes = duree.inMinutes % 60;
  if (heures == 0) return '$minutes min';
  return '$heures h ${minutes.toString().padLeft(2, '0')} min';
}
