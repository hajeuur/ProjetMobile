import 'package:flutter/foundation.dart';

import '../integration/gateways.dart';
import '../logic/recipe_insights.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import '../services/recipe_service.dart';

/// Écran « Statistiques » de la gestion Recettes, sur le modèle de l'écran
/// Budget de la gestion 5 : navigation par mois, jauge d'équilibre calorique,
/// indicateurs, graphiques, conseil du jour, badges et rapport PDF.
class RecipeStatsViewModel extends ChangeNotifier {
  RecipeStatsViewModel(this.service) : month = monthOf(service.now);

  final RecipeService service;
  DateTime month;

  bool loading = false;
  String? error;

  HouseholdProfile? household;
  List<Recipe> recipes = [];
  RecipeMonthStats? stats;
  List<MonthCooking> monthly = [];
  List<RecipeBadge> badges = [];
  RecipeAdvice? advice;

  int get recipeCount => recipes.length;
  int get personalCount => recipes.where((r) => r.source == RecipeSource.personal).length;
  int get importedCount => recipeCount - personalCount;
  bool get isCurrentMonth => sameMonth(month, service.now);
  int get unlockedBadges => badges.where((b) => b.unlocked).length;

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final now = service.now;
      household = await service.profile();
      recipes = await service.recipes();
      // Tout l'historique (badges) jusqu'aux repas déjà planifiés à venir.
      final all = await service.repository.mealPlansBetween(service.userId, DateTime(2000), addDays(now, 60));
      final target = household!.dailyCaloriesPerPerson;
      stats = monthStats(all, month, target);
      monthly = monthlyCooking(all, month);
      badges = recipeBadges(allPlans: all, recipes: recipes, dailyTarget: target);
      advice = dailyAdvice(
        now: now,
        recipes: recipes,
        stock: await service.currentStock(),
        profile: household!,
        allPlans: all,
        checker: service.checker,
      );
    } catch (e) {
      error = 'Statistiques indisponibles : $e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> goToMonth(int offset) {
    month = offset == 0 ? monthOf(service.now) : addMonths(month, offset);
    return load();
  }
}
