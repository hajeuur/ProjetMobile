import 'package:panier_malin/core/database/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Outils communs aux tests de la Gestion 6 qui utilisent SQLite.
///
/// La base est la VRAIE base de l'application ([AppDatabase], toutes les
/// gestions), en mémoire. Avant l'intégration, la Gestion 6 créait un membre
/// « Test » dans sa table temporaire ; ici on le crée dans les tables de la
/// Gestion 1 (`users` + `household_members`), avec le même profil :
/// femme née le 01/01/2004, 60 kg, 165 cm, niveau d'activité 1.375.

/// Ouvre une base neuve en mémoire avec le compte n°1 et son membre « Test »
/// (id 1).
Future<Database> ouvrirBaseActivite() async {
  sqfliteFfiInit();
  final db = await AppDatabase.open(
    factory: databaseFactoryFfi,
    path: inMemoryDatabasePath,
  );
  final userId = await ajouterUtilisateur(db, email: 'test@exemple.tn');
  await ajouterMembre(
    db,
    userId: userId,
    nom: 'Test',
    naissance: '2004-01-01',
    sexe: 'femme',
    poids: 60,
    taille: 165,
    niveau: 1.375,
  );
  return db;
}

/// Crée un compte (table `users` de la Gestion 1) et renvoie son id.
Future<int> ajouterUtilisateur(Database db, {required String email}) {
  final maintenant = DateTime(2026, 1, 1).toIso8601String();
  return db.insert('users', {
    'name': email.split('@').first,
    'email': email,
    'created_at': maintenant,
    'updated_at': maintenant,
  });
}

/// Crée un membre (table `household_members` de la Gestion 1).
Future<int> ajouterMembre(
  Database db, {
  required int userId,
  required String nom,
  String? naissance,
  String? sexe,
  double? poids,
  double? taille,
  double? niveau,
}) {
  return db.insert('household_members', {
    'user_id': userId,
    'name': nom,
    'created_at': DateTime(2026, 1, 1).toIso8601String(),
    'birth_date': naissance,
    'sex': sexe,
    'weight_kg': poids,
    'height_cm': taille,
    'activity_level': niveau,
  });
}
