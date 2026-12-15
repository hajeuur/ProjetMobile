import 'dart:io';

import 'package:hive_ce/hive.dart';
import 'package:produits_stock/core/db/app_database.dart';

/// Initialise Hive dans un dossier temporaire (à appeler une fois par fichier
/// de test via `setUpAll`).
Future<Directory> initTestHive() async {
  final dir = await Directory.systemTemp.createTemp('produits_stock_hive_');
  Hive.init(dir.path);
  return dir;
}

/// Ferme Hive et supprime le dossier temporaire (`tearDownAll`).
Future<void> disposeTestHive(Directory dir) async {
  await Hive.close();
  await dir.delete(recursive: true);
}

/// Renvoie un [AppDatabase] isolé : chaque test utilise sa propre boîte Hive.
AppDatabase createTestAppDatabase(String boxName) =>
    AppDatabase.test(boxName: boxName);
