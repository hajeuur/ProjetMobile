import 'package:sqflite/sqflite.dart';

/// Tables de la Gestion 6 — Activité et Santé.
///
/// Contient `activities`, `daily_reports`, `activity_goals` et
/// `calories_api_cache` (cache de l'API Ninjas). Les membres viennent de la
/// table `household_members` de la Gestion 1 : on ne la crée pas ici.
///
/// Historique (avant l'intégration, dans la branche gestion-activites-amal) :
///   v1 : activities, daily_reports, activity_goals (+ household_members
///        temporaire) ;
///   v2 : colonnes calories_estimees, distance_km, intensite, description ;
///   v3 : colonne duree_active ;
///   v4 : table calories_api_cache.
/// Depuis l'intégration, la migration ne se fie plus au numéro de version
/// (il a été choisi séparément dans chaque branche) : elle regarde les
/// colonnes et les tables qui existent vraiment.
class ActivitySchema {
  ActivitySchema._();

  /// Nouvelle installation : crée toutes les tables, déjà à jour.
  static Future<void> create(DatabaseExecutor db) async {
    // member_id renvoie vers household_members (Gestion 1) : quand un
    // membre est supprimé, ses activités et bilans le sont aussi.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS activities (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL,
        type TEXT NOT NULL,
        debut TEXT NOT NULL,
        fin TEXT NOT NULL,
        pas INTEGER DEFAULT 0,
        etages INTEGER DEFAULT 0,
        calories REAL DEFAULT 0,
        source TEXT NOT NULL CHECK(source IN ('capteur', 'manuel')),
        calories_estimees INTEGER NOT NULL DEFAULT 1,
        distance_km REAL,
        intensite TEXT,
        description TEXT,
        duree_active INTEGER,
        FOREIGN KEY (member_id) REFERENCES household_members(id)
          ON DELETE CASCADE
      )''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_activities_member ON activities(member_id, debut)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_reports (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL,
        date TEXT NOT NULL,
        pas INTEGER DEFAULT 0,
        etages INTEGER DEFAULT 0,
        calories_depensees REAL DEFAULT 0,
        calories_consommees REAL DEFAULT 0,
        objectif_du_jour REAL DEFAULT 0,
        ecart REAL DEFAULT 0,
        recommandation TEXT,
        UNIQUE(member_id, date),
        FOREIGN KEY (member_id) REFERENCES household_members(id)
          ON DELETE CASCADE
      )''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS activity_goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL UNIQUE,
        pas_vises INTEGER DEFAULT 8000,
        etages_vises INTEGER DEFAULT 10,
        FOREIGN KEY (member_id) REFERENCES household_members(id)
          ON DELETE CASCADE
      )''');

    await _createCaloriesCache(db);
  }

  /// Cache des réponses de l'API Ninjas (une ligne = un terme anglais pour
  /// un poids arrondi au kg).
  static Future<void> _createCaloriesCache(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS calories_api_cache (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        terme TEXT NOT NULL,
        poids_kg INTEGER NOT NULL,
        kcal_par_heure REAL NOT NULL,
        nom_api TEXT,
        date_maj TEXT NOT NULL,
        UNIQUE(terme, poids_kg)
      )''');
  }

  /// Base existante qui a déjà `activities` : ajoute ce qui manque.
  ///
  /// [from] et [to] ne sont pas utilisés (voir l'historique plus haut) mais
  /// gardés pour avoir la même forme que les autres `XxxSchema.upgrade`.
  static Future<void> upgrade(DatabaseExecutor db, int from, int to) async {
    final colonnes = {
      for (final c in await db.rawQuery('PRAGMA table_info(activities)')) c['name'] as String,
    };
    if (!colonnes.contains('calories_estimees')) {
      await db.execute(
        'ALTER TABLE activities ADD COLUMN calories_estimees INTEGER NOT NULL DEFAULT 1',
      );
      // Les activités d'avant cette colonne avaient été saisies à la main.
      await db.update('activities', {'calories_estimees': 0});
    }
    if (!colonnes.contains('distance_km')) {
      await db.execute('ALTER TABLE activities ADD COLUMN distance_km REAL');
    }
    if (!colonnes.contains('intensite')) {
      await db.execute('ALTER TABLE activities ADD COLUMN intensite TEXT');
    }
    if (!colonnes.contains('description')) {
      await db.execute('ALTER TABLE activities ADD COLUMN description TEXT');
    }
    if (!colonnes.contains('duree_active')) {
      await db.execute('ALTER TABLE activities ADD COLUMN duree_active INTEGER');
    }
    // create() utilise IF NOT EXISTS : il ajoute seulement les tables
    // manquantes (calories_api_cache, index…).
    await create(db);
  }

  /// Avant l'intégration, la branche de la Gestion 6 créait sa propre table
  /// `household_members` temporaire (colonne `prenom`, sans `user_id`) avec un
  /// membre « Test ». Elle doit disparaître AVANT que la Gestion 1 crée la
  /// vraie table du même nom.
  ///
  /// Les activités, bilans et objectifs de ce membre « Test » sont supprimés
  /// aussi : ils ne correspondent à aucun membre réel (sinon ils seraient
  /// rattachés par erreur au premier membre créé par un utilisateur).
  static Future<void> dropTemporaryMembers(DatabaseExecutor db) async {
    final colonnes = {
      for (final c in await db.rawQuery('PRAGMA table_info(household_members)')) c['name'] as String,
    };
    final estTemporaire = colonnes.contains('prenom') && !colonnes.contains('user_id');
    if (!estTemporaire) return;
    for (final table in ['activities', 'daily_reports', 'activity_goals']) {
      if (await _hasTable(db, table)) await db.delete(table);
    }
    await db.execute('DROP TABLE household_members');
  }

  static Future<bool> _hasTable(DatabaseExecutor db, String table) async =>
      (await db.rawQuery("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [table])).isNotEmpty;
}
