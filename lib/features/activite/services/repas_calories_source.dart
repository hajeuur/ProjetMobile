import '../data/activite_db.dart';
import 'consumed_calories_source.dart';

/// Calories consommées d'après les repas de la Gestion 3 (Recettes).
///
/// LECTURE SEULE des tables `meal_plans` et `recipes` (Gestion 3) et de
/// `household_members` (Gestion 1) : aucune écriture.
///
/// Calcul pour un membre et un jour :
///   1. on prend les repas du jour marqués « cuisinés » (status = 'cooked')
///      dont la recette appartient au compte du membre ;
///   2. chaque repas compte calories_per_serving × servings (toutes les
///      portions servies au foyer) ;
///   3. on divise par le nombre de membres du foyer (chacun mange sa part).
///
/// S'il n'y a aucun repas cuisiné ce jour-là (ou aucune calorie connue), on
/// utilise la valeur [secours] tapée à la main.
class RepasCuisinesCalories implements ConsumedCaloriesSource {
  RepasCuisinesCalories({ActiviteDb? databaseHelper, this.secours = 0})
    : _databaseHelper = databaseHelper ?? ActiviteDb.instance;

  final ActiviteDb _databaseHelper;

  /// Valeur utilisée quand les repas ne donnent rien (saisie manuelle).
  final double secours;

  @override
  Future<double> caloriesConsommees(int memberId, DateTime date) async {
    return await caloriesDesRepas(memberId, date) ?? secours;
  }

  /// Calories par personne des repas cuisinés du jour, ou null s'il n'y en
  /// a pas (pas de repas cuisiné, calories inconnues, tables absentes).
  Future<double?> caloriesDesRepas(int memberId, DateTime date) async {
    try {
      final db = await _databaseHelper.database;

      // Compte du membre et taille de son foyer (Gestion 1).
      final foyer = await db.rawQuery(
        '''
        SELECT hm.user_id AS user_id,
               (SELECT COUNT(*) FROM household_members WHERE user_id = hm.user_id) AS membres
        FROM household_members hm
        WHERE hm.id = ?''',
        [memberId],
      );
      if (foyer.isEmpty) return null;
      final userId = foyer.first['user_id'] as int;
      final membres = (foyer.first['membres'] as int?) ?? 1;

      // Repas cuisinés du jour (Gestion 3). La date est au format AAAA-MM-JJ.
      final lignes = await db.rawQuery(
        '''
        SELECT SUM(r.calories_per_serving * mp.servings) AS total
        FROM meal_plans mp
        JOIN recipes r ON r.id = mp.recipe_id
        WHERE r.user_id = ?
          AND mp.date = ?
          AND mp.status = 'cooked'
          AND r.calories_per_serving IS NOT NULL''',
        [userId, cleDuJourRepas(date)],
      );
      final total = (lignes.first['total'] as num?)?.toDouble();
      if (total == null || total <= 0) return null;
      return (total / (membres < 1 ? 1 : membres)).roundToDouble();
    } catch (_) {
      // Gestion 3 absente (tests, base ancienne) : pas de plantage, on
      // revient à la saisie manuelle.
      return null;
    }
  }
}

/// Même format de date que la Gestion 3 (`dateKey` de meal_plan.dart).
String cleDuJourRepas(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
