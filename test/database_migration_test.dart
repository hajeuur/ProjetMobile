import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/core/database_helper.dart';
import 'package:panier_malin/features/activite/models/activity.dart';
import 'package:panier_malin/features/activite/models/activity_type.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Tests de la migration v1 → v2, avec SQLite sur l'ordinateur (ffi).
void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfi;

  Future<List<String>> colonnes(Database db) async {
    final lignes = await db.rawQuery('PRAGMA table_info(activities)');
    return lignes.map((l) => l['name'] as String).toList();
  }

  test('une base v1 existante passe en v3 sans perdre les activités', () async {
    // Fichier temporaire, supprimé à la fin du test.
    final dossier = await Directory.systemTemp.createTemp('panier_malin_');
    final chemin = '${dossier.path}${Platform.pathSeparator}test.db';

    // 1) On crée une « vieille » base v1 avec une activité.
    final v1 = await factory.openDatabase(
      chemin,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) => DatabaseHelper.creerTablesV1(db),
      ),
    );
    await v1.insert('activities', {
      'member_id': 1,
      'type': 'marche',
      'debut': '2026-11-28T10:00:00.000',
      'fin': '2026-11-28T10:30:00.000',
      'pas': 3200,
      'calories': 140,
      'source': 'manuel',
    });
    await v1.close(); // comme quand on ferme l'ancienne version de l'appli

    // 2) On l'ouvre avec le code actuel : la migration v2 s'applique.
    final v2 = await DatabaseHelper.ouvrir(chemin, factory: factory);
    expect(await v2.getVersion(), DatabaseHelper.databaseVersion);
    expect(
      await colonnes(v2),
      containsAll([
        'calories_estimees',
        'distance_km',
        'intensite',
        'description',
        'duree_active',
      ]),
    );

    // 3) L'ancienne activité est toujours lisible.
    final lignes = await v2.query('activities');
    expect(lignes.length, 1);
    final ancienne = Activity.fromMap(lignes.first);
    expect(ancienne.type, 'marche');
    expect(ancienne.pas, 3200);
    expect(ancienne.calories, 140);
    expect(ancienne.caloriesEstimees, isFalse); // saisie à la main avant v2
    expect(ancienne.distanceKm, isNull);
    expect(ancienne.intensite, isNull);
    expect(ancienne.dureeActiveSecondes, isNull);
    expect(ancienne.dureeEffective, const Duration(minutes: 30));

    await v2.close();
    await dossier.delete(recursive: true);
  });

  test('nouvelle installation : schéma complet', () async {
    final db = await DatabaseHelper.ouvrir(
      inMemoryDatabasePath,
      factory: factory,
    );
    expect(await db.getVersion(), DatabaseHelper.databaseVersion);
    expect(await colonnes(db), contains('calories_estimees'));

    // Aller-retour d'une activité avec les nouveaux champs.
    final debut = DateTime(2026, 12, 7, 18);
    final id = await db.insert(
      'activities',
      Activity(
        memberId: 1,
        type: 'tennis_de_table',
        debut: debut,
        fin: debut.add(const Duration(minutes: 45)),
        calories: 120,
        intensite: Intensite.forte,
        distanceKm: 1.5,
        description: 'test',
      ).toMap(),
    );
    final relue = Activity.fromMap(
      (await db.query('activities', where: 'id = ?', whereArgs: [id])).first,
    );
    expect(relue.type, 'tennis_de_table');
    expect(relue.intensite, Intensite.forte);
    expect(relue.distanceKm, 1.5);
    expect(relue.description, 'test');
    expect(relue.caloriesEstimees, isTrue); // nouvelle activité : défaut 1

    await db.close();
  });

  test(
    'une base v2 passe en v3 : duree_active ajoutée, données conservées',
    () async {
      final dossier = await Directory.systemTemp.createTemp('panier_malin_');
      final chemin = '${dossier.path}${Platform.pathSeparator}v2.db';

      // 1) Base v2 avec une activité utilisant les colonnes v2.
      final v2 = await factory.openDatabase(
        chemin,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await DatabaseHelper.creerTablesV1(db);
            await DatabaseHelper.migrerVersV2(db);
          },
        ),
      );
      await v2.insert('activities', {
        'member_id': 1,
        'type': 'tennis',
        'debut': '2026-12-10T18:00:00.000',
        'fin': '2026-12-10T19:00:00.000',
        'calories': 438,
        'source': 'manuel',
        'calories_estimees': 1,
        'intensite': 'moyenne',
      });
      await v2.close();

      // 2) Ouverture avec le code actuel : migration v3.
      final v3 = await DatabaseHelper.ouvrir(chemin, factory: factory);
      expect(await v3.getVersion(), DatabaseHelper.databaseVersion);
      expect(await colonnes(v3), contains('duree_active'));
      final ancienne = Activity.fromMap((await v3.query('activities')).first);
      expect(ancienne.type, 'tennis');
      expect(ancienne.intensite, Intensite.moyenne);
      expect(ancienne.caloriesEstimees, isTrue);
      expect(ancienne.dureeActiveSecondes, isNull);
      expect(ancienne.dureeEffective, const Duration(hours: 1));

      // 3) Une séance avec pauses : durée active ≠ fin − début.
      final debut = DateTime(2026, 12, 20, 10);
      final id = await v3.insert(
        'activities',
        Activity(
          memberId: 1,
          type: 'course',
          debut: debut,
          fin: debut.add(const Duration(minutes: 40)),
          calories: 300,
          source: 'capteur',
          dureeActiveSecondes: 30 * 60 + 15, // 30 min 15 s sans les pauses
        ).toMap(),
      );
      final seance = Activity.fromMap(
        (await v3.query('activities', where: 'id = ?', whereArgs: [id])).first,
      );
      expect(seance.source, 'capteur');
      expect(seance.dureeActiveSecondes, 1815);
      expect(seance.duree, const Duration(minutes: 40));
      expect(seance.dureeEffective, const Duration(minutes: 30, seconds: 15));

      await v3.close();
      await dossier.delete(recursive: true);
    },
  );

  test(
    'une base v3 passe en v4 : table de cache créée, rien d’autre touché',
    () async {
      final dossier = await Directory.systemTemp.createTemp('panier_malin_');
      final chemin = '${dossier.path}${Platform.pathSeparator}v3.db';

      // 1) Base v3 avec une activité.
      final v3 = await factory.openDatabase(
        chemin,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) async {
            await DatabaseHelper.creerTablesV1(db);
            await DatabaseHelper.migrerVersV2(db);
            await DatabaseHelper.migrerVersV3(db);
          },
        ),
      );
      await v3.insert('activities', {
        'member_id': 1,
        'type': 'course',
        'debut': '2026-12-20T10:00:00.000',
        'fin': '2026-12-20T10:40:00.000',
        'calories': 300,
        'source': 'capteur',
        'duree_active': 1815,
      });
      // Schéma de toutes les tables AVANT la migration.
      Future<Map<String, String>> schemas(Database db) async {
        final lignes = await db.rawQuery(
          "SELECT name, sql FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
        );
        return {
          for (final l in lignes) l['name'] as String: l['sql'] as String,
        };
      }

      final avant = await schemas(v3);
      await v3.close();

      // 2) Migration v4.
      final v4 = await DatabaseHelper.ouvrir(chemin, factory: factory);
      expect(await v4.getVersion(), 4);
      final apres = await schemas(v4);

      // Nouvelle table de la Gestion 6…
      expect(apres.keys, contains('calories_api_cache'));
      // … et les autres tables sont strictement identiques.
      for (final table in avant.keys) {
        expect(apres[table], avant[table], reason: table);
      }
      expect(apres.length, avant.length + 1);

      // Données conservées.
      final seance = Activity.fromMap((await v4.query('activities')).first);
      expect(seance.dureeActiveSecondes, 1815);

      // Contrainte UNIQUE(terme, poids_kg).
      await v4.insert('calories_api_cache', {
        'terme': 'running',
        'poids_kg': 60,
        'kcal_par_heure': 600,
        'date_maj': '2026-12-21T10:00:00.000',
      });
      expect(
        () => v4.insert('calories_api_cache', {
          'terme': 'running',
          'poids_kg': 60,
          'kcal_par_heure': 610,
          'date_maj': '2026-12-21T11:00:00.000',
        }),
        throwsA(isA<DatabaseException>()),
      );

      await v4.close();
      await dossier.delete(recursive: true);
    },
  );
}
