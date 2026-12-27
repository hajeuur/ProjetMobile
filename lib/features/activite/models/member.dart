/// Un membre du foyer, vu par la Gestion 6.
///
/// ATTENTION : la table `household_members` appartient à la Gestion 1.
/// Dans la Gestion 6, on ne fait que la LIRE (jamais d'ajout, de
/// modification ou de suppression). Les colonnes du profil santé
/// (birth_date, sex, weight_kg, height_cm, activity_level) ont été ajoutées
/// à leur table pour la Gestion 6 ; elles peuvent être vides (NULL).
class Member {
  const Member({
    required this.id,
    required this.prenom,
    this.userId,
    this.dateNaissance,
    this.sexe,
    this.poids,
    this.taille,
    this.niveauActivite,
  });

  final int id;
  final String prenom; // colonne `name` de la Gestion 1
  final int? userId; // compte propriétaire du membre (Gestion 1)
  final DateTime? dateNaissance;
  final String? sexe; // 'femme' ou 'homme'
  final double? poids; // en kg
  final double? taille; // en cm
  final double? niveauActivite; // coefficient (ex. 1.375)

  /// Vrai si toutes les informations du calcul du BMR sont remplies.
  bool get profilComplet =>
      dateNaissance != null && sexe != null && poids != null && taille != null;

  /// Construit un membre à partir d'une ligne de `household_members`.
  factory Member.fromMap(Map<String, Object?> map) {
    final date = map['birth_date'] as String?;
    return Member(
      id: map['id'] as int,
      prenom: map['name'] as String,
      userId: map['user_id'] as int?,
      // tryParse renvoie null si la date est vide ou mal écrite : pas de plantage.
      dateNaissance: date == null ? null : DateTime.tryParse(date),
      sexe: map['sex'] as String?,
      poids: (map['weight_kg'] as num?)?.toDouble(),
      taille: (map['height_cm'] as num?)?.toDouble(),
      niveauActivite: (map['activity_level'] as num?)?.toDouble(),
    );
  }
}
