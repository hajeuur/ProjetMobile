import '../integration/gateways.dart';
import '../models/meal_plan.dart';
import '../models/recipe.dart';
import 'dietary_checker.dart';
import 'text_matching.dart';

/// Construction des messages envoyés au modèle d'IA local (Ollama) et lecture
/// de ses réponses. Fonctions pures : aucune requête réseau ici, donc tout est
/// testable sans Ollama.
///
/// Principe : l'IA **propose**, les règles de l'application **vérifient**
/// (allergies et régimes avec [DietaryChecker], calories avec l'estimateur).

/// Unités autorisées dans une recette générée : celles que comprennent les
/// conversions du stock et des calories (`units.dart`). « » = sans quantité.
const chefUnits = ['g', 'kg', 'ml', 'cl', 'l', 'pièce', 'cas', 'cac', 'gousse', 'tranche', 'pincée', ''];

/// Catégories autorisées (« Breakfast » = petit-déjeuner, reconnu par le menu).
const chefCategories = ['Plat', 'Entrée', 'Soupe', 'Salade', 'Breakfast', 'Dessert'];

/// Un message de la conversation avec le modèle.
class ChefMessage {
  const ChefMessage(this.role, this.content);
  const ChefMessage.system(this.content) : role = 'system';
  const ChefMessage.user(this.content) : role = 'user';

  final String role;
  final String content;

  Map<String, String> toJson() => {'role': role, 'content': content};
}

/// Ce que l'utilisateur demande au Chef IA.
class ChefRecipeRequest {
  const ChefRecipeRequest({
    required this.priorityProducts,
    required this.otherProducts,
    required this.profile,
    required this.meal,
    required this.servings,
    required this.now,
    this.wish,
  });

  /// Produits à utiliser en priorité (en général ceux qui périment bientôt).
  final List<StockSnapshot> priorityProducts;

  /// Noms des autres produits disponibles dans le stock.
  final List<String> otherProducts;
  final HouseholdProfile profile;
  final MealType meal;
  final int servings;
  final DateTime now;

  /// Envie libre : « rapide », « une soupe », « sans four »…
  final String? wish;

  /// Calories visées par portion = objectif journalier × part du repas.
  double get targetCaloriesPerServing => profile.dailyCaloriesPerPerson * meal.calorieShare;
}

/// Format JSON imposé au modèle (option `format` d'Ollama). L'ordre des champs
/// compte : le modèle écrit d'abord le titre et la catégorie, puis le reste.
const Map<String, Object> chefRecipeSchema = {
  'type': 'object',
  'properties': {
    'title': {'type': 'string'},
    'category': {'type': 'string', 'enum': chefCategories},
    'englishName': {'type': 'string'},
    'mainIngredient': {'type': 'string'},
    'prepTimeMin': {'type': 'integer'},
    'servings': {'type': 'integer'},
    'caloriesPerServing': {'type': 'number'},
    'ingredients': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'quantity': {'type': 'number'},
          'unit': {'type': 'string', 'enum': chefUnits},
        },
        'required': ['name', 'quantity', 'unit'],
      },
    },
    'steps': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'text': {'type': 'string'},
          'durationMin': {'type': 'integer'},
        },
        'required': ['text', 'durationMin'],
      },
    },
  },
  'required': [
    'title', 'category', 'englishName', 'mainIngredient', 'prepTimeMin', 'servings', 'caloriesPerServing',
    'ingredients', 'steps',
  ],
};

String _mealLabel(MealType m) => switch (m) {
      MealType.breakfast => 'petit-déjeuner (catégorie Breakfast)',
      MealType.lunch => 'déjeuner',
      MealType.dinner => 'dîner',
    };

/// Mots interdits par les allergies et régimes du foyer, en clair pour l'IA.
/// Les mêmes listes servent ensuite à vérifier sa réponse.
List<String> forbiddenRules(HouseholdProfile profile) => [
      for (final a in profile.allergies)
        'Allergie « $a » : aucun de ces ingrédients → ${_frenchFirst(allergenKeywords[normalize(a)] ?? [a]).join(', ')}.',
      for (final d in profile.diets)
        if (dietForbidden[normalize(d)] case final words?)
          'Régime « $d » : aucun de ces ingrédients → ${_frenchFirst(words).take(14).join(', ')}.',
    ];

/// Garde l'ordre des listes (mots français en premier dans `dietary_checker`).
List<String> _frenchFirst(List<String> words) => words.toSet().toList();

String _product(StockSnapshot s, DateTime now) {
  final q = s.unit == null ? formatQuantity(s.quantity) : '${formatQuantity(s.quantity)} ${s.unit}';
  if (s.expiryDate == null) return '${s.name} ($q)';
  final today = DateTime(now.year, now.month, now.day);
  final days = s.expiryDate!.difference(today).inDays;
  final when = days <= 0 ? 'périme aujourd\'hui' : 'périme dans $days j';
  return '${s.name} ($q, $when)';
}

/// Messages pour « invente une recette avec ce qui va périmer ».
/// [avoid] : raisons d'un refus précédent, renvoyées au modèle pour qu'il corrige.
List<ChefMessage> buildRecipeMessages(ChefRecipeRequest r, {List<String> avoid = const []}) {
  final rules = forbiddenRules(r.profile);
  final user = StringBuffer()
    ..writeln('Repas : ${_mealLabel(r.meal)}, ${r.servings} portions, '
        'environ ${r.targetCaloriesPerServing.round()} kcal par portion.')
    ..writeln(r.priorityProducts.isEmpty
        ? 'Aucun produit urgent : utilise surtout les produits disponibles.'
        : 'À utiliser en priorité (ils périment bientôt) : '
            '${r.priorityProducts.map((s) => _product(s, r.now)).join(' ; ')}.')
    ..writeln(r.otherProducts.isEmpty ? '' : 'Autres produits disponibles si besoin : ${r.otherProducts.join(', ')}.');
  if (r.wish != null && r.wish!.trim().isNotEmpty) user.writeln('Envie : ${r.wish!.trim()}.');
  if (rules.isNotEmpty) user.writeln('INTERDIT :\n${rules.map((l) => '- $l').join('\n')}');
  if (avoid.isNotEmpty) {
    user.writeln('Ta proposition précédente a été REFUSÉE pour : ${avoid.join(' ; ')}. '
        'Propose une autre recette sans ces ingrédients.');
  }

  return [
    const ChefMessage.system(
      'Tu es un chef cuisinier qui aide une famille à cuisiner sans gaspiller. '
      'Invente UNE recette réaliste, simple et bonne, en français, adaptée au repas demandé. '
      'Tu n\'es pas obligé d\'utiliser tous les produits : choisis ceux qui vont bien ensemble, '
      'en priorité ceux qui périment bientôt. Tu peux ajouter des ingrédients de base (sel, poivre, épices, eau). '
      'Règles du JSON : '
      'title = nom appétissant EN FRANÇAIS ; '
      'category = Breakfast pour un petit-déjeuner, Dessert seulement pour un dessert sucré, sinon Plat, Entrée, Soupe ou Salade ; '
      'englishName = nom courant du plat EN ANGLAIS, 2 à 4 mots (ex. « Chicken Rice », « Vegetable Omelette ») ; '
      'mainIngredient = ingrédient principal EN ANGLAIS, un mot ou deux (ex. « chicken », « eggs ») ; '
      'ingredients[].name = nom simple au singulier (ex. « Tomate », « Poulet ») ; '
      'quantity = quantité totale pour toutes les portions, unit = unité parmi la liste ; '
      'unit = « pièce » pour ce qui se compte (œuf, tomate, oignon), « gousse » pour l\'ail ; '
      'quantity = 0 et unit = « » seulement pour sel, poivre et épices « à volonté » ; '
      'steps = 3 à 7 étapes courtes et précises ; durationMin = durée de l\'étape en minutes, 0 si aucune. '
      'Respecte STRICTEMENT les interdits.',
    ),
    ChefMessage.user(user.toString().trim()),
  ];
}

/// Recette proposée + indices pour trouver une photo d'illustration.
class ChefDraft {
  const ChefDraft(this.recipe, {this.englishName = '', this.mainIngredient = ''});
  final Recipe recipe;

  /// Nom du plat en anglais (TheMealDB est en anglais).
  final String englishName;

  /// Ingrédient principal en anglais.
  final String mainIngredient;
}

/// Comme [parseChefRecipe], en gardant aussi les indices de photo.
ChefDraft parseChefDraft(Object? json, {required int userId, required int fallbackServings}) {
  final recipe = parseChefRecipe(json, userId: userId, fallbackServings: fallbackServings);
  final m = json as Map;
  String str(Object? v) => v is String ? v.trim() : '';
  return ChefDraft(recipe, englishName: str(m['englishName']), mainIngredient: str(m['mainIngredient']));
}

/// Transforme le JSON du modèle en [Recipe] (non enregistrée : id null).
/// Lève [FormatException] si la réponse est inutilisable.
Recipe parseChefRecipe(Object? json, {required int userId, required int fallbackServings}) {
  if (json is! Map) throw const FormatException('Réponse du Chef IA illisible.');
  String str(Object? v) => v is String ? v.trim() : '';
  num? number(Object? v) => v is num ? v : (v is String ? num.tryParse(v.replaceAll(',', '.')) : null);

  final title = str(json['title']);
  if (title.isEmpty) throw const FormatException('La recette proposée n\'a pas de titre.');

  final ingredients = <RecipeIngredient>[];
  for (final i in json['ingredients'] is List ? json['ingredients'] as List : const []) {
    if (i is! Map) continue;
    final name = str(i['name']);
    if (name.isEmpty) continue;
    final q = number(i['quantity']);
    final unit = str(i['unit']);
    ingredients.add(RecipeIngredient(
      name: name[0].toUpperCase() + name.substring(1),
      quantity: q == null || q <= 0 ? null : double.parse(q.toDouble().toStringAsFixed(2)),
      unit: unit.isEmpty || q == null || q <= 0 ? null : unit,
    ));
  }
  if (ingredients.isEmpty) throw const FormatException('La recette proposée n\'a pas d\'ingrédient.');

  final steps = <RecipeStep>[];
  for (final s in json['steps'] is List ? json['steps'] as List : const []) {
    final text = s is Map ? str(s['text']) : str(s);
    if (text.isEmpty) continue;
    final d = s is Map ? number(s['durationMin']) : null;
    steps.add(RecipeStep(
      number: steps.length + 1,
      text: text,
      durationMin: d == null || d <= 0 ? null : d.round().clamp(1, 600),
    ));
  }
  if (steps.isEmpty) throw const FormatException('La recette proposée n\'a pas d\'étape.');

  final category = str(json['category']);
  final servings = number(json['servings'])?.round() ?? 0;
  final prep = number(json['prepTimeMin'])?.round() ?? 0;
  final kcal = number(json['caloriesPerServing'])?.toDouble() ?? 0;
  final stepsTotal = steps.fold<int>(0, (t, s) => t + (s.durationMin ?? 0));
  return Recipe(
    userId: userId,
    title: title,
    category: chefCategories.contains(category) ? category : 'Plat',
    prepTimeMin: prep > 0 ? prep.clamp(1, 600) : (stepsTotal > 0 ? stepsTotal : null),
    baseServings: servings > 0 && servings <= 30 ? servings : fallbackServings,
    caloriesPerServing: kcal > 0 && kcal < 5000 ? kcal.roundToDouble() : null,
    ingredients: ingredients,
    steps: steps,
  );
}

// ---------------------------------------------------------------------------
// Question au Chef pendant le mode cuisine
// ---------------------------------------------------------------------------

/// Messages pour une question posée à voix haute pendant la cuisine.
List<ChefMessage> buildQuestionMessages({
  required String question,
  required String recipeTitle,
  required List<RecipeIngredient> ingredients,
  RecipeStep? currentStep,
  required List<StockSnapshot> stock,
  required HouseholdProfile profile,
  required DateTime now,
}) {
  final rules = forbiddenRules(profile);
  final usable = stock.where((s) => s.quantity > 0 && !(s.expiryDate?.isBefore(DateTime(now.year, now.month, now.day)) ?? false));
  final context = StringBuffer()
    ..writeln('Recette en cours : $recipeTitle.')
    ..writeln('Ingrédients : ${ingredients.map((i) => i.display).join(', ')}.');
  if (currentStep != null) context.writeln('Étape actuelle (${currentStep.number}) : ${currentStep.text}');
  context.writeln('Stock de la maison : ${usable.map((s) => s.name).join(', ')}.');
  if (rules.isNotEmpty) context.writeln('INTERDIT :\n${rules.map((l) => '- $l').join('\n')}');
  context
    ..writeln()
    ..write('Question : $question');

  return [
    const ChefMessage.system(
      'Tu es « le Chef », l\'assistant de cuisine de l\'application PanierMalin. '
      'L\'utilisateur cuisine les mains occupées : ta réponse sera LUE À VOIX HAUTE. '
      'Réponds en français, en 1 à 3 phrases courtes, sans liste, sans titre, sans markdown, sans emoji. '
      'Réponds DIRECTEMENT à la question posée. '
      'S\'il manque un ingrédient, nomme un remplaçant précis (de préférence présent dans le stock de la maison), '
      'dis pourquoi il convient et comment l\'utiliser à l\'étape actuelle ; si rien ne convient, dis qu\'on peut s\'en passer. '
      'Ne propose JAMAIS un ingrédient interdit. Si la question n\'a rien à voir avec la cuisine, dis-le poliment.',
    ),
    ChefMessage.user(context.toString().trim()),
  ];
}

/// Nettoie une réponse pour la lecture à voix haute (markdown, puces, emojis).
String cleanSpokenAnswer(String text) => text
    .replaceAll(RegExp(r'[*_#`>]+'), '')
    .replaceAll(RegExp(r'^\s*[-•]\s*', multiLine: true), '')
    .replaceAll(RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true), '')
    .replaceAll(RegExp(r'\s*\n\s*'), ' ')
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .trim();

/// Allergènes ou ingrédients interdits cités dans une réponse : on ne fait pas
/// confiance à l'IA, la réponse est vérifiée par les mêmes règles que les recettes.
List<String> forbiddenMentions(String text, HouseholdProfile profile, {DietaryChecker checker = const DietaryChecker()}) =>
    checker.check(Recipe(userId: 0, title: text), profile).reasons;
