import '../data/activite_db.dart';
import '../models/member.dart';

/// Lecture SEULE des membres du foyer (table de la Gestion 1).
///
/// Volontairement, cette classe ne contient qu'une méthode de lecture :
/// la règle d'équipe interdit de modifier les tables des autres gestions.
///
/// [utilisateurConnecte] donne l'id du compte connecté (UserSession de la
/// Gestion 1) : on ne lit que SES membres. Sans lui (tests seulement), tous
/// les membres sont lus.
class MemberReader {
  MemberReader({ActiviteDb? databaseHelper, this.utilisateurConnecte})
    : _databaseHelper = databaseHelper ?? ActiviteDb.instance;

  final ActiviteDb _databaseHelper;
  final int Function()? utilisateurConnecte;

  /// Renvoie les membres de l'utilisateur connecté, triés par prénom.
  Future<List<Member>> getMembers() async {
    final db = await _databaseHelper.database;
    final userId = utilisateurConnecte?.call();
    final rows = await db.query(
      'household_members',
      where: userId == null ? null : 'user_id = ?',
      whereArgs: userId == null ? null : [userId],
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(Member.fromMap).toList();
  }
}
