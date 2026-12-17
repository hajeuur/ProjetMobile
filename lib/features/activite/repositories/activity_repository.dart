import '../../../core/database_helper.dart';
import '../models/activity.dart';

class ActivityRepository {
  ActivityRepository({DatabaseHelper? databaseHelper})
    : _databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _databaseHelper;

  Future<int> create(Activity activity) async {
    final db = await _databaseHelper.database;
    final valeurs = activity.toMap()..remove('id');
    return db.insert('activities', valeurs);
  }

  Future<List<Activity>> getAll({int? memberId}) async {
    final db = await _databaseHelper.database;
    final rows = await db.query(
      'activities',
      where: memberId == null ? null : 'member_id = ?',
      whereArgs: memberId == null ? null : [memberId],
      orderBy: 'debut DESC',
    );
    return rows.map(Activity.fromMap).toList();
  }

  /// Les activités d'un membre qui ont commencé pendant ce jour-là.
  Future<List<Activity>> getForDay(int memberId, DateTime jour) async {
    final db = await _databaseHelper.database;
    final debutJour = DateTime(jour.year, jour.month, jour.day);
    final debutLendemain = DateTime(jour.year, jour.month, jour.day + 1);
    // Les dates sont stockées en texte ISO 8601 : comparer les textes
    // revient à comparer les dates.
    final rows = await db.query(
      'activities',
      where: 'member_id = ? AND debut >= ? AND debut < ?',
      whereArgs: [
        memberId,
        debutJour.toIso8601String(),
        debutLendemain.toIso8601String(),
      ],
    );
    return rows.map(Activity.fromMap).toList();
  }

  /// true si le membre a déjà une activité qui CHEVAUCHE [debut, fin]
  /// (anti-doublon pour la détection automatique).
  ///
  /// Deux périodes se chevauchent si chacune commence avant la fin de
  /// l'autre.
  Future<bool> existeChevauchement(
    int memberId,
    DateTime debut,
    DateTime fin,
  ) async {
    final db = await _databaseHelper.database;
    final rows = await db.query(
      'activities',
      columns: ['id'],
      where: 'member_id = ? AND debut < ? AND fin > ?',
      whereArgs: [memberId, fin.toIso8601String(), debut.toIso8601String()],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<int> update(Activity activity) async {
    final id = activity.id;
    if (id == null) {
      throw ArgumentError.value(id, 'activity.id', 'L’identifiant est requis.');
    }

    final db = await _databaseHelper.database;
    final valeurs = activity.toMap()..remove('id');
    return db.update('activities', valeurs, where: 'id = ?', whereArgs: [id]);
  }

  Future<int> delete(int id) async {
    final db = await _databaseHelper.database;
    return db.delete('activities', where: 'id = ?', whereArgs: [id]);
  }
}
