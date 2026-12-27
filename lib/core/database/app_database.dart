import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../features/activite/data/activity_schema.dart';
import '../../features/recipes/data/recipe_schema.dart';
import '../../features/shopping/data/shopping_schema.dart';
import '../../features/users/data/users_schema.dart';

/// Base locale unique de l'application.
///
/// Chaque gestion déclare ses propres tables dans un fichier `*_schema.dart`
/// et l'ajoute ici. Pour intégrer une gestion : appeler son `create` dans
/// [_onCreate] et ses migrations dans [_onUpgrade], puis augmenter [version].
///
/// Historique : chaque gestion a d'abord numéroté ses versions dans sa propre
/// branche (Recettes : 1 ; Utilisateurs : jusqu'à 6 ; Courses : jusqu'à 3).
/// La version 7 est la première version fusionnée (gestions 1, 3 et 5).
/// La version 8 ajoute la Gestion 6 (Activité et Santé) et le profil santé
/// des membres (colonnes facultatives de `household_members`).
class AppDatabase {
  AppDatabase._();

  static const fileName = 'panier_malin.db';
  static const version = 8;

  static Future<Database> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), fileName);
    return f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  static Future<void> _onCreate(Database db, int version) async {
    // Gestion 3 — Recettes.
    await RecipeSchema.create(db);
    // Gestion 1 — Utilisateurs et Foyer.
    await UsersSchema.create(db);
    // Gestion 5 — Courses et Budget.
    await ShoppingSchema.create(db);
    // Gestion 6 — Activité et Santé (après la Gestion 1 : ses tables
    // renvoient vers household_members).
    await ActivitySchema.create(db);
    // TODO(intégration) : ProductSchema.create(db), ...
  }

  /// Un téléphone peut avoir une base créée par **une seule** branche (par
  /// exemple Utilisateurs en version 6, sans les tables Courses). Le numéro de
  /// version ne suffit donc pas : on regarde quelles tables existent vraiment.
  /// Une gestion absente est créée ; une gestion présente suit ses migrations.
  static Future<void> _onUpgrade(Database db, int from, int to) async {
    if (await hasTable(db, 'recipes')) {
      await RecipeSchema.upgrade(db, from, to);
    } else {
      await RecipeSchema.create(db);
    }

    // Gestion 6 : une base créée par l'ancienne branche Activité avait une
    // table household_members temporaire (sans user_id) ; elle est retirée
    // avant que la Gestion 1 crée la sienne.
    if (await hasTable(db, 'household_members')) {
      await ActivitySchema.dropTemporaryMembers(db);
    }

    if (await hasTable(db, 'users')) {
      await UsersSchema.upgrade(db, from, to);
    } else {
      await UsersSchema.create(db);
    }

    // `receipts` existe depuis la toute première version de la gestion 5.
    if (await hasTable(db, 'receipts')) {
      await ShoppingSchema.upgrade(db, from, to);
    } else {
      await ShoppingSchema.create(db);
    }

    // Gestion 6 — Activité et Santé.
    if (await hasTable(db, 'activities')) {
      await ActivitySchema.upgrade(db, from, to);
    } else {
      await ActivitySchema.create(db);
    }
  }

  static Future<bool> hasTable(DatabaseExecutor db, String table) async =>
      (await db.rawQuery("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [table])).isNotEmpty;
}
