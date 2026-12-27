import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/activite/data/activity_schema.dart';
import 'package:panier_malin/features/activite/models/activity.dart';
import 'package:panier_malin/features/recipes/data/recipe_schema.dart';
import 'package:panier_malin/features/shopping/data/shopping_schema.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Migrations de la base intégrée (version 8) pour la Gestion 6, avec
/// SQLite sur l'ordinateur (ffi).
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  Future<Set<String>> colonnes(Database db, String table) async {
    final lignes = await db.rawQuery('PRAGMA table_info($table)');
    return {for (final l in lignes) l['name'] as String};
  }

  Future<bool> tableExiste(Database db, String table) =>
      AppDatabase.hasTable(db, table);

  /// Fichier temporaire, supprimé à la fin du test.
  Future<String> cheminTemporaire() async {
    final dossier = await Directory.systemTemp.createTemp('panier_malin_');
    addTearDown(() => dossier.delete(recursive: true));
    return '${dossier.path}${Platform.pathSeparator}test.db';
  }

  const colonnesActivites = {
    'id', 'member_id', 'type', 'debut', 'fin', 'pas', 'etages', 'calories',
    'source', 'calories_estimees', 'distance_km', 'intensite', 'description',
    'duree_active',
  };
  const colonnesSante = {
    'birth_date', 'sex', 'weight_kg', 'height_cm', 'activity_level',
  };

  test('nouvelle installation : tables de la Gestion 6 et profil santé', () async {
    final db = await AppDatabase.open(
      factory: factory,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    expect(await db.getVersion(), 8);
    expect(await colonnes(db, 'activities'), colonnesActivites);
    for (final t in ['daily_reports', 'activity_goals', 'calories_api_cache']) {
      expect(await tableExiste(db, t), isTrue, reason: t);
    }
    // Table de la Gestion 1 avec les 5 colonnes ajoutées pour la Gestion 6.
    final membres = await colonnes(db, 'household_members');
    expect(membres, containsAll(['user_id', 'name', ...colonnesSante]));
    expect(membres, isNot(contains('prenom')));
  });

  test('base de l\'équipe en version 7 : colonnes santé ajoutées, membres gardés', () async {
    final chemin = await cheminTemporaire();

    // 1) Base « version 7 » : gestions 1, 3 et 5, membres SANS profil santé.
    final v7 = await factory.openDatabase(
      chemin,
      options: OpenDatabaseOptions(
        version: 7,
        onCreate: (db, _) async {
          await RecipeSchema.create(db);
          await db.execute('''
            CREATE TABLE users (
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
          await db.execute('''
            CREATE TABLE household_members (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
              name TEXT NOT NULL,
              allergies TEXT NOT NULL DEFAULT '[]',
              diets TEXT NOT NULL DEFAULT '[]',
              calorie_target REAL NOT NULL DEFAULT 2000,
              created_at TEXT NOT NULL
            )''');
          await ShoppingSchema.create(db);
        },
      ),
    );
    await v7.insert('users', {
      'name': 'Amal',
      'email': 'amal@exemple.tn',
      'created_at': '2026-01-01',
      'updated_at': '2026-01-01',
    });
    await v7.insert('household_members', {
      'user_id': 1,
      'name': 'Amal',
      'allergies': '["arachide"]',
      'created_at': '2026-01-01',
    });
    await v7.close();

    // 2) Ouverture par l'application (version 8).
    final v8 = await AppDatabase.open(factory: factory, path: chemin);
    addTearDown(v8.close);
    expect(await v8.getVersion(), 8);
    expect(await colonnes(v8, 'household_members'), containsAll(colonnesSante));
    final membre = (await v8.query('household_members')).single;
    expect(membre['name'], 'Amal');
    expect(membre['allergies'], '["arachide"]'); // rien de perdu
    expect(membre['weight_kg'], isNull); // profil santé vide
    expect(await colonnes(v8, 'activities'), colonnesActivites);
    expect(await tableExiste(v8, 'calories_api_cache'), isTrue);
  });

  test('ouvrir deux fois une base v8 ne rajoute pas les colonnes', () async {
    final chemin = await cheminTemporaire();
    final premiere = await AppDatabase.open(factory: factory, path: chemin);
    await premiere.close();
    // Relance la migration (comme une mise à jour) : pas d'erreur
    // « duplicate column name » grâce à PRAGMA table_info.
    final db = await factory.openDatabase(
      chemin,
      options: OpenDatabaseOptions(
        version: 9,
        onUpgrade: (db, from, to) async {
          await ActivitySchema.upgrade(db, from, to);
          await ActivitySchema.create(db);
        },
      ),
    );
    addTearDown(db.close);
    expect(await colonnes(db, 'activities'), colonnesActivites);
  });

  test(
    'ancienne base de la branche Gestion 6 (v4) : membre temporaire retiré, '
    'tables de la Gestion 1 créées',
    () async {
      final chemin = await cheminTemporaire();

      // 1) Base créée par l'ancienne branche gestion-activites-amal (v4) :
      //    table household_members TEMPORAIRE (prenom…) + membre « Test ».
      final v4 = await factory.openDatabase(
        chemin,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE household_members (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                prenom TEXT NOT NULL,
                date_naissance TEXT,
                sexe TEXT,
                poids REAL,
                taille REAL,
                niveau_activite REAL
              )''');
            await db.insert('household_members', {'prenom': 'Test'});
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
                calories_estimees INTEGER NOT NULL DEFAULT 1,
                distance_km REAL,
                intensite TEXT,
                description TEXT,
                duree_active INTEGER,
                FOREIGN KEY (member_id) REFERENCES household_members(id)
                  ON DELETE CASCADE
              )''');
            await db.insert('activities', {
              'member_id': 1,
              'type': 'marche',
              'debut': '2026-11-28T10:00:00.000',
              'fin': '2026-11-28T10:30:00.000',
              'source': 'manuel',
            });
            await db.execute('''
              CREATE TABLE daily_reports (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                member_id INTEGER NOT NULL,
                date TEXT NOT NULL,
                UNIQUE(member_id, date)
              )''');
            await db.execute('''
              CREATE TABLE activity_goals (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                member_id INTEGER NOT NULL UNIQUE,
                pas_vises INTEGER DEFAULT 8000,
                etages_vises INTEGER DEFAULT 10
              )''');
          },
        ),
      );
      await v4.close();

      // 2) L'application intégrée l'ouvre en version 8.
      final v8 = await AppDatabase.open(factory: factory, path: chemin);
      addTearDown(v8.close);
      expect(await v8.getVersion(), 8);

      // La table temporaire a été remplacée par celle de la Gestion 1.
      final membres = await colonnes(v8, 'household_members');
      expect(membres, containsAll(['user_id', 'name', ...colonnesSante]));
      expect(membres, isNot(contains('prenom')));
      expect(await v8.query('household_members'), isEmpty); // plus de « Test »
      expect(await tableExiste(v8, 'users'), isTrue);
      expect(await tableExiste(v8, 'recipes'), isTrue);
      expect(await tableExiste(v8, 'receipts'), isTrue);

      // Les activités du membre « Test » (qui n'existe plus) sont retirées :
      // elles ne doivent pas être rattachées au premier vrai membre créé.
      expect(await v8.query('activities'), isEmpty);
      expect(await colonnes(v8, 'activities'), colonnesActivites);
      expect(await tableExiste(v8, 'calories_api_cache'), isTrue);

      // Une activité d'un vrai membre fonctionne ensuite normalement.
      final userId = await v8.insert('users', {
        'name': 'Amal',
        'email': 'amal@exemple.tn',
        'created_at': '2026-01-01',
        'updated_at': '2026-01-01',
      });
      final membreId = await v8.insert('household_members', {
        'user_id': userId,
        'name': 'Amal',
        'created_at': '2026-01-01',
      });
      final debut = DateTime(2026, 12, 1, 9);
      await v8.insert(
        'activities',
        Activity(
          memberId: membreId,
          type: 'marche',
          debut: debut,
          fin: debut.add(const Duration(minutes: 20)),
        ).toMap()..remove('id'),
      );
      expect(await v8.query('activities'), hasLength(1));
    },
  );

  test('supprimer un membre (Gestion 1) supprime ses activités', () async {
    final db = await AppDatabase.open(
      factory: factory,
      path: inMemoryDatabasePath,
    );
    addTearDown(db.close);
    final userId = await db.insert('users', {
      'name': 'Amal',
      'email': 'amal@exemple.tn',
      'created_at': '2026-01-01',
      'updated_at': '2026-01-01',
    });
    final membreId = await db.insert('household_members', {
      'user_id': userId,
      'name': 'Amal',
      'created_at': '2026-01-01',
    });
    final debut = DateTime(2026, 12, 1, 9);
    await db.insert(
      'activities',
      Activity(
        memberId: membreId,
        type: 'marche',
        debut: debut,
        fin: debut.add(const Duration(minutes: 20)),
      ).toMap()..remove('id'),
    );
    await db.delete('household_members', where: 'id = ?', whereArgs: [membreId]);
    expect(await db.query('activities'), isEmpty);
  });
}
