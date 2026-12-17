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

  HouseholdMember copyWith({
    int? id,
    int? userId,
    String? name,
    List<String>? allergies,
    List<String>? diets,
    double? calorieTarget,
    DateTime? createdAt,
  }) =>
      HouseholdMember(
        id: id ?? this.id,
        userId: userId ?? this.userId,
        name: name ?? this.name,
        allergies: allergies ?? this.allergies,
        diets: diets ?? this.diets,
        calorieTarget: calorieTarget ?? this.calorieTarget,
        createdAt: createdAt ?? this.createdAt,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'user_id': userId,
        'name': name,
        'allergies': jsonEncode(allergies),
        'diets': jsonEncode(diets),
        'calorie_target': calorieTarget,
        'created_at': createdAt.toIso8601String(),
      };

  factory HouseholdMember.fromMap(Map<String, Object?> m) => HouseholdMember(
        id: m['id'] as int?,
        userId: m['user_id'] as int,
        name: m['name'] as String,
        allergies: _decodeStringList(m['allergies']),
        diets: _decodeStringList(m['diets']),
        calorieTarget: ((m['calorie_target'] as num?) ?? defaultCalorieTarget).toDouble(),
        createdAt: DateTime.parse(m['created_at'] as String),
      );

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
