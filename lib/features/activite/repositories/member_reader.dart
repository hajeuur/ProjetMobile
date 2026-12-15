import '../../../core/database_helper.dart';
import '../models/member.dart';

/// Lecture SEULE des membres du foyer (table de la Gestion 1).
///
/// Volontairement, cette classe ne contient qu'une méthode de lecture :
/// la règle d'équipe interdit de modifier les tables des autres gestions.
class MemberReader {
  MemberReader({DatabaseHelper? databaseHelper})
    : _databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _databaseHelper;

  /// Renvoie tous les membres, triés par prénom.
  Future<List<Member>> getMembers() async {
    final db = await _databaseHelper.database;
    final rows = await db.query('household_members', orderBy: 'prenom ASC');
    return rows.map(Member.fromMap).toList();
  }
}
