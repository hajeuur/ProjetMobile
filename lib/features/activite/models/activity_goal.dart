/// Objectifs d'activité d'un membre (une ligne de la table `activity_goals`).
///
/// Un membre a au plus UN objectif (member_id est UNIQUE).
/// S'il n'en a pas, on utilise les valeurs par défaut de la table.
class ActivityGoal {
  const ActivityGoal({
    this.id,
    required this.memberId,
    this.pasVises = pasParDefaut,
    this.etagesVises = etagesParDefaut,
  });

  /// Valeurs par défaut (identiques aux DEFAULT de la table SQLite).
  static const int pasParDefaut = 8000;
  static const int etagesParDefaut = 10;

  final int? id;
  final int memberId;
  final int pasVises;
  final int etagesVises;

  /// true si cet objectif n'est pas enregistré (valeurs par défaut).
  bool get estParDefaut => id == null;

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'member_id': memberId,
      'pas_vises': pasVises,
      'etages_vises': etagesVises,
    };
  }

  factory ActivityGoal.fromMap(Map<String, Object?> map) {
    return ActivityGoal(
      id: map['id'] as int?,
      memberId: map['member_id'] as int,
      pasVises: ((map['pas_vises'] as num?) ?? pasParDefaut).toInt(),
      etagesVises: ((map['etages_vises'] as num?) ?? etagesParDefaut).toInt(),
    );
  }
}
