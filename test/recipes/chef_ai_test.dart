import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/recipes/data/recipe_repository.dart';
import 'package:panier_malin/features/recipes/data/themealdb_api.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/integration/gateways.dart';
import 'package:panier_malin/features/recipes/logic/chef_photo.dart';
import 'package:panier_malin/features/recipes/logic/chef_prompts.dart';
import 'package:panier_malin/features/recipes/logic/voice_commands.dart';
import 'package:panier_malin/features/recipes/models/meal_plan.dart';
import 'package:panier_malin/features/recipes/models/recipe.dart';
import 'package:panier_malin/features/recipes/services/chef_ai.dart';
import 'package:panier_malin/features/recipes/services/chef_assistant.dart';
import 'package:panier_malin/features/recipes/services/cooking_devices.dart';
import 'package:panier_malin/features/recipes/services/recipe_service.dart';
import 'package:panier_malin/features/recipes/viewmodels/cooking_view_model.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'cooking_view_model_test.dart' show FakeProximity, FakeScreen, FakeSpeaker, FakeSpeech;

/// Réponse JSON d'une recette, telle que le modèle l'écrirait.
String recipeJson({String title = 'Poêlée de poulet aux poivrons', List<String> extra = const []}) => jsonEncode({
      'title': title,
      'category': 'Plat',
      'englishName': 'Chicken Pepper Stir Fry',
      'mainIngredient': 'chicken',
      'prepTimeMin': 30,
      'servings': 3,
      'caloriesPerServing': 900,
      'ingredients': [
        {'name': 'poulet', 'quantity': 450, 'unit': 'g'},
        {'name': 'Poivron', 'quantity': 2, 'unit': 'pièce'},
        {'name': 'Tomate', 'quantity': 3, 'unit': 'pièce'},
        {'name': 'Sel', 'quantity': 0, 'unit': ''},
        for (final e in extra) {'name': e, 'quantity': 50, 'unit': 'g'},
      ],
      'steps': [
        {'text': 'Couper le poulet et les légumes.', 'durationMin': 5},
        {'text': 'Saisir le poulet.', 'durationMin': 10},
        {'text': 'Servir chaud.', 'durationMin': 0},
      ],
    });

/// Découpe un texte en morceaux NDJSON comme le flux d'Ollama.
String ndjson(String content) {
  final chunks = <String>[];
  for (var i = 0; i < content.length; i += 40) {
    final part = content.substring(i, i + 40 > content.length ? content.length : i + 40);
    chunks.add(jsonEncode({'message': {'role': 'assistant', 'content': part}, 'done': false}));
  }
  chunks.add(jsonEncode({'message': {'role': 'assistant', 'content': ''}, 'done': true}));
  return '${chunks.join('\n')}\n';
}

/// Faux moteur d'IA : renvoie les réponses prévues dans l'ordre et garde les messages reçus.
class FakeChefAi implements ChefAi {
  FakeChefAi({this.recipes = const [], this.answers = const []});
  final List<String> recipes;
  final List<String> answers;
  final received = <List<ChefMessage>>[];

  @override
  Future<ChefAiSettings> settings() async => ChefAiSettings();
  @override
  Future<void> saveSettings(ChefAiSettings s) async {}
  @override
  Future<List<String>> availableModels() async => ['qwen2.5:latest'];

  @override
  Future<ChefDraft> suggestRecipe(List<ChefMessage> messages,
      {required int userId, required int fallbackServings, void Function(int chars)? onProgress}) async {
    received.add(messages);
    final json = recipes[received.length - 1];
    onProgress?.call(json.length);
    return parseChefDraft(jsonDecode(json), userId: userId, fallbackServings: fallbackServings);
  }

  @override
  Future<String> chat(List<ChefMessage> messages) async {
    received.add(messages);
    return answers[received.length - 1];
  }
}

/// Faux TheMealDB : « Chicken » trouve des plats au poulet, le reste rien.
Future<http.Response> fakeMealDb(http.Request req) async {
  Map<String, Object?> meal(String id, String name, String img) =>
      {'idMeal': id, 'strMeal': name, 'strMealThumb': img, 'strCategory': 'Chicken'};
  final s = req.url.queryParameters['s']?.toLowerCase();
  final i = req.url.queryParameters['i']?.toLowerCase();
  final meals = (s == 'chicken' || i == 'chicken')
      ? [
          meal('1', 'Chicken Curry', 'https://img/curry.jpg'),
          meal('2', 'Chicken Stir Fry', 'https://img/stirfry.jpg'),
          meal('3', 'Chicken Pie', 'https://img/pie.jpg'),
        ]
      : null;
  return http.Response(jsonEncode({'meals': meals}), 200);
}

void main() {
  sqfliteFfiInit();
  final today = DateTime(2026, 12, 15, 12);

  group('voix : « Chef, … »', () {
    test('question au Chef reconnue, texte d\'origine conservé', () {
      final c = parseVoiceCommand('Chef, je n\'ai plus de poivron, je mets quoi ?');
      expect(c, isA<AskChefCommand>());
      expect((c as AskChefCommand).question, 'je n\'ai plus de poivron, je mets quoi ?');
      expect((parseVoiceCommand('ok chef combien de sel') as AskChefCommand).question, 'combien de sel');
    });

    test('la question passe avant les commandes qu\'elle contient', () {
      expect(parseVoiceCommand('Chef, après la cuisson je fais quoi ?'), isA<AskChefCommand>());
      expect((parseVoiceCommand('Chef ?') as AskChefCommand).question, '');
    });

    test('commandes habituelles inchangées ; « chef » au milieu d\'une phrase ignoré', () {
      expect(parseVoiceCommand('minuteur 5 minutes'), isA<StartTimerCommand>());
      expect(parseVoiceCommand('suivant'), isA<NextStepCommand>());
      expect(parseVoiceCommand('la recette du grand chef'), isNull);
    });
  });

  group('messages et lecture de la réponse', () {
    const profile = HouseholdProfile(allergies: {'arachide'}, diets: {'halal'}, dailyCaloriesPerPerson: 2200, memberCount: 3);

    test('le message contient les produits urgents, les calories visées et les interdits', () {
      final messages = buildRecipeMessages(ChefRecipeRequest(
        priorityProducts: [
          StockSnapshot(name: 'Tomate', quantity: 6, unit: 'pièce', expiryDate: DateTime(2026, 12, 17)),
        ],
        otherProducts: const ['Riz'],
        profile: profile,
        meal: MealType.lunch,
        servings: 3,
        now: today,
        wish: 'rapide',
      ));
      final user = messages.last.content;
      expect(messages.first.role, 'system');
      expect(user, contains('880 kcal')); // 2200 × 40 %
      expect(user, contains('cacahuete'));
      expect(user, contains('porc'));
      expect(user, contains('Envie : rapide'));
      expect(user, contains('Tomate (6 pièce, périme dans 2 j)'));
      expect(user, contains('Riz'));
    });

    test('parseChefRecipe : nettoie et convertit la réponse JSON', () {
      final r = parseChefRecipe(jsonDecode(recipeJson()), userId: 1, fallbackServings: 2);
      expect(r.id, isNull);
      expect(r.title, 'Poêlée de poulet aux poivrons');
      expect(r.baseServings, 3);
      expect(r.ingredients.first.name, 'Poulet'); // majuscule ajoutée
      expect(r.ingredients.last.quantity, isNull); // sel « à volonté »
      expect(r.ingredients.last.unit, isNull);
      expect(r.steps.last.durationMin, isNull);
      expect(() => parseChefRecipe({'title': 'Vide'}, userId: 1, fallbackServings: 2), throwsFormatException);
      expect(() => parseChefRecipe('pas du JSON', userId: 1, fallbackServings: 2), throwsFormatException);
    });

    test('pickIllustration : le plat avec le plus de mots en commun', () {
      const meals = [
        MealSummary(id: '1', name: 'Chicken Curry', thumbnail: 'a.jpg'),
        MealSummary(id: '2', name: 'Vegetable Omelette', thumbnail: 'b.jpg'),
        MealSummary(id: '3', name: 'Eggs Benedict'),
      ];
      expect(pickIllustration('Tomato Omelettes', meals)?.id, '2'); // pluriel ignoré
      expect(pickIllustration('Lentil Soup', meals, requireMatch: true), isNull);
      expect(pickIllustration('Eggs Benedict', meals)?.id, isNot('3')); // sans photo : ignoré
      // Le type de plat (dernier mot) l'emporte sur l'ingrédient.
      const omelettes = [
        MealSummary(id: '4', name: 'Chicken and Potato Roti', thumbnail: 'c.jpg'),
        MealSummary(id: '5', name: 'Spanish Frittata', thumbnail: 'd.jpg'),
      ];
      expect(pickIllustration('Chicken and Vegetable Frittata', omelettes)?.id, '5');
      // À égalité, le plat qui contient l'ingrédient principal gagne.
      const stews = [
        MealSummary(id: '6', name: 'Tahini Lentils', thumbnail: 'e.jpg'),
        MealSummary(id: '7', name: 'Chicken Couscous', thumbnail: 'f.jpg'),
      ];
      expect(pickIllustration('Vegetable Chickpea Stew', stews, ingredient: 'chicken')?.id, '7');
      expect(photoQueries('Chicken and Vegetable Frittatas'),
          ['Chicken and Vegetable Frittatas', 'vegetable frittata', 'frittata', 'chicken']);
    });

    test('cleanSpokenAnswer retire le markdown pour la lecture à voix haute', () {
      expect(cleanSpokenAnswer('**Remplacez** par :\n- de la *courgette* 🥒'), 'Remplacez par : de la courgette');
    });
  });

  group('OllamaChefAi (Ollama simulé)', () {
    late Database db;
    late ChefAiSettingsStore store;

    setUp(() async {
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      store = ChefAiSettingsStore(RecipeRepository(db));
      await store.save(ChefAiSettings(baseUrl: 'http://10.0.2.2:11434', model: 'qwen2.5'));
    });
    tearDown(() => db.close());

    test('recette en flux NDJSON, format JSON imposé, progression', () async {
      late Map<String, dynamic> sent;
      final ai = OllamaChefAi(store, client: MockClient((req) async {
        expect(req.url.toString(), 'http://10.0.2.2:11434/api/chat');
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response.bytes(utf8.encode(ndjson(recipeJson())), 200);
      }));
      final progress = <int>[];
      final d = await ai.suggestRecipe(
        [const ChefMessage.user('Une recette')],
        userId: 1,
        fallbackServings: 2,
        onProgress: progress.add,
      );
      expect(d.recipe.title, 'Poêlée de poulet aux poivrons');
      expect(d.englishName, 'Chicken Pepper Stir Fry');
      expect(d.mainIngredient, 'chicken');
      expect(sent['model'], 'qwen2.5');
      expect(sent['stream'], isTrue);
      expect(sent['format'], isA<Map<String, dynamic>>());
      expect(progress.length, greaterThan(3));
    });

    test('réglages enregistrés, Chef désactivé, modèle absent, serveur injoignable', () async {
      expect((await store.load()).baseUrl, 'http://10.0.2.2:11434');

      await store.save(ChefAiSettings(enabled: false));
      final off = OllamaChefAi(store, client: MockClient((_) async => http.Response('', 200)));
      await expectLater(off.chat([const ChefMessage.user('?')]), throwsA(isA<ChefAiException>()));

      await store.save(ChefAiSettings(baseUrl: 'http://pc:11434', model: 'llama9'));
      final missing = OllamaChefAi(store,
          client: MockClient((_) async => http.Response('{"error":"model \'llama9\' not found"}', 404)));
      await expectLater(
        missing.chat([const ChefMessage.user('?')]),
        throwsA(predicate((e) => e is ChefAiException && e.message.contains('ollama pull llama9'))),
      );

      final down = OllamaChefAi(store, client: MockClient((_) async => throw http.ClientException('refused')));
      await expectLater(
        down.availableModels(),
        throwsA(predicate((e) => e is ChefAiException && e.message.contains('Impossible de joindre Ollama'))),
      );
    });
  });

  group('ChefAssistant : l\'IA propose, les règles vérifient', () {
    late Database db;
    late RecipeService service;

    setUp(() async {
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      service = RecipeService(
        repository: RecipeRepository(db),
        api: TheMealDbApi(client: MockClient(fakeMealDb), cache: ApiCache(db)),
        stock: DemoStockGateway(today: today),
        household: DemoHouseholdGateway(),
        shopping: DemoShoppingGateway(),
        clock: () => today,
      );
    });
    tearDown(() => db.close());

    test('les produits qui périment bientôt sont proposés en priorité', () async {
      final k = await ChefAssistant(service: service, ai: FakeChefAi()).kitchen();
      expect(k.expiring.map((s) => s.name), containsAll(['Poivron', 'Tomate', 'Poulet', 'Lait']));
      expect(k.expiring.map((s) => s.name), isNot(contains('Riz')));
      expect(k.stock.first.name, 'Poivron'); // périme le plus tôt
    });

    test('recette avec arachide refusée, redemandée, puis acceptée et recalculée', () async {
      final ai = FakeChefAi(recipes: [
        recipeJson(title: 'Poulet sauce cacahuète', extra: ['Beurre de cacahuète']),
        recipeJson(),
      ]);
      final chef = ChefAssistant(service: service, ai: ai);
      final k = await chef.kitchen();
      final s = await chef.suggest(priority: k.expiring, meal: MealType.lunch, servings: 3);

      expect(s.attempts, 2);
      expect(s.verdict.allowed, isTrue);
      expect(s.recipe.title, 'Poêlée de poulet aux poivrons');
      // La 2ᵉ demande explique le refus au modèle.
      expect(ai.received[1].last.content, contains('REFUSÉE'));
      expect(ai.received[1].last.content, contains('arachide'));
      // Calories : l'IA annonçait 900, l'application recalcule.
      expect(s.aiCalories, 900);
      expect(s.caloriesEstimated, isTrue);
      expect(s.recipe.caloriesPerServing, isNot(900));
      expect(s.gaspi.expiringSoon, greaterThan(0));
      // Photo d'illustration : le plat TheMealDB le plus ressemblant.
      expect(s.photoOf, 'Chicken Stir Fry');
      expect(s.recipe.photo, 'https://img/stirfry.jpg');
    });

    test('photo : repli sur l\'ingrédient principal, rien si hors ligne', () async {
      final chef = ChefAssistant(service: service, ai: FakeChefAi());
      final r = Recipe(userId: 1, title: 'Plat');
      // Aucun résultat par le nom -> plats au poulet, le plus ressemblant.
      final p = await chef.findPhoto(ChefDraft(r, englishName: 'Zzz Chicken Curry', mainIngredient: 'chicken'));
      expect(p?.name, 'Chicken Curry');

      final offline = RecipeService(
        repository: RecipeRepository(db),
        api: TheMealDbApi(client: MockClient((_) async => throw http.ClientException('hors ligne')), cache: ApiCache(db)),
        stock: DemoStockGateway(today: today),
        household: DemoHouseholdGateway(),
        shopping: DemoShoppingGateway(),
        clock: () => today,
      );
      final none = await ChefAssistant(service: offline, ai: FakeChefAi())
          .findPhoto(ChefDraft(r, englishName: 'Unknown Dish', mainIngredient: 'beef'));
      expect(none, isNull);
    });

    test('toujours refusée après 2 essais : on ne propose pas de l\'enregistrer', () async {
      final bad = recipeJson(title: 'Satay', extra: ['Cacahuète']);
      final s = await ChefAssistant(service: service, ai: FakeChefAi(recipes: [bad, bad]))
          .suggest(priority: const [], meal: MealType.dinner, servings: 2);
      expect(s.attempts, 2);
      expect(s.verdict.allowed, isFalse);
    });

    test('question en cuisine : contexte envoyé, interdit cité signalé', () async {
      final ai = FakeChefAi(answers: ['Ajoutez un peu de beurre de cacahuète.']);
      final a = await ChefAssistant(service: service, ai: ai).ask(
        question: 'Comment épaissir la sauce ?',
        recipeTitle: 'Chakchouka',
        ingredients: const [RecipeIngredient(name: 'Tomate', quantity: 4, unit: 'pièce')],
        currentStep: const RecipeStep(number: 2, text: 'Ajouter les tomates'),
      );
      final sent = ai.received.single.last.content;
      expect(sent, contains('Chakchouka'));
      expect(sent, contains('Étape actuelle (2)'));
      expect(sent, contains('Stock de la maison'));
      expect(a.warnings.single, contains('arachide'));
    });
  });

  test('mode cuisine : « Chef, … » interroge l\'IA et lit la réponse', () {
    fakeAsync((fa) {
      final speaker = FakeSpeaker();
      final asked = <(String, int?)>[];
      final vm = CookingViewModel(
        title: 'Chakchouka',
        steps: const [RecipeStep(number: 1, text: 'Couper'), RecipeStep(number: 2, text: 'Cuire')],
        ingredients: const [],
        devices: CookingDevices(proximity: FakeProximity(), speech: FakeSpeech(), speaker: speaker, screen: FakeScreen()),
        settingsStore: null,
        askChef: (q, step) async {
          asked.add((q, step?.number));
          return const ChefAnswer('Mettez de la courgette.', []);
        },
        clock: () => fa.getClock(today).now(),
      );
      vm.start();
      fa.flushMicrotasks();

      vm.handleSpoken('Chef, je n\'ai plus de poivron');
      expect(vm.chefThinking, isTrue);
      fa.flushMicrotasks();
      expect(asked.single, ('je n\'ai plus de poivron', 1));
      expect(vm.chefAnswer!.text, 'Mettez de la courgette.');
      expect(speaker.said.last, 'Mettez de la courgette.');
      expect(vm.index, 0); // une question ne change pas d'étape

      vm.dispose();
      fa.flushTimers();
    });
  });
}

