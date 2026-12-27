import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';

/// Accès à la base unique de l'application pour les dépôts de la Gestion 6.
///
/// Les tables sont décrites dans `activity_schema.dart` et créées par
/// [AppDatabase] (comme pour les autres gestions). Cette classe donne
/// seulement la connexion :
/// - dans l'application, `main.dart` lui passe la base déjà ouverte
///   ([utiliser]) : une seule connexion partagée ;
/// - dans le service en arrière-plan (autre isolate, sans `main.dart`), la
///   base est ouverte à la première utilisation par [AppDatabase.open] ;
/// - dans les tests, [ActiviteDb.pourTests] reçoit une base en mémoire.
class ActiviteDb {
  ActiviteDb._();

  static final ActiviteDb instance = ActiviteDb._();

  /// Pour les tests uniquement : utilise une base déjà ouverte.
  ActiviteDb.pourTests(Database db) : _database = Future.value(db);

  Future<Database>? _database;

  Future<Database> get database => _database ??= AppDatabase.open();

  /// Appelé par `main.dart` avec la base ouverte au démarrage.
  void utiliser(Database db) => _database = Future.value(db);
}
