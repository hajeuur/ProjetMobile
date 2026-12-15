import 'package:sqflite/sqflite.dart';

import '../../../core/database_helper.dart';

/// Une réponse de l'API gardée en cache.
class EntreeCacheCalories {
  const EntreeCacheCalories({
    required this.terme,
    required this.poidsKg,
    required this.kcalParHeure,
    required this.dateMaj,
    this.nomApi,
  });

  final String terme;
  final int poidsKg;
  final double kcalParHeure;
  final String? nomApi;
  final DateTime dateMaj;

  factory EntreeCacheCalories.fromMap(Map<String, Object?> map) {
    return EntreeCacheCalories(
      terme: map['terme'] as String,
      poidsKg: (map['poids_kg'] as num).toInt(),
      kcalParHeure: (map['kcal_par_heure'] as num).toDouble(),
      nomApi: map['nom_api'] as String?,
      dateMaj: DateTime.parse(map['date_maj'] as String),
    );
  }
}

/// CRUD de la table `calories_api_cache` (table de la Gestion 6).
class CaloriesCacheRepository {
  CaloriesCacheRepository({DatabaseHelper? databaseHelper})
    : _databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _databaseHelper;

  /// L'entrée pour ce terme et ce poids (arrondi au kg), ou null.
  Future<EntreeCacheCalories?> lire(String terme, int poidsKg) async {
    final db = await _databaseHelper.database;
    final rows = await db.query(
      'calories_api_cache',
      where: 'terme = ? AND poids_kg = ?',
      whereArgs: [terme, poidsKg],
      limit: 1,
    );
    return rows.isEmpty ? null : EntreeCacheCalories.fromMap(rows.first);
  }

  /// Ajoute ou remplace l'entrée (UNIQUE sur terme + poids).
  Future<void> enregistrer(EntreeCacheCalories entree) async {
    final db = await _databaseHelper.database;
    await db.insert('calories_api_cache', {
      'terme': entree.terme,
      'poids_kg': entree.poidsKg,
      'kcal_par_heure': entree.kcalParHeure,
      'nom_api': entree.nomApi,
      'date_maj': entree.dateMaj.toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> compter() async {
    final db = await _databaseHelper.database;
    final resultat = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM calories_api_cache',
    );
    return (resultat.first['n'] as num?)?.toInt() ?? 0;
  }

  /// Vide tout le cache (écran Réglages).
  Future<int> vider() async {
    final db = await _databaseHelper.database;
    return db.delete('calories_api_cache');
  }
}
