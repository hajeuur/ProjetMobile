import 'dart:convert';

/// Membre du foyer rattaché à un compte utilisateur.
class HouseholdMember {
  HouseholdMember({
    this.id,
    required this.userId,
    required this.name,
    List<String> allergies = const [],
    List<String> diets = const [],
    this.calorieTarget = defaultCalorieTarget,
    DateTime? createdAt,
    // Ajouté pour la Gestion 6 : profil santé (facultatif).
    this.birthDate,
    this.sex,
    this.weightKg,
    this.heightCm,
    this.activityLevel,
  })  : allergies = List.unmodifiable(allergies),
        diets = List.unmodifiable(diets),
        createdAt = createdAt ?? DateTime.now();

  static const double defaultCalorieTarget = 2000;

  final int? id;
  final int userId;
  final String name;
  final List<String> allergies;
  final List<String> diets;
  final double calorieTarget;
  final DateTime createdAt;

  // ---- Ajouté pour la Gestion 6 (Activité et Santé) : profil santé ----
  // Utilisé pour le métabolisme de base (BMR). Tout est facultatif (null).

  /// Date de naissance (seul le jour compte).
  final DateTime? birthDate;

  /// 'femme' ou 'homme' (voir [sexes]).
  final String? sex;

  /// Poids en kg.
  final double? weightKg;

  /// Taille en cm.
  final double? heightCm;

  /// Coefficient de niveau d'activité (voir [activityLevels]).
  final double? activityLevel;

  /// Ajouté pour la Gestion 6 : valeurs possibles de [sex].
  static const sexes = {'femme': 'Femme', 'homme': 'Homme'};

  /// Ajouté pour la Gestion 6 : niveaux d'activité (coefficients de
  /// Mifflin-St Jeor) et leur libellé. Une liste (et non une Map) : Dart
  /// n'accepte pas de clés `double` dans une Map constante.
  static const activityLevels = <(double, String)>[
    (1.2, 'Sédentaire (peu ou pas de sport)'),
    (1.375, 'Légèrement actif (1 à 3 séances/semaine)'),
    (1.55, 'Modérément actif (3 à 5 séances/semaine)'),
    (1.725, 'Très actif (6 à 7 séances/semaine)'),
    (1.9, 'Extrêmement actif (travail physique + sport)'),
  ];

  /// Ajouté pour la Gestion 6 : vrai si [level] fait partie de la liste.
  static bool isKnownActivityLevel(double? level) =>
      activityLevels.any((e) => e.$1 == level);

  HouseholdMember copyWith({
    int? id,
    int? userId,
    String? name,
    List<String>? allergies,
    List<String>? diets,
    double? calorieTarget,
    DateTime? createdAt,
    DateTime? birthDate,
    String? sex,
    double? weightKg,
    double? heightCm,
    double? activityLevel,
  }) =>
      HouseholdMember(
        id: id ?? this.id,
        userId: userId ?? this.userId,
        name: name ?? this.name,
        allergies: allergies ?? this.allergies,
        diets: diets ?? this.diets,
        calorieTarget: calorieTarget ?? this.calorieTarget,
        createdAt: createdAt ?? this.createdAt,
        birthDate: birthDate ?? this.birthDate,
        sex: sex ?? this.sex,
        weightKg: weightKg ?? this.weightKg,
        heightCm: heightCm ?? this.heightCm,
        activityLevel: activityLevel ?? this.activityLevel,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'user_id': userId,
        'name': name,
        'allergies': jsonEncode(allergies),
        'diets': jsonEncode(diets),
        'calorie_target': calorieTarget,
        'created_at': createdAt.toIso8601String(),
        // Ajouté pour la Gestion 6 : profil santé (NULL si non renseigné).
        'birth_date': birthDate == null ? null : _dateOnly(birthDate!),
        'sex': sex,
        'weight_kg': weightKg,
        'height_cm': heightCm,
        'activity_level': activityLevel,
      };

  factory HouseholdMember.fromMap(Map<String, Object?> m) => HouseholdMember(
        id: m['id'] as int?,
        userId: m['user_id'] as int,
        name: m['name'] as String,
        allergies: _decodeStringList(m['allergies']),
        diets: _decodeStringList(m['diets']),
        calorieTarget: ((m['calorie_target'] as num?) ?? defaultCalorieTarget).toDouble(),
        createdAt: DateTime.parse(m['created_at'] as String),
        // Ajouté pour la Gestion 6 : colonnes absentes ou vides → null.
        birthDate: DateTime.tryParse(m['birth_date'] as String? ?? ''),
        sex: m['sex'] as String?,
        weightKg: (m['weight_kg'] as num?)?.toDouble(),
        heightCm: (m['height_cm'] as num?)?.toDouble(),
        activityLevel: (m['activity_level'] as num?)?.toDouble(),
      );

  /// Ajouté pour la Gestion 6 : date au format AAAA-MM-JJ.
  static String _dateOnly(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static List<String> _decodeStringList(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [for (final item in decoded) if (item != null) item.toString()];
  }

  @override
  String toString() =>
      'HouseholdMember(id: $id, userId: $userId, name: $name, allergies: $allergies, diets: $diets, calorieTarget: $calorieTarget)';
}
