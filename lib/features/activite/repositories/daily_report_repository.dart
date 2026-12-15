import '../../../core/database_helper.dart';
import '../models/daily_report.dart';

/// CRUD de la table `daily_reports` (table de la Gestion 6).
class DailyReportRepository {
  DailyReportRepository({DatabaseHelper? databaseHelper})
    : _databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _databaseHelper;

  /// Crée le bilan, ou le remplace s'il existe déjà pour ce membre et ce jour
  /// (« upsert » grâce à la contrainte UNIQUE(member_id, date)).
  /// L'identifiant du bilan est conservé en cas de mise à jour.
  Future<void> upsert(DailyReport bilan) async {
    final db = await _databaseHelper.database;
    final valeurs = bilan.toMap()..remove('id');
    final colonnes = valeurs.keys.toList();

    // Pour chaque colonne (sauf la clé unique), « colonne = nouvelle valeur ».
    final miseAJour = colonnes
        .where((c) => c != 'member_id' && c != 'date')
        .map((c) => '$c = excluded.$c')
        .join(', ');

    await db.rawInsert(
      'INSERT INTO daily_reports (${colonnes.join(', ')}) '
      'VALUES (${List.filled(colonnes.length, '?').join(', ')}) '
      'ON CONFLICT(member_id, date) DO UPDATE SET $miseAJour',
      valeurs.values.toList(),
    );
  }

  /// Tous les bilans (éventuellement d'un seul membre), du plus récent au
  /// plus ancien.
  Future<List<DailyReport>> getAll({int? memberId}) async {
    final db = await _databaseHelper.database;
    final rows = await db.query(
      'daily_reports',
      where: memberId == null ? null : 'member_id = ?',
      whereArgs: memberId == null ? null : [memberId],
      orderBy: 'date DESC',
    );
    return rows.map(DailyReport.fromMap).toList();
  }

  /// Le bilan d'un membre pour un jour, ou null.
  Future<DailyReport?> getByMemberAndDate(int memberId, DateTime date) async {
    final db = await _databaseHelper.database;
    final rows = await db.query(
      'daily_reports',
      where: 'member_id = ? AND date = ?',
      whereArgs: [memberId, cleDuJour(date)],
      limit: 1,
    );
    return rows.isEmpty ? null : DailyReport.fromMap(rows.first);
  }

  /// Le dernier bilan AVANT ce jour (pour calculer l'objectif), ou null.
  Future<DailyReport?> getPrecedent(int memberId, DateTime date) async {
    final db = await _databaseHelper.database;
    final rows = await db.query(
      'daily_reports',
      where: 'member_id = ? AND date < ?',
      whereArgs: [memberId, cleDuJour(date)],
      orderBy: 'date DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : DailyReport.fromMap(rows.first);
  }

  Future<int> delete(int id) async {
    final db = await _databaseHelper.database;
    return db.delete('daily_reports', where: 'id = ?', whereArgs: [id]);
  }
}
