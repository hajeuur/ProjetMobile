import '../integration/gateways.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import 'dietary_checker.dart';
import 'stock_analysis.dart';

/// Statistiques, équilibre calorique, badges et conseil du jour de la gestion
/// Recettes. Fonctions pures (aucune base, aucun écran) : faciles à tester.
/// Sur le modèle de l'écran Budget de la gestion 5, adapté aux repas.

DateTime monthOf(DateTime d) => DateTime(d.year, d.month);
DateTime addMonths(DateTime month, int n) => DateTime(month.year, month.month + n);
bool sameMonth(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;

// ---------------------------------------------------------------------------
// Équilibre calorique
// ---------------------------------------------------------------------------

enum BalanceLevel {
  none('Pas encore de repas cuisiné'),
  low('Repas plutôt légers'),
  ok('Repas équilibrés'),
  high('Repas plutôt copieux');

  const BalanceLevel(this.label);
  final String label;
}

/// Calories des repas cuisinés comparées à la cible du foyer (gestion 1).
///
/// Pour chaque repas : cible = objectif journalier × part du repas
/// (petit-déjeuner 25 %, déjeuner 40 %, dîner 35 %). Le ratio est la moyenne
/// de « calories du repas / cible du repas » : 100 % = pile dans l'objectif.
/// Comparer repas par repas évite de pénaliser un jour où un repas n'a pas été
/// noté. Équilibré entre 85 % et 115 %.
class CalorieBalance {
  const CalorieBalance({required this.ratio, required this.meals, required this.dailyTarget});
  final double? ratio;
  final int meals;
  final double dailyTarget;

  static const low = 0.85;
  static const high = 1.15;

  BalanceLevel get level {
    final r = ratio;
    if (r == null) return BalanceLevel.none;
    if (r < low) return BalanceLevel.low;
    if (r > high) return BalanceLevel.high;
    return BalanceLevel.ok;
  }

  static CalorieBalance of(Iterable<MealPlan> cooked, double dailyTarget) {
    final ratios = [
      for (final p in cooked)
        if (p.recipe?.caloriesPerServing != null && dailyTarget > 0)
          p.recipe!.caloriesPerServing! / (dailyTarget * p.meal.calorieShare),
    ];
    return CalorieBalance(
      ratio: ratios.isEmpty ? null : ratios.reduce((a, b) => a + b) / ratios.length,
      meals: ratios.length,
      dailyTarget: dailyTarget,
    );
  }
}

/// Le repas est-il dans ±15 % de sa cible ?
bool isBalancedMeal(MealPlan p, double dailyTarget) {
  final kcal = p.recipe?.caloriesPerServing;
  if (kcal == null || dailyTarget <= 0) return false;
  final r = kcal / (dailyTarget * p.meal.calorieShare);
  return r >= CalorieBalance.low && r <= CalorieBalance.high;
}

// ---------------------------------------------------------------------------
// Statistiques du mois
// ---------------------------------------------------------------------------

class MonthCooking {
  const MonthCooking(this.month, this.meals, this.averageKcal);
  final DateTime month;
  final int meals;

  /// Calories moyennes par repas et par personne (0 si aucun repas).
  final double averageKcal;
}

class RecipeMonthStats {
  const RecipeMonthStats({
    required this.month,
    required this.cooked,
    required this.planned,
    required this.averageKcal,
    required this.savedProducts,
    required this.distinctRecipes,
    required this.categories,
    required this.top,
    required this.balance,
  });

  final DateTime month;

  /// Repas cuisinés dans le mois.
  final int cooked;

  /// Repas encore « prévus » dans le mois.
  final int planned;
  final double averageKcal;

  /// Produits qui périmaient bientôt, utilisés par les repas du mois.
  final int savedProducts;
  final int distinctRecipes;

  /// Repas cuisinés par catégorie de recette (Plat, Soupe, Breakfast…).
  final Map<String, int> categories;

  /// Recettes les plus cuisinées du mois : (titre, nombre).
  final List<(String, int)> top;
  final CalorieBalance balance;
}

double _averageKcal(Iterable<MealPlan> cooked) {
  final kcal = [for (final p in cooked) ?p.recipe?.caloriesPerServing];
  return kcal.isEmpty ? 0 : kcal.reduce((a, b) => a + b) / kcal.length;
}

RecipeMonthStats monthStats(List<MealPlan> plans, DateTime month, double dailyTarget) {
  final inMonth = plans.where((p) => sameMonth(p.date, month)).toList();
  final cooked = inMonth.where((p) => p.status == MealStatus.cooked).toList();

  final categories = <String, int>{};
  final counts = <String, int>{};
  for (final p in cooked) {
    final c = p.recipe?.category?.trim();
    final cat = (c == null || c.isEmpty) ? 'Sans catégorie' : (c == 'Breakfast' ? 'Petit-déjeuner' : c);
    categories[cat] = (categories[cat] ?? 0) + 1;
    final title = p.recipe?.title ?? 'Recette supprimée';
    counts[title] = (counts[title] ?? 0) + 1;
  }
  final top = counts.entries.map((e) => (e.key, e.value)).toList()
    ..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.compareTo(b.$1));

  return RecipeMonthStats(
    month: monthOf(month),
    cooked: cooked.length,
    planned: inMonth.length - cooked.length,
    averageKcal: _averageKcal(cooked),
    savedProducts: cooked.fold(0, (s, p) => s + p.savedProducts),
    distinctRecipes: cooked.map((p) => p.recipeId).toSet().length,
    categories: categories,
    top: top.take(5).toList(),
    balance: CalorieBalance.of(cooked, dailyTarget),
  );
}

/// Repas cuisinés par mois, sur [count] mois jusqu'à [until] inclus.
List<MonthCooking> monthlyCooking(List<MealPlan> plans, DateTime until, {int count = 6}) => [
      for (var i = count - 1; i >= 0; i--)
        () {
          final m = addMonths(monthOf(until), -i);
          final cooked = plans.where((p) => p.status == MealStatus.cooked && sameMonth(p.date, m));
          return MonthCooking(m, cooked.length, _averageKcal(cooked));
        }(),
    ];

// ---------------------------------------------------------------------------
// Badges et défis
// ---------------------------------------------------------------------------

/// Badge : récompense calculée à partir des repas cuisinés (comme les badges du
/// budget de la gestion 5).
class RecipeBadge {
  const RecipeBadge({
    required this.id,
    required this.title,
    required this.description,
    required this.progress,
    required this.goal,
  });

  final String id;
  final String title;
  final String description;
  final int progress;
  final int goal;

  bool get unlocked => progress >= goal;
  double get ratio => goal == 0 ? 1 : (progress / goal).clamp(0, 1).toDouble();
}

/// Plus longue suite de jours consécutifs avec au moins un repas cuisiné.
int longestCookingStreak(Iterable<MealPlan> plans) {
  final days = {for (final p in plans) if (p.status == MealStatus.cooked) dateOnly(p.date)}.toList()..sort();
  var best = 0;
  var current = 0;
  DateTime? previous;
  for (final d in days) {
    current = (previous != null && addDays(previous, 1) == d) ? current + 1 : 1;
    if (current > best) best = current;
    previous = d;
  }
  return best;
}

/// Le plus grand nombre de repas planifiés (prévus ou cuisinés) sur une même semaine.
int bestPlannedWeek(Iterable<MealPlan> plans) {
  final perWeek = <DateTime, int>{};
  for (final p in plans) {
    final w = weekStartOf(p.date);
    perWeek[w] = (perWeek[w] ?? 0) + 1;
  }
  return perWeek.values.fold(0, (m, v) => v > m ? v : m);
}

List<RecipeBadge> recipeBadges({
  required List<MealPlan> allPlans,
  required List<Recipe> recipes,
  required double dailyTarget,
}) {
  final cooked = allPlans.where((p) => p.status == MealStatus.cooked).toList();
  return [
    RecipeBadge(
      id: 'first',
      title: 'Premier repas',
      description: 'Cuisiner un premier repas avec l\'application',
      progress: cooked.length,
      goal: 1,
    ),
    RecipeBadge(
      id: 'streak',
      title: 'Chef régulier',
      description: 'Cuisiner 7 jours d\'affilée',
      progress: longestCookingStreak(cooked),
      goal: 7,
    ),
    RecipeBadge(
      id: 'antigaspi',
      title: 'Anti-gaspi',
      description: 'Sauver 10 produits qui allaient périmer',
      progress: cooked.fold(0, (s, p) => s + p.savedProducts),
      goal: 10,
    ),
    RecipeBadge(
      id: 'variety',
      title: 'Cuisine variée',
      description: 'Cuisiner 15 recettes différentes',
      progress: cooked.map((p) => p.recipeId).toSet().length,
      goal: 15,
    ),
    RecipeBadge(
      id: 'balance',
      title: 'Bien équilibré',
      description: 'Cuisiner 10 repas proches de leur cible calorique (±15 %)',
      progress: cooked.where((p) => isBalancedMeal(p, dailyTarget)).length,
      goal: 10,
    ),
    RecipeBadge(
      id: 'planner',
      title: 'Planificateur',
      description: 'Planifier 14 repas sur une même semaine',
      progress: bestPlannedWeek(allPlans),
      goal: 14,
    ),
    RecipeBadge(
      id: 'explorer',
      title: 'Explorateur',
      description: 'Importer 3 recettes de TheMealDB',
      progress: recipes.where((r) => r.source == RecipeSource.themealdb).length,
      goal: 3,
    ),
  ];
}

// ---------------------------------------------------------------------------
// Conseil du jour
// ---------------------------------------------------------------------------

enum AdviceTone { good, caution, alert }

class RecipeAdvice {
  const RecipeAdvice({required this.title, required this.message, this.tone = AdviceTone.good, this.recipe});
  final String title;
  final String message;
  final AdviceTone tone;

  /// Recette proposée par le conseil (bouton « Voir la recette »).
  final Recipe? recipe;
}

String _list(List<String> names) => switch (names.length) {
      0 => '',
      1 => names.first,
      _ => '${names.take(names.length - 1).join(', ')} et ${names.last}',
    };

/// Conseil du jour : une seule règle, la plus utile, par ordre de priorité.
/// 1. produits qui périment demain → la recette compatible qui en utilise le plus ;
/// 2. produits qui périment dans 3 jours → idem ;
/// 3. repas des 30 derniers jours trop copieux / trop légers → une recette adaptée ;
/// 4. rien de prévu aujourd'hui → planifier ;
/// 5. une recette souvent cuisinée oubliée depuis 3 semaines ;
/// 6. sinon, des encouragements.
RecipeAdvice dailyAdvice({
  required DateTime now,
  required List<Recipe> recipes,
  required List<StockSnapshot> stock,
  required HouseholdProfile profile,
  required List<MealPlan> allPlans,
  DietaryChecker checker = const DietaryChecker(),
}) {
  final today = dateOnly(now);
  final compatible = recipes.where((r) => checker.check(r, profile).allowed).toList();

  // 1 et 2. Anti-gaspi.
  final expiring = stock.where((s) => s.quantity > 0 && isExpiringSoon(s, now)).toList()
    ..sort((a, b) => a.expiryDate!.compareTo(b.expiryDate!));
  if (expiring.isNotEmpty) {
    Recipe? best;
    var bestScore = 0;
    for (final r in compatible) {
      final score = antiGaspiScore(r.ingredients, stock, now).expiringSoon;
      if (score > bestScore) {
        best = r;
        bestScore = score;
      }
    }
    final urgent = expiring.where((s) => s.expiryDate!.difference(today).inDays <= 1).toList();
    final names = _list((urgent.isNotEmpty ? urgent : expiring).take(3).map((s) => s.name).toList());
    final when = urgent.isNotEmpty ? 'périme${urgent.length > 1 ? 'nt' : ''} d\'ici demain' : 'périme${expiring.length > 1 ? 'nt' : ''} dans 3 jours ou moins';
    if (best != null) {
      return RecipeAdvice(
        title: 'Anti-gaspi',
        message: '$names $when : « ${best.title} » en utilise $bestScore. '
            '${urgent.isNotEmpty ? 'Cuisinez-la aujourd\'hui !' : 'Pensez à la planifier cette semaine.'}',
        tone: urgent.isNotEmpty ? AdviceTone.alert : AdviceTone.caution,
        recipe: best,
      );
    }
  }

  // 3. Équilibre calorique des 30 derniers jours.
  final recent = allPlans.where((p) =>
      p.status == MealStatus.cooked && !p.date.isBefore(addDays(today, -30)) && !p.date.isAfter(today));
  final balance = CalorieBalance.of(recent, profile.dailyCaloriesPerPerson);
  final withKcal = compatible.where((r) => r.caloriesPerServing != null).toList();
  if (balance.meals >= 5 && withKcal.isNotEmpty && balance.level != BalanceLevel.ok) {
    final pct = (balance.ratio! * 100).round();
    withKcal.sort((a, b) => a.caloriesPerServing!.compareTo(b.caloriesPerServing!));
    if (balance.level == BalanceLevel.high) {
      final light = withKcal.first;
      return RecipeAdvice(
        title: 'Équilibre',
        message: 'Vos repas du mois sont à $pct % de leur cible : essayez un plat plus léger, '
            'comme « ${light.title} » (${light.caloriesPerServing!.round()} kcal).',
        tone: AdviceTone.caution,
        recipe: light,
      );
    }
    final hearty = withKcal.last;
    return RecipeAdvice(
      title: 'Équilibre',
      message: 'Vos repas du mois sont plutôt légers ($pct % de leur cible) : ajoutez un féculent ou '
          'essayez « ${hearty.title} » (${hearty.caloriesPerServing!.round()} kcal).',
      tone: AdviceTone.caution,
      recipe: hearty,
    );
  }

  // 4. Rien de prévu aujourd'hui.
  if (!allPlans.any((p) => dateOnly(p.date) == today)) {
    return const RecipeAdvice(
      title: 'Planning',
      message: 'Rien de prévu aujourd\'hui : planifiez un repas ou générez le menu de la semaine '
          '(onglet Planning).',
      tone: AdviceTone.caution,
    );
  }

  // 5. Une recette souvent cuisinée, oubliée depuis 3 semaines.
  final lastCooked = <int, DateTime>{};
  final timesCooked = <int, int>{};
  for (final p in allPlans.where((p) => p.status == MealStatus.cooked)) {
    timesCooked[p.recipeId] = (timesCooked[p.recipeId] ?? 0) + 1;
    final last = lastCooked[p.recipeId];
    if (last == null || p.date.isAfter(last)) lastCooked[p.recipeId] = p.date;
  }
  final forgotten = compatible
      .where((r) => (timesCooked[r.id] ?? 0) >= 2 && today.difference(lastCooked[r.id]!).inDays >= 21)
      .toList()
    ..sort((a, b) => timesCooked[b.id]!.compareTo(timesCooked[a.id]!));
  if (forgotten.isNotEmpty) {
    final r = forgotten.first;
    return RecipeAdvice(
      title: 'Idée',
      message: 'Cela fait ${today.difference(lastCooked[r.id]!).inDays} jours que vous n\'avez pas cuisiné '
          '« ${r.title} », une de vos recettes préférées.',
      recipe: r,
    );
  }

  return const RecipeAdvice(
    title: 'Bravo',
    message: 'Repas équilibrés, rien ne périme et le planning est prêt : continuez comme ça !',
  );
}
