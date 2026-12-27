import 'package:sqflite/sqflite.dart';

/// Tables de la gestion 1 — Utilisateurs et Foyer.
///
/// Contient `users` (comptes locaux, sociaux et administrateur) et
/// `household_members` (membres du foyer liés à un compte utilisateur).
class UsersSchema {
  UsersSchema._();

  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        email TEXT NOT NULL UNIQUE,
        password_hash TEXT,
        password_salt TEXT,
        provider TEXT NOT NULL DEFAULT 'email',
        provider_id TEXT,
        role TEXT NOT NULL DEFAULT 'user',
        active INTEGER NOT NULL DEFAULT 1,
        photo_path TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )''');
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_users_email ON users(email COLLATE NOCASE)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_users_provider ON users(provider, provider_id) WHERE provider_id IS NOT NULL',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS household_members (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        name TEXT NOT NULL,
        allergies TEXT NOT NULL DEFAULT '[]',
        diets TEXT NOT NULL DEFAULT '[]',
        calorie_target REAL NOT NULL DEFAULT 2000,
        created_at TEXT NOT NULL,
        birth_date TEXT,
        sex TEXT,
        weight_kg REAL,
        height_cm REAL,
        activity_level REAL
      )''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_household_members_user ON household_members(user_id)',
    );
    // Ajouté pour la Gestion 6 : une table déjà créée par une ancienne
    // version n'a pas encore les colonnes du profil santé.
    await _addHealthColumns(db);

    await _createSocialLinks(db);
    await _createSecurityTables(db);
    await _createUserSettings(db);
  }

  static Future<void> _createSocialLinks(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_social_links (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        provider TEXT NOT NULL,
        provider_id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        UNIQUE(provider, provider_id),
        UNIQUE(user_id, provider)
      )''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_user_social_links_user ON user_social_links(user_id)',
    );
  }

  static Future<void> _createSecurityTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS auth_security_state (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        failed_login_attempts INTEGER NOT NULL DEFAULT 0,
        captcha_failures INTEGER NOT NULL DEFAULT 0,
        captcha_cooldown_until TEXT,
        session_epoch INTEGER NOT NULL DEFAULT 1
      )''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS password_reset_codes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
        code_hash TEXT NOT NULL,
        code_salt TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        expires_at TEXT NOT NULL,
        created_at TEXT NOT NULL,
        used_at TEXT
      )''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_password_reset_codes_user ON password_reset_codes(user_id, created_at)',
    );
  }

  static Future<void> _createUserSettings(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )''');
  }

  static Future<void> _addSessionEpochColumn(DatabaseExecutor db) async {
    final cols = await db.rawQuery('PRAGMA table_info(auth_security_state)');
    final hasSessionEpoch = cols.any((c) => c['name'] == 'session_epoch');
    if (!hasSessionEpoch) {
      await db.execute(
        'ALTER TABLE auth_security_state ADD COLUMN session_epoch INTEGER NOT NULL DEFAULT 1',
      );
    }
  }

  /// Ajouté pour la Gestion 6 (Activité et Santé) : profil santé du membre,
  /// utilisé pour le métabolisme de base (BMR) et le bilan énergétique.
  /// Toutes les colonnes sont facultatives (NULL) : rien ne change pour les
  /// membres existants. PRAGMA table_info évite de les ajouter deux fois.
  static const healthColumns = {
    'birth_date': 'TEXT', // date de naissance (AAAA-MM-JJ)
    'sex': 'TEXT', // 'femme' ou 'homme'
    'weight_kg': 'REAL', // poids en kg
    'height_cm': 'REAL', // taille en cm
    'activity_level': 'REAL', // coefficient d'activité (1.2 à 1.9)
  };

  static Future<void> _addHealthColumns(DatabaseExecutor db) async {
    final cols = await db.rawQuery('PRAGMA table_info(household_members)');
    // Table absente (base très ancienne) : create() la fera déjà complète.
    if (cols.isEmpty) return;
    final existing = {for (final c in cols) c['name'] as String};
    for (final entry in healthColumns.entries) {
      if (!existing.contains(entry.key)) {
        await db.execute(
          'ALTER TABLE household_members ADD COLUMN ${entry.key} ${entry.value}',
        );
      }
    }
  }

  static Future<void> upgrade(DatabaseExecutor db, int from, int to) async {
    if (from < 2) {
      await create(db);
      return;
    }
    if (from < 3) {
      await _createSocialLinks(db);
      await db.execute('''
        INSERT OR IGNORE INTO user_social_links (user_id, provider, provider_id, created_at)
        SELECT id, provider, provider_id, created_at
        FROM users
        WHERE provider_id IS NOT NULL
          AND TRIM(provider_id) != ''
          AND provider IN ('google', 'facebook')
      ''');
    }
    if (from < 4) {
      await _createSecurityTables(db);
    }
    if (from < 5) {
      await _addSessionEpochColumn(db);
    }
    if (from < 6) {
      await _createUserSettings(db);
    }
    // Version 8 — ajouté pour la Gestion 6 : profil santé des membres.
    if (from < 8) {
      await _addHealthColumns(db);
    }
  }
}
