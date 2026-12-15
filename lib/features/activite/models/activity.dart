import 'activity_type.dart';

/// Une activité physique (une ligne de la table `activities`).
class Activity {
  const Activity({
    this.id,
    required this.memberId,
    required this.type,
    required this.debut,
    required this.fin,
    this.pas = 0,
    this.etages = 0,
    this.calories = 0,
    this.source = 'manuel',
    this.caloriesEstimees = true,
    this.distanceKm,
    this.intensite,
    this.description,
    this.dureeActiveSecondes,
  });

  final int? id;
  final int memberId;

  /// Clé du catalogue (voir ActivityType), ex. 'marche', 'tennis_de_table'.
  final String type;
  final DateTime debut;
  final DateTime fin;
  final int pas;
  final int etages;
  final double calories;

  /// 'capteur' ou 'manuel'
  final String source;

  // ----- Colonnes ajoutées en v2 -----

  /// true = calories calculées automatiquement, false = modifiées à la main.
  final bool caloriesEstimees;

  /// Distance en km (la natation est saisie en mètres puis convertie).
  final double? distanceKm;
  final Intensite? intensite;

  /// Texte libre (activité « autre »).
  final String? description;

  // ----- Colonne ajoutée en v3 -----

  /// Durée active d'une séance en secondes, SANS les pauses.
  /// null pour une activité saisie à la main (ou d'avant la v3).
  final int? dureeActiveSecondes;

  /// Durée entre le début et la fin (pauses comprises).
  Duration get duree => fin.difference(debut);

  /// Durée à utiliser pour l'affichage et les calculs : la durée active si
  /// elle est connue, sinon fin − début.
  Duration get dureeEffective {
    final active = dureeActiveSecondes;
    return active == null ? duree : Duration(seconds: active);
  }

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'member_id': memberId,
      'type': type,
      'debut': debut.toIso8601String(),
      'fin': fin.toIso8601String(),
      'pas': pas,
      'etages': etages,
      'calories': calories,
      'source': source,
      'calories_estimees': caloriesEstimees ? 1 : 0,
      'distance_km': distanceKm,
      'intensite': intensite?.name,
      'description': description,
      'duree_active': dureeActiveSecondes,
    };
  }

  /// Lit une ligne SQLite. Les colonnes v2 absentes ou vides prennent une
  /// valeur par défaut : les anciennes activités restent donc lisibles.
  factory Activity.fromMap(Map<String, Object?> map) {
    return Activity(
      id: map['id'] as int?,
      memberId: map['member_id'] as int,
      type: map['type'] as String,
      debut: DateTime.parse(map['debut'] as String),
      fin: DateTime.parse(map['fin'] as String),
      pas: ((map['pas'] as num?) ?? 0).toInt(),
      etages: ((map['etages'] as num?) ?? 0).toInt(),
      calories: ((map['calories'] as num?) ?? 0).toDouble(),
      source: map['source'] as String? ?? 'manuel',
      caloriesEstimees: ((map['calories_estimees'] as num?) ?? 1) == 1,
      distanceKm: (map['distance_km'] as num?)?.toDouble(),
      intensite: Intensite.depuisNom(map['intensite'] as String?),
      description: map['description'] as String?,
      dureeActiveSecondes: (map['duree_active'] as num?)?.toInt(),
    );
  }
}
