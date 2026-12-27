import '../data/activite_db.dart';
import '../models/activity.dart';

class ActivityRepository {
  ActivityRepository({ActiviteDb? databaseHelper})
    : _databaseHelper = databaseHelper ?? ActiviteDb.instance;

  final ActiviteDb _databaseHelper;

  Future<int> create(Activity activity) async {
    final db = await _databaseHelper.database;
    final valeurs = activity.toMap()..remove('id');
    return db.insert('activities', valeurs);
  }

  Future<List<Activity>> getAll({int? memberId, Iterable<int>? memberIds}) async {
    final db = await _databaseHelper.database;
    // [memberIds] : seulement ces membres (ceux de l'utilisateur connecté).
    // Liste vide = aucun membre, donc aucune ligne.
    final ids = memberIds?.toList();
    if (ids != null && ids.isEmpty) return [];
    final conditions = <String>[
      if (memberId != null) 'member_id = ?',
      if (ids != null) 'member_id IN (${List.filled(ids.length, '?').join(', ')})',
    ];
    final rows = await db.query(
      'activities',
      where: conditions.isEmpty ? null : conditions.join(' AND '),
      whereArgs: [?memberId, ...?ids],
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

  /// Les activités d'un membre commencées entre [premierJour] et
  /// [dernierJour] INCLUS (statistiques), de la plus ancienne à la plus
  /// récente.
  Future<List<Activity>> getEntre(
    int memberId,
    DateTime premierJour,
    DateTime dernierJour,
  ) async {
    final db = await _databaseHelper.database;
    final debut = DateTime(
      premierJour.year,
      premierJour.month,
      premierJour.day,
    );
    final finExclue = DateTime(
      dernierJour.year,
      dernierJour.month,
      dernierJour.day + 1,
    );
    final rows = await db.query(
      'activities',
      where: 'member_id = ? AND debut >= ? AND debut < ?',
      whereArgs: [
        memberId,
        debut.toIso8601String(),
        finExclue.toIso8601String(),
      ],
      orderBy: 'debut ASC',
    );
    return rows.map(Activity.fromMap).toList();
  }

  /// Nombre d'activités dont la description commence par [marque]
  /// (données de démonstration « [démo] »).
  Future<int> compterMarquees(String marque, {Iterable<int>? memberIds}) async {
    final db = await _databaseHelper.database;
    final filtre = filtreMembres(memberIds);
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM activities WHERE description LIKE ?'
      '${filtre == null ? '' : ' AND ${filtre.$1}'}',
      ['$marque%', ...?filtre?.$2],
    );
    return (rows.first['n'] as num?)?.toInt() ?? 0;
  }

  /// Supprime UNIQUEMENT les activités dont la description commence par
  /// [marque] : les vraies activités ne sont jamais touchées.
  Future<int> supprimerMarquees(String marque, {Iterable<int>? memberIds}) async {
    final db = await _databaseHelper.database;
    final filtre = filtreMembres(memberIds);
    return db.delete(
      'activities',
      where: 'description LIKE ?${filtre == null ? '' : ' AND ${filtre.$1}'}',
      whereArgs: ['$marque%', ...?filtre?.$2],
    );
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

/// Condition SQL « member_id IN (?, ?, …) » pour [ids], ou null si [ids]
/// est null (tous les membres). Sert à ne toucher que les membres de
/// l'utilisateur connecté.
(String, List<Object>)? filtreMembres(Iterable<int>? ids) {
  if (ids == null) return null;
  final liste = ids.toList();
  if (liste.isEmpty) return ('0', const []); // aucun membre : aucune ligne
  return ('member_id IN (${List.filled(liste.length, '?').join(', ')})', liste);
}
