/// Un membre du foyer.
///
/// ATTENTION : la table `household_members` appartient à la Gestion 1.
/// Dans la Gestion 6, on ne fait que la LIRE (jamais d'ajout, de
/// modification ou de suppression).
class Member {
  const Member({
    required this.id,
    required this.prenom,
    this.dateNaissance,
    this.sexe,
    this.poids,
    this.taille,
    this.niveauActivite,
  });

  final int id;
  final String prenom;
  final DateTime? dateNaissance;
  final String? sexe; // 'femme' ou 'homme'
  final double? poids; // en kg
  final double? taille; // en cm
  final double? niveauActivite; // coefficient (ex. 1.375)

  /// Construit un membre à partir d'une ligne SQLite.
  factory Member.fromMap(Map<String, Object?> map) {
    final date = map['date_naissance'] as String?;
    return Member(
      id: map['id'] as int,
      prenom: map['prenom'] as String,
      // tryParse renvoie null si la date est vide ou mal écrite : pas de plantage.
      dateNaissance: date == null ? null : DateTime.tryParse(date),
      sexe: map['sexe'] as String?,
      poids: (map['poids'] as num?)?.toDouble(),
      taille: (map['taille'] as num?)?.toDouble(),
      niveauActivite: (map['niveau_activite'] as num?)?.toDouble(),
    );
  }
}
