/// D'où viennent les calories CONSOMMÉES (mangées) d'un membre pour un jour.
///
/// C'est une « interface » : le service du bilan ne sait pas comment la
/// valeur est obtenue, il appelle seulement [caloriesConsommees].
///
/// Pour l'instant : saisie manuelle ([SaisieManuelleCalories]).
/// PLUS TARD : la Gestion 3 (table meal_plans, en LECTURE SEULE pour nous)
/// fournira une autre implémentation, par exemple `MealPlanCaloriesSource`,
/// qui additionnera les calories des repas planifiés du jour. Il suffira de
/// la passer au service à la place de la saisie manuelle.
abstract class ConsumedCaloriesSource {
  Future<double> caloriesConsommees(int memberId, DateTime date);
}

/// Implémentation temporaire : la valeur tapée par l'utilisateur.
class SaisieManuelleCalories implements ConsumedCaloriesSource {
  const SaisieManuelleCalories(this.valeur);

  final double valeur;

  @override
  Future<double> caloriesConsommees(int memberId, DateTime date) async {
    return valeur;
  }
}
