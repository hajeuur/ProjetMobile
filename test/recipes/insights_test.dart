import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/core/integration/user_data.dart';
import 'package:panier_malin/features/recipes/data/demo_recipes.dart';
import 'package:panier_malin/features/recipes/data/recipe_repository.dart';
import 'package:panier_malin/features/recipes/data/themealdb_api.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/integration/gateways.dart';
import 'package:panier_malin/features/recipes/logic/recipe_insights.dart';
import 'package:panier_malin/features/recipes/models/meal_plan.dart';
import 'package:panier_malin/features/recipes/models/recipe.dart';
import 'package:panier_malin/features/recipes/services/recipe_report.dart';
import 'package:panier_malin/features/recipes/services/recipe_service.dart';
import 'package:panier_malin/features/recipes/viewmodels/recipe_stats_view_model.dart';
import 'package:panier_malin/features/shopping/integration/demo_gateways.dart' as shop;
import 'package:panier_malin/features/shopping/integration/users_bridge.dart';
import 'package:panier_malin/features/shopping/services/shopping_devices.dart';
import 'package:panier_malin/features/shopping/shopping_module.dart';
import 'package:panier_malin/features/users/services/user_session.dart';
import 'package:panier_malin/features/users/models/user.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const profile = HouseholdProfile(allergies: {'arachide'}, diets: {'halal'}, dailyCaloriesPerPerson: 2000, memberCount: 3);

Recipe recipe(int id, String title, double kcal, {String category = 'Plat', List<RecipeIngredient> ingredients = const []}) =>
    Recipe(id: id, userId: 1, title: title, category: category, caloriesPerServing: kcal, ingredients: ingredients);

MealPlan cooked(DateTime d, MealType meal, Recipe r, {int saved = 0}) => MealPlan(
      date: d,
      meal: meal,
      recipeId: r.id!,
      servings: 2,
      status: MealStatus.cooked,
      savedProducts: saved,
      recipe: r,
    );

void main() {
  sqfliteFfiInit();
  final now = DateTime(2026, 12, 17, 12);
  final soup = recipe(1, 'Soupe', 300, category: 'Soupe');
  final dish = recipe(2, 'Couscous', 800);
  final breakfast = recipe(3, 'Omelette', 500, category: 'Breakfast');

  group('statistiques du mois', () {
    test('repas, calories, produits sauvés, catégories, top', () {
      final plans = [
        cooked(DateTime(2026, 12, 1), MealType.lunch, dish, saved: 2),
        cooked(DateTime(2026, 12, 2), MealType.lunch, dish),
        cooked(DateTime(2026, 12, 2), MealType.dinner, soup, saved: 1),
        cooked(DateTime(2026, 12, 3), MealType.breakfast, breakfast),
        MealPlan(date: DateTime(2026, 12, 20), meal: MealType.dinner, recipeId: 1, servings: 2, recipe: soup),
        cooked(DateTime(2026, 11, 30), MealType.lunch, soup), // autre mois
      ];
      final s = monthStats(plans, DateTime(2026, 12), 2000);
      expect(s.cooked, 4);
      expect(s.planned, 1);
      expect(s.averageKcal, (800 + 800 + 300 + 500) / 4);
      expect(s.savedProducts, 3);
      expect(s.distinctRecipes, 3);
      expect(s.categories, {'Plat': 2, 'Soupe': 1, 'Petit-déjeuner': 1});
      expect(s.top.first, ('Couscous', 2));

      final months = monthlyCooking(plans, DateTime(2026, 12));
      expect(months.length, 6);
      expect(months.last.meals, 4);
      expect(months[4].meals, 1); // novembre
    });

    test('équilibre calorique : chaque repas comparé à sa cible', () {
      // Déjeuner : cible 2000 × 40 % = 800 → 100 % ; dîner : 700 → 300/700 = 43 %.
      expect(CalorieBalance.of([cooked(now, MealType.lunch, dish)], 2000).ratio, 1.0);
      expect(CalorieBalance.of([cooked(now, MealType.lunch, dish)], 2000).level, BalanceLevel.ok);
      final light = CalorieBalance.of([cooked(now, MealType.dinner, soup)], 2000);
      expect(light.ratio!, closeTo(300 / 700, 1e-9));
      expect(light.level, BalanceLevel.low);
      expect(CalorieBalance.of([cooked(now, MealType.breakfast, dish)], 2000).level, BalanceLevel.high); // 800/500
      expect(CalorieBalance.of(const [], 2000).level, BalanceLevel.none);
    });
  });

  group('badges', () {
    test('série de jours, produits sauvés, variété, planification', () {
      final plans = [
        for (var d = 1; d <= 7; d++) cooked(DateTime(2026, 12, d), MealType.lunch, d.isEven ? dish : soup, saved: 2),
        cooked(DateTime(2026, 12, 10), MealType.lunch, dish),
      ];
      expect(longestCookingStreak(plans), 7);
      final badges = {for (final b in recipeBadges(allPlans: plans, recipes: [soup, dish], dailyTarget: 2000)) b.id: b};
      expect(badges['first']!.unlocked, isTrue);
      expect(badges['streak']!.unlocked, isTrue);
      expect(badges['antigaspi']!.progress, 14);
      expect(badges['antigaspi']!.unlocked, isTrue);
      expect(badges['variety']!.progress, 2);
      expect(badges['variety']!.unlocked, isFalse);
      expect(badges['balance']!.progress, 4); // les 4 couscous du déjeuner (100 %)
      expect(badges['explorer']!.progress, 0);
      expect(badges['planner']!.progress, 6); // semaine du 30 nov. au 6 déc. : 6 repas ; du 7 au 13 : 2
    });
  });

  group('conseil du jour', () {
    final tomato = StockSnapshot(name: 'Tomate', quantity: 4, unit: 'pièce', expiryDate: DateTime(2026, 12, 18));
    final chakchouka = recipe(4, 'Chakchouka', 320, ingredients: const [RecipeIngredient(name: 'Tomate', quantity: 4)]);
    final peanut = recipe(5, 'Poulet cacahuète', 600, ingredients: const [
      RecipeIngredient(name: 'Tomate', quantity: 2),
      RecipeIngredient(name: 'Beurre de cacahuète', quantity: 80),
    ]);

    test('1. produit qui périme demain → recette compatible qui l\'utilise', () {
      final a = dailyAdvice(now: now, recipes: [peanut, chakchouka], stock: [tomato], profile: profile, allPlans: const []);
      expect(a.title, 'Anti-gaspi');
      expect(a.tone, AdviceTone.alert);
      expect(a.recipe!.title, 'Chakchouka'); // jamais la recette interdite (arachide)
      expect(a.message, contains('Tomate'));
    });

    test('3. repas trop légers → une recette plus nourrissante', () {
      final plans = [for (var d = 1; d <= 6; d++) cooked(DateTime(2026, 12, d), MealType.dinner, soup)];
      final a = dailyAdvice(now: now, recipes: [soup, dish], stock: const [], profile: profile, allPlans: plans);
      expect(a.title, 'Équilibre');
      expect(a.recipe!.title, 'Couscous');
    });

    test('4. rien de prévu aujourd\'hui, 6. sinon encouragements', () {
      final balanced = [for (var d = 10; d <= 15; d++) cooked(DateTime(2026, 12, d), MealType.lunch, dish)];
      final a = dailyAdvice(now: now, recipes: [dish], stock: const [], profile: profile, allPlans: balanced);
      expect(a.title, 'Planning');
      final b = dailyAdvice(
        now: now,
        recipes: [dish],
        stock: const [],
        profile: profile,
        allPlans: [...balanced, cooked(now, MealType.lunch, dish)],
      );
      expect(b.title, 'Bravo');
    });
  });

  group('base de données et intégration', () {
    late Database db;
    setUp(() async => db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
    tearDown(() async {
      await db.close();
      await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    });

    RecipeService recipes({DemoStockGateway? stock}) => RecipeService(
          repository: RecipeRepository(db),
          api: TheMealDbApi(cache: ApiCache(db)),
          stock: stock ?? DemoStockGateway(today: now),
          household: DemoHouseholdGateway(),
          shopping: DemoShoppingGateway(),
          clock: () => now,
        );

    test('marquer cuisiné enregistre les produits sauvés du gaspillage', () async {
      final service = recipes();
      await seedDemoRecipesIfEmpty(service.repository, 1);
      final chakchouka = (await service.recipes()).firstWhere((r) => r.title == 'Chakchouka');
      final id = await service.planMeal(recipeId: chakchouka.id!, date: now, meal: MealType.dinner, servings: 3);
      await service.markCooked(id);
      // Tomates (2 j) et poivrons (1 j) du stock de démo périment bientôt.
      expect((await service.repository.getMealPlan(id))!.savedProducts, 2);
    });

    test('données de démo par compte, et Courses suit l\'utilisateur connecté', () async {
      final service = recipes();
      final session = UserSession();
      final shopping = ShoppingModule.createService(
        db: db,
        users: SessionUserGateway(session),
        products: shop.DemoProductGateway(),
        stores: shop.DemoStoreGateway(),
        vibrator: SilentVibrator(),
        tokens: MemoryTokenStore(),
      );
      await seedDemoDataFor(recipes: service, shopping: shopping, userId: 1, now: now);
      await seedDemoDataFor(recipes: service, shopping: shopping, userId: 7, now: now);
      expect((await service.repository.listRecipes(7)).length, demoRecipes(7).length);
      expect((await service.repository.listRecipes(1)).length, demoRecipes(1).length);

      // Utilisateur 7 connecté : Courses ne voit que ses listes.
      session.setUser(AppUser(id: 7, email: 'a@b.tn', name: 'Sami', passwordHash: 'x', createdAt: now));
      expect(shopping.userId, 7);
      final lists7 = await shopping.lists();
      expect(lists7, isNotEmpty);
      expect(lists7.every((l) => l.userId == 7), isTrue);

      // Deuxième passage : rien n'est dupliqué.
      await seedDemoDataFor(recipes: service, shopping: shopping, userId: 7, now: now);
      expect((await service.repository.listRecipes(7)).length, demoRecipes(7).length);
    });

    test('statistiques : view model complet sur les données de démo', () async {
      await initializeDateFormatting('fr_FR');
      final service = recipes();
      await seedDemoRecipesIfEmpty(service.repository, 1);
      await seedDemoMealHistory(service.repository, 1, now);
      final vm = RecipeStatsViewModel(service);
      await vm.load();
      expect(vm.error, isNull);
      expect(vm.stats!.cooked, greaterThan(0));
      expect(vm.monthly.length, 6);
      expect(vm.badges.length, 7);
      expect(vm.advice, isNotNull);
      await vm.goToMonth(-1);
      expect(vm.month, DateTime(2026, 11));
    });
  });

  group('migrations de la base fusionnée', () {
    Future<String> oldDb(int version, Future<void> Function(Database) create) async {
      final dir = await Directory.systemTemp.createTemp('pm_v');
      final path = '${dir.path}/old.db';
      final db = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(version: version, onCreate: (db, _) => create(db)));
      await db.close();
      return path;
    }

    Future<Set<String>> tables(Database db) async =>
        {for (final r in await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'")) r['name'] as String};

    test('base de la branche Recettes (v1) : tables Utilisateurs et Courses créées, colonne ajoutée', () async {
      final path = await oldDb(1, (db) => db.execute(
          'CREATE TABLE meal_plans (id INTEGER PRIMARY KEY, date TEXT, meal TEXT, recipe_id INTEGER, servings INTEGER, status TEXT, cooked_at TEXT)').then(
          (_) => db.execute('CREATE TABLE recipes (id INTEGER PRIMARY KEY, user_id INTEGER, title TEXT)')));
      final db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await tables(db), containsAll(['users', 'household_members', 'shopping_lists', 'receipts', 'budgets']));
      final cols = await db.rawQuery('PRAGMA table_info(meal_plans)');
      expect(cols.any((c) => c['name'] == 'saved_products'), isTrue);
      await db.close();
    });

    test('base de la branche Utilisateurs (v6) : tables Courses créées', () async {
      final path = await oldDb(6, (db) async {
        await db.execute('CREATE TABLE recipes (id INTEGER PRIMARY KEY, user_id INTEGER, title TEXT)');
        await db.execute(
            'CREATE TABLE meal_plans (id INTEGER PRIMARY KEY, date TEXT, meal TEXT, recipe_id INTEGER, servings INTEGER, status TEXT, cooked_at TEXT)');
        await db.execute('CREATE TABLE users (id INTEGER PRIMARY KEY, email TEXT)');
      });
      final db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
      expect(await tables(db), containsAll(['shopping_lists', 'shopping_items', 'receipts', 'budgets']));
      expect(await db.getVersion(), AppDatabase.version);
      await db.close();
    });
  });

  test('rapport PDF du mois', () async {
    await initializeDateFormatting('fr_FR');
    pw.Font font(String f) => pw.Font.ttf(ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()));
    final plans = [cooked(DateTime(2026, 12, 2), MealType.lunch, dish, saved: 1)];
    final content = RecipeReportContent(
      month: DateTime(2026, 12),
      stats: monthStats(plans, DateTime(2026, 12), 2000),
      monthly: monthlyCooking(plans, DateTime(2026, 12)),
      badges: recipeBadges(allPlans: plans, recipes: [dish], dailyTarget: 2000),
      advice: const RecipeAdvice(title: 'Bravo', message: 'Continuez !'),
      household: profile,
      generatedAt: now,
    );
    final bytes = await RecipeReportBuilder(RecipeReportFonts(font('Roboto-Regular.ttf'), font('Roboto-Bold.ttf'))).build(content);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, greaterThan(2000));
    expect(content.fileName, 'PanierMalin_repas_2026_12.pdf');
    expect(content.monthLabel, 'Décembre 2026');
  });
}
