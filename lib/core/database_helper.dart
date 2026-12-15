import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// Ouvre la base SQLite locale et gère ses migrations.
///
/// Historique des versions :
///   v1 : tables household_members (temporaire), activities, daily_reports,
///        activity_goals.
///   v2 : ajout dans activities de calories_estimees, distance_km,
///        intensite et description.
///   v3 : ajout dans activities de duree_active (secondes, sans les pauses).
///   v4 : nouvelle table calories_api_cache (cache de l'API Ninjas,
///        appartient à la Gestion 6).
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  /// Pour les tests uniquement : utilise une base déjà ouverte (en mémoire).
  DatabaseHelper.pourTests(Database db) : _database = Future.value(db);

  static const String _databaseName = 'panier_malin.db';

  /// Version actuelle du schéma. À augmenter à chaque nouvelle migration.
  static const int databaseVersion = 4;

  Future<Database>? _database;

  Future<Database> get database => _database ??= _ouvrirBaseDeDonnees();

  Future<Database> _ouvrirBaseDeDonnees() async {
    final chemin = join(await getDatabasesPath(), _databaseName);
    return ouvrir(chemin);
  }

  /// Ouvre (ou crée) la base au chemin donné, en appliquant les migrations.
  ///
  /// [factory] permet aux tests d'utiliser SQLite sur ordinateur.
  static Future<Database> ouvrir(String chemin, {DatabaseFactory? factory}) {
    return (factory ?? databaseFactory).openDatabase(
      chemin,
      options: OpenDatabaseOptions(
        version: databaseVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        // Nouvelle installation : on crée le schéma v1 puis on applique
        // toutes les migrations, pour avoir exactement le même résultat
        // qu'une base mise à jour.
        onCreate: (db, version) async {
          await creerTablesV1(db);
          await migrerVersV2(db);
          await migrerVersV3(db);
          await migrerVersV4(db);
        },
        // Mise à jour d'une base existante : on applique seulement les
        // migrations manquantes, dans l'ordre.
        onUpgrade: (db, ancienneVersion, nouvelleVersion) async {
          if (ancienneVersion < 2) await migrerVersV2(db);
          if (ancienneVersion < 3) await migrerVersV3(db);
          if (ancienneVersion < 4) await migrerVersV4(db);
          // Plus tard : if (ancienneVersion < 5) await migrerVersV5(db);
        },
      ),
    );
  }

  /// Schéma de la version 1 (ne plus modifier : faire une migration).
  static Future<void> creerTablesV1(Database db) async {
    // Cette table est temporaire et appartient à la Gestion 1.
    await db.execute('''
      CREATE TABLE household_members (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        prenom TEXT NOT NULL,
        date_naissance TEXT,
        sexe TEXT,
        poids REAL,
        taille REAL,
        niveau_activite REAL
      )
    ''');

    await db.insert('household_members', {
      'prenom': 'Test',
      'date_naissance': '2004-01-01',
      'sexe': 'femme',
      'poids': 60.0,
      'taille': 165.0,
      'niveau_activite': 1.375,
    });

    await db.execute('''
      CREATE TABLE activities (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL,
        type TEXT NOT NULL,
        debut TEXT NOT NULL,
        fin TEXT NOT NULL,
        pas INTEGER DEFAULT 0,
        etages INTEGER DEFAULT 0,
        calories REAL DEFAULT 0,
        source TEXT NOT NULL CHECK(source IN ('capteur', 'manuel')),
        FOREIGN KEY (member_id) REFERENCES household_members(id)
          ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE daily_reports (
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
      )
    ''');

    await db.execute('''
      CREATE TABLE activity_goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL UNIQUE,
        pas_vises INTEGER DEFAULT 8000,
        etages_vises INTEGER DEFAULT 10,
        FOREIGN KEY (member_id) REFERENCES household_members(id)
          ON DELETE CASCADE
      )
    ''');
  }

  /// Migration v1 → v2 : nouvelles colonnes de la table activities.
  ///
  /// Les anciennes lignes restent lisibles : les nouvelles colonnes sont
  /// vides (NULL), sauf calories_estimees.
  static Future<void> migrerVersV2(Database db) async {
    // 1 = calories calculées automatiquement, 0 = modifiées à la main.
    await db.execute(
      'ALTER TABLE activities '
      'ADD COLUMN calories_estimees INTEGER NOT NULL DEFAULT 1',
    );
    // Les activités qui existaient avant la v2 ont été saisies à la main,
    // leurs calories ne sont donc pas une estimation automatique.
    await db.update('activities', {'calories_estimees': 0});

    await db.execute('ALTER TABLE activities ADD COLUMN distance_km REAL');
    // 'faible', 'moyenne' ou 'forte'
    await db.execute('ALTER TABLE activities ADD COLUMN intensite TEXT');
    // Texte libre pour l'activité « autre »
    await db.execute('ALTER TABLE activities ADD COLUMN description TEXT');
  }

  /// Migration v2 → v3 : durée active d'une séance en secondes (sans les
  /// pauses). NULL pour les activités saisies à la main et les anciennes
  /// lignes : on utilise alors fin − début.
  static Future<void> migrerVersV3(Database db) async {
    await db.execute('ALTER TABLE activities ADD COLUMN duree_active INTEGER');
  }

  /// Migration v3 → v4 : cache des réponses de l'API Ninjas Calories Burned.
  ///
  /// Le cahier des charges demande de garder les réponses des API « en cache
  /// dans les tables de la gestion qui les appelle » : cette table appartient
  /// donc à la Gestion 6. Aucune autre table n'est modifiée.
  ///
  /// Une ligne = une activité (terme anglais) pour un poids arrondi au kg.
  static Future<void> migrerVersV4(Database db) async {
    await db.execute('''
      CREATE TABLE calories_api_cache (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        terme TEXT NOT NULL,            -- terme anglais envoyé à l'API
        poids_kg INTEGER NOT NULL,      -- poids arrondi au kg
        kcal_par_heure REAL NOT NULL,   -- réponse : calories_per_hour
        nom_api TEXT,                   -- activité trouvée par l'API
        date_maj TEXT NOT NULL,         -- date de la réponse (ISO 8601)
        UNIQUE(terme, poids_kg)
      )
    ''');
  }
}
