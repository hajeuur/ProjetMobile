import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../features/magasin/data/demo_stores.dart';
import '../../features/magasin/services/store_service.dart';
import '../../features/magasin/view_models/geofence_settings_view_model.dart';
import '../../features/magasin/view_models/store_list_view_model.dart';
import '../../features/recipes/data/demo_recipes.dart';
import '../../features/recipes/services/recipe_service.dart';
import '../../features/recipes/viewmodels/meal_plan_view_model.dart';
import '../../features/recipes/viewmodels/recipe_list_view_model.dart';
import '../../features/recipes/viewmodels/recipe_stats_view_model.dart';
import '../../features/shopping/data/demo_shopping.dart';
import '../../features/shopping/services/shopping_service.dart';
import '../../features/shopping/viewmodels/budget_view_model.dart';
import '../../features/shopping/viewmodels/receipts_view_model.dart';
import '../../features/shopping/viewmodels/shopping_lists_view_model.dart';

/// Données de chaque compte, communes aux gestions.
///
/// Les données sont séparées par utilisateur (règle commune du cahier des
/// charges) : quand un compte se connecte pour la première fois, il reçoit les
/// données de démonstration de chaque gestion, puis tous les écrans se
/// rechargent pour afficher **ses** recettes, **ses** listes et **son** budget.

/// Données de démonstration d'un compte. Chaque gestion ne les écrit qu'une
/// fois par compte (elle vérifie d'abord qu'il n'a encore rien).
Future<void> seedDemoDataFor({
  required RecipeService recipes,
  ShoppingService? shopping,
  StoreService? magasins,
  required int userId,
  required DateTime now,
}) async {
  await seedDemoRecipesIfEmpty(recipes.repository, userId);
  await seedDemoMealHistory(recipes.repository, userId, now);
  // Les magasins d'abord : les tickets et la liste de démo y font référence.
  var storeIds = const <int, int>{};
  if (magasins != null) {
    await seedDemoStoresIfEmpty(magasins, userId);
    storeIds = await _demoStoreIds(magasins, userId);
  }
  if (shopping != null) await seedDemoShoppingIfEmpty(shopping.repository, userId, now, storeIds: storeIds);
}

/// Numéro des magasins de démo de la gestion 5 → magasins réels de ce compte.
Future<Map<int, int>> _demoStoreIds(StoreService magasins, int userId) async {
  const names = {1: 'Carrefour La Marsa', 2: 'Monoprix Lafayette', 3: 'Aziza Ennasr', 4: 'Marché central'};
  final byName = {for (final s in await magasins.getStores(userId)) s.name: s.id!};
  return {for (final e in names.entries) if (byName[e.value] != null) e.key: byName[e.value]!};
}

/// Recharge les écrans de toutes les gestions présentes.
void reloadAllGestions(BuildContext context) {
  void reload<T>(void Function(T vm) load) {
    try {
      load(context.read<T>());
    } catch (_) {
      // Gestion absente (tests, intégration partielle).
    }
  }

  // Gestion 3 — Recettes.
  reload<RecipeListViewModel>((vm) => vm.load());
  reload<MealPlanViewModel>((vm) => vm.load());
  reload<RecipeStatsViewModel>((vm) => vm.load());
  // Gestion 5 — Courses et Budget.
  reload<ShoppingListsViewModel>((vm) => vm.load());
  reload<ReceiptsViewModel>((vm) => vm.load());
  reload<BudgetViewModel>((vm) => vm.load());
  reload<PriceAlertsViewModel>((vm) => vm.load());
  // Gestion 4 — Magasins.
  reload<StoreListViewModel>((vm) => vm.loadStores());
  reload<GeofenceSettingsViewModel>((vm) => vm.refreshGeofences());
}

/// L'utilisateur connecté a changé : données de démo du compte, puis rechargement.
Future<void> onUserChanged(BuildContext context, int userId) async {
  final recipes = context.read<RecipeService>();
  ShoppingService? shopping;
  try {
    shopping = context.read<ShoppingService>();
  } catch (_) {}
  StoreService? magasins;
  try {
    magasins = context.read<StoreService>();
  } catch (_) {}
  await seedDemoDataFor(recipes: recipes, shopping: shopping, magasins: magasins, userId: userId, now: recipes.now);
  if (context.mounted) reloadAllGestions(context);
}
