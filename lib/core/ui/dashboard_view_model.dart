import 'package:flutter/foundation.dart';

import '../../features/recipes/integration/gateways.dart';
import '../../features/recipes/logic/stock_analysis.dart';
import '../../features/recipes/models/meal_plan.dart';
import '../../features/recipes/services/recipe_service.dart';
import '../../features/shopping/logic/budget_forecast.dart';
import '../../features/shopping/models/dates.dart' as shop_dates;
import '../../features/shopping/services/shopping_service.dart';

/// Résumé du jour affiché sur le tableau de bord : il lit chaque gestion par
/// son service (jamais leurs tables directement).
class DashboardViewModel extends ChangeNotifier {
  DashboardViewModel({required this.recipes, this.shopping});

  final RecipeService recipes;
  final ShoppingService? shopping;

  bool loading = false;
  String? error;

  /// Gestion 1 (via Recettes) : membres, allergies, régimes, objectif calorique.
  HouseholdProfile? household;

  /// Gestion 3 : repas prévus aujourd'hui, produits à consommer vite.
  List<MealPlan> todayMeals = [];
  List<StockSnapshot> expiring = [];

  /// Gestion 5 : budget du mois, articles restant à acheter.
  BudgetSnapshot? budget;
  int pendingItems = 0;

  DateTime get now => recipes.now;

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final today = dateOnly(now);
      household = await recipes.profile();
      final week = await recipes.week(weekStartOf(today));
      todayMeals = week.where((p) => dateOnly(p.date) == today).toList()
        ..sort((a, b) => a.meal.index.compareTo(b.meal.index));
      expiring = (await recipes.currentStock())
          .where((s) => s.quantity > 0 && isExpiringSoon(s, now))
          .toList()
        ..sort((a, b) => a.expiryDate!.compareTo(b.expiryDate!));
      final shop = shopping;
      if (shop != null) {
        budget = await shop.snapshot(shop_dates.monthStart(now));
        pendingItems = await shop.pendingItemCount();
      }
    } catch (e) {
      error = 'Tableau de bord indisponible : $e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }
}
