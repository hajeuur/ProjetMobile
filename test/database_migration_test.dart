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

  test('une base v1 existante passe en v2 sans perdre les activités', () async {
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
    expect(await v2.getVersion(), 2);
    expect(
      await colonnes(v2),
      containsAll([
        'calories_estimees',
        'distance_km',
        'intensite',
        'description',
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

    await v2.close();
    await dossier.delete(recursive: true);
  });

  test('nouvelle installation : schéma v2 complet', () async {
    final db = await DatabaseHelper.ouvrir(
      inMemoryDatabasePath,
      factory: factory,
    );
    expect(await db.getVersion(), 2);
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
}
