import '../data/themealdb_api.dart';
import '../integration/gateways.dart';
import '../logic/calorie_estimator.dart';
import '../logic/chef_photo.dart';
import '../logic/chef_prompts.dart';
import '../logic/dietary_checker.dart';
import '../logic/stock_analysis.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import 'chef_ai.dart';
import 'recipe_service.dart';

/// Ce que le Chef sait de la cuisine au moment de la demande.
class ChefKitchen {
  const ChefKitchen({required this.profile, required this.stock, required this.expiring});
  final HouseholdProfile profile;

  /// Produits utilisables (non périmés, quantité > 0), urgents d'abord.
  final List<StockSnapshot> stock;

  /// Ceux qui périment dans les [expiringSoonDays] jours.
  final List<StockSnapshot> expiring;
}

/// Recette proposée par l'IA, déjà vérifiée par les règles de l'application.
class ChefSuggestion {
  const ChefSuggestion({
    required this.recipe,
    required this.verdict,
    required this.gaspi,
    required this.aiCalories,
    required this.caloriesEstimated,
    required this.attempts,
    this.photoOf,
  });

  /// Nom du plat TheMealDB dont la photo sert d'illustration (null : pas de photo).
  final String? photoOf;

  /// Recette non enregistrée (id null), à valider dans le formulaire.
  final Recipe recipe;

  /// Contrôle allergies/régimes : si refusé, on ne propose pas de l'enregistrer.
  final DietaryVerdict verdict;
  final AntiGaspiScore gaspi;

  /// Calories annoncées par l'IA (avant recalcul).
  final double? aiCalories;

  /// true si les calories ont été recalculées par l'estimateur de l'application.
  final bool caloriesEstimated;

  /// Nombre de demandes à l'IA (2 si la 1ʳᵉ proposition a été refusée).
  final int attempts;
}

/// Réponse du Chef à une question, avec les éventuels interdits qu'elle cite.
class ChefAnswer {
  const ChefAnswer(this.text, this.warnings);
  final String text;
  final List<String> warnings;
}

/// Orchestration du Chef IA : prépare le contexte (stock, foyer), interroge le
/// modèle, puis **vérifie** sa réponse avec les règles existantes :
/// - allergies et régimes : [DietaryChecker] ; une recette refusée est
///   redemandée une fois en expliquant le refus au modèle ;
/// - calories : recalculées par [estimateCalories] quand l'estimation est fiable ;
/// - anti-gaspi : score calculé par l'application, pas par l'IA.
class ChefAssistant {
  ChefAssistant({required this.service, required this.ai, this.maxAttempts = 2});

  final RecipeService service;
  final ChefAi ai;
  final int maxAttempts;

  Future<ChefKitchen> kitchen() async {
    final now = service.now;
    final today = DateTime(now.year, now.month, now.day);
    final profile = await service.profile();
    final usable = (await service.currentStock())
        .where((s) => s.quantity > 0 && !(s.expiryDate?.isBefore(today) ?? false))
        .toList()
      ..sort((a, b) => (a.expiryDate ?? DateTime(9999)).compareTo(b.expiryDate ?? DateTime(9999)));
    return ChefKitchen(
      profile: profile,
      stock: usable,
      expiring: usable.where((s) => isExpiringSoon(s, now)).toList(),
    );
  }

  Future<ChefSuggestion> suggest({
    required List<StockSnapshot> priority,
    required MealType meal,
    required int servings,
    String? wish,
    void Function(int attempt, int chars)? onProgress,
  }) async {
    final k = await kitchen();
    final priorityNames = priority.map((p) => p.name).toSet();
    final request = ChefRecipeRequest(
      priorityProducts: priority,
      otherProducts: [for (final s in k.stock) if (!priorityNames.contains(s.name)) s.name],
      profile: k.profile,
      meal: meal,
      servings: servings,
      now: service.now,
      wish: wish,
    );

    late ChefDraft draft;
    late Recipe recipe;
    late DietaryVerdict verdict;
    var avoid = <String>[];
    var attempt = 0;
    while (attempt < maxAttempts) {
      attempt++;
      final a = attempt;
      draft = await ai.suggestRecipe(
        buildRecipeMessages(request, avoid: avoid),
        userId: service.userId,
        fallbackServings: servings,
        onProgress: onProgress == null ? null : (chars) => onProgress(a, chars),
      );
      recipe = draft.recipe;
      verdict = service.checker.check(recipe, k.profile);
      if (verdict.allowed) break;
      avoid = [...avoid, ...verdict.reasons];
    }

    final aiCalories = recipe.caloriesPerServing;
    final estimate = estimateCalories(recipe.ingredients, recipe.baseServings);
    final recompute = estimate != null && estimate.reliable;
    if (recompute) recipe = recipe.copyWith(caloriesPerServing: estimate.perServing.roundToDouble());

    final photo = verdict.allowed ? await findPhoto(draft) : null;
    if (photo != null) recipe = recipe.copyWith(photo: photo.thumbnail);

    return ChefSuggestion(
      photoOf: photo?.name,
      recipe: recipe,
      verdict: verdict,
      gaspi: antiGaspiScore(recipe.ingredients, k.stock, service.now),
      aiCalories: aiCalories,
      caloriesEstimated: recompute,
      attempts: attempt,
    );
  }

  /// Photo d'illustration sur TheMealDB (l'IA locale ne sait pas dessiner) :
  /// 1. recherches par le nom anglais, le type de plat, puis l'ingrédient (voir
  ///    [photoQueries]) et choix du plat le plus ressemblant ;
  /// 2. sinon, plats contenant l'ingrédient principal.
  /// Sans réseau : pas de photo, la recette reste utilisable.
  Future<MealSummary?> findPhoto(ChefDraft draft) async {
    final name = draft.englishName.isNotEmpty ? draft.englishName : draft.recipe.title;
    final main = draft.mainIngredient;
    try {
      // On rassemble les plats trouvés par plusieurs recherches, puis on garde
      // le plus ressemblant (le type de plat compte double).
      final found = <String, MealSummary>{};
      for (final q in {...photoQueries(name), if (main.length > 2) main}) {
        for (final m in await service.api.searchByName(q)) {
          found[m.id] = m;
        }
        final best = pickIllustration(name, found.values.toList(), requireMatch: true, ingredient: main);
        // Même type de plat trouvé : inutile de chercher plus large.
        if (best != null && similarity(name, best.name, ingredient: main) >= 3) return best;
      }
      final best = pickIllustration(name, found.values.toList(), requireMatch: true, ingredient: main);
      if (best != null) return best;
      if (main.isNotEmpty) {
        return pickIllustration(name, await service.api.filterByIngredient(main), ingredient: main);
      }
    } catch (_) {
      // Hors ligne ou API indisponible : pas de photo.
    }
    return null;
  }
  /// Question posée pendant le mode cuisine (« Chef, … »).
  Future<ChefAnswer> ask({
    required String question,
    required String recipeTitle,
    required List<RecipeIngredient> ingredients,
    RecipeStep? currentStep,
  }) async {
    final k = await kitchen();
    final text = await ai.chat(buildQuestionMessages(
      question: question,
      recipeTitle: recipeTitle,
      ingredients: ingredients,
      currentStep: currentStep,
      stock: k.stock,
      profile: k.profile,
      now: service.now,
    ));
    return ChefAnswer(text, forbiddenMentions(text, k.profile, checker: service.checker));
  }
}
