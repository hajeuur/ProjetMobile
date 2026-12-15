import '../../../core/database_helper.dart';
import '../models/activity_goal.dart';

/// CRUD de la table `activity_goals` (table de la Gestion 6).
class ActivityGoalRepository {
  ActivityGoalRepository({DatabaseHelper? databaseHelper})
    : _databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _databaseHelper;

  /// Tous les objectifs enregistrés.
  Future<List<ActivityGoal>> getAll() async {
    final db = await _databaseHelper.database;
    final rows = await db.query('activity_goals');
    return rows.map(ActivityGoal.fromMap).toList();
  }

  /// L'objectif d'un membre, ou null s'il n'en a pas.
  Future<ActivityGoal?> getByMember(int memberId) async {
    final db = await _databaseHelper.database;
    final rows = await db.query(
      'activity_goals',
      where: 'member_id = ?',
      whereArgs: [memberId],
      limit: 1,
    );
    return rows.isEmpty ? null : ActivityGoal.fromMap(rows.first);
  }

  /// L'objectif d'un membre, ou les valeurs par défaut s'il n'en a pas.
  Future<ActivityGoal> getOuDefaut(int memberId) async {
    return await getByMember(memberId) ?? ActivityGoal(memberId: memberId);
  }

  /// Crée l'objectif du membre, ou le modifie s'il existe déjà
  /// (« upsert » grâce à la contrainte UNIQUE sur member_id).
  Future<void> enregistrer(ActivityGoal objectif) async {
    final db = await _databaseHelper.database;
    await db.rawInsert(
      '''
      INSERT INTO activity_goals (member_id, pas_vises, etages_vises)
      VALUES (?, ?, ?)
      ON CONFLICT(member_id) DO UPDATE SET
        pas_vises = excluded.pas_vises,
        etages_vises = excluded.etages_vises
      ''',
      [objectif.memberId, objectif.pasVises, objectif.etagesVises],
    );
  }

  /// Réinitialiser = supprimer la ligne : les valeurs par défaut s'appliquent.
  Future<int> supprimerPourMembre(int memberId) async {
    final db = await _databaseHelper.database;
    return db.delete(
      'activity_goals',
      where: 'member_id = ?',
      whereArgs: [memberId],
    );
  }
}
