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
