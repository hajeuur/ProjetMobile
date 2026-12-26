import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/core/integration/user_data.dart';
import 'package:panier_malin/features/magasin/magasin_module.dart';
import 'package:panier_malin/features/magasin/models/store.dart';
import 'package:panier_malin/features/magasin/ports/bridges/products_bridge.dart';
import 'package:panier_malin/features/magasin/ports/bridges/shopping_bridge.dart';
import 'package:panier_malin/features/magasin/screens/store_list_screen.dart';
import 'package:panier_malin/features/magasin/services/store_service.dart';
import 'package:panier_malin/features/magasin/view_models/store_list_view_model.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/recipes_module.dart';
import 'package:panier_malin/features/recipes/services/recipe_service.dart';
import 'package:panier_malin/features/shopping/integration/demo_gateways.dart' as shop;
import 'package:panier_malin/features/shopping/integration/gateways.dart';
import 'package:panier_malin/features/shopping/integration/stores_bridge.dart';
import 'package:panier_malin/features/shopping/models/receipt.dart';
import 'package:panier_malin/features/shopping/models/shopping_list.dart';
import 'package:panier_malin/features/shopping/services/shopping_devices.dart';
import 'package:panier_malin/features/shopping/services/shopping_service.dart';
import 'package:panier_malin/features/shopping/shopping_module.dart';
import 'package:panier_malin/main.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/dashboard.dart';

class _NoShakes implements ShakeSource {
  @override
  Stream<void> shakes() => const Stream<void>.empty();
}

class _Session implements UserGateway {
  @override
  int currentUserId = 1;
}

/// Gestions 3, 4 et 5 branchées comme dans `main.dart`.
class _App {
  _App(this.db) {
    final reader = ShoppingServiceListReader(() => shopping);
    magasins = MagasinModule.createService(
      db: db,
      productReader: DemoCatalogProductReader(),
      shoppingListReader: reader,
    );
    shopping = ShoppingModule.createService(
      db: db,
      users: session,
      products: shop.DemoProductGateway(),
      stores: MagasinStoreGateway(magasins, () => session.currentUserId),
      vibrator: SilentVibrator(),
      tokens: MemoryTokenStore(),
    );
    recipes = RecipesModule.createService(
      db: db,
      stock: DemoStockGateway(),
      household: DemoHouseholdGateway(),
      shopping: DemoShoppingGateway(),
    );
  }

  final Database db;
  final session = _Session();
  late final StoreService magasins;
  late final ShoppingService shopping;
  late final RecipeService recipes;

  Future<void> seed(int userId) => seedDemoDataFor(
        recipes: recipes,
        shopping: shopping,
        magasins: magasins,
        userId: userId,
        now: DateTime.now(),
      );

  Future<Store> store(int userId, String name) => magasins.createStore(Store(
        userId: userId,
        name: name,
        type: StoreType.grocery,
        latitude: 36.8,
        longitude: 10.1,
        createdAt: '2026-12-01T10:00:00.000',
      ));
}

void main() {
  sqfliteFfiInit();
  late _App app;

  setUp(() async {
    await initializeDateFormatting('fr_FR');
    SharedPreferences.setMockInitialValues({});
    app = _App(await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath));
  });
  tearDown(() => app.db.close());

  test('base version 7 (sans Magasins) : tables ajoutées, données conservées', () async {
    final dir = await Directory.systemTemp.createTemp('panier_malin_v7');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 'v7.db');
    var db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    for (final t in ['store_prices', 'store_aisles', 'stores']) {
      await db.execute('DROP TABLE $t');
    }
    await db.insert('shopping_lists', ShoppingList(userId: 1, name: 'Ma liste', createdAt: DateTime(2026, 12)).toMap());
    await db.setVersion(7);
    await db.close();

    db = await AppDatabase.open(factory: databaseFactoryFfi, path: path);
    expect(await db.getVersion(), 8);
    expect((await db.query('shopping_lists')).single['name'], 'Ma liste');
    expect(await db.query('stores', columns: ['visit_count']), isEmpty);
    await db.close();
  });

  test('Magasins lit la vraie liste : unités, article sans produit, autre compte', () async {
    final repo = app.shopping.repository;
    final listId = await repo.insertList(ShoppingList(userId: 1, name: 'L', createdAt: DateTime.now()));
    Future<void> add(String label, double? q, String? unit, int? product, {bool checked = false}) => repo.insertItem(
        ShoppingItem(listId: listId, label: label, quantity: q, unit: unit, productId: product, checked: checked));
    await add('Lait', 3, null, 1);
    await add('Tomates', 500, 'g', 7);
    await add('Éponge', null, null, null);
    await add('Pain', 1, null, 2, checked: true);

    final items = await app.magasins.getActiveShoppingList(1);
    expect(items.map((i) => (i.label, i.quantity)), [('Lait', 3.0), ('Tomates', 1.0), ('Éponge', 1.0)]);
    expect(items.last.productId, isNegative);
    expect(await app.magasins.getUncheckedShoppingItemCount(1), 3);
    expect(await app.magasins.getActiveShoppingList(2), isEmpty);
    expect(await app.magasins.getUncheckedShoppingItemCount(2), 0);
  });

  test('ticket validé : les prix payés arrivent dans le magasin et le comparateur', () async {
    final s = await app.store(1, 'Épicerie du coin');
    final draft = ReceiptDraft(date: DateTime.now(), storeId: s.id, storeName: s.name)
      ..lines.addAll([
        const ReceiptLine(label: 'LAIT DEMI ECR 1L', quantity: 2, price: 3.0, productId: 1),
        const ReceiptLine(label: 'ZZQX 999', quantity: 1, price: 5.0),
      ]);
    final report = await app.shopping.saveDraft(draft);
    expect(report.warnings, isEmpty);
    final prices = await app.magasins.getStorePrices(s.id!);
    expect(prices.map((x) => (x.productId, x.price)), [(1, 1.5)]);

    final listId =
        await app.shopping.repository.insertList(ShoppingList(userId: 1, name: 'L', createdAt: DateTime.now()));
    await app.shopping.repository.insertItem(ShoppingItem(listId: listId, label: 'Lait', quantity: 4, productId: 1));
    final ranked = await app.magasins.rankStoresForBasket(1);
    expect(ranked.single.itemsCost, closeTo(6.0, 0.001));
  });

  test('prix refusés pour le magasin d\'un autre compte', () async {
    final other = await app.store(2, 'Chez un autre');
    await MagasinStoreGateway(app.magasins, () => 1)
        .recordPaidPrices(other.id!, DateTime.now(), const [PaidPrice(label: 'Lait', productId: 1, unitPrice: 1)]);
    expect(await app.magasins.getStorePrices(other.id!), isEmpty);
  });

  test('données de démo : chaque compte a ses magasins, listes et tickets reliés', () async {
    await app.seed(1);
    await app.seed(7);
    for (final user in [1, 7]) {
      app.session.currentUserId = user;
      final own = {for (final s in await app.shopping.storeList()) s.id: s.name};
      expect(own, hasLength(4));
      final list = (await app.shopping.repository.lists(user)).first;
      expect(own[list.storeId], 'Carrefour La Marsa');
      for (final r in await app.shopping.receipts()) {
        expect(own[r.storeId], r.storeName);
      }
      final ranked = await app.magasins.rankStoresForBasket(user);
      expect(ranked.first.itemsCost, greaterThan(0));
      expect(ranked.expand((r) => r.pricedItems).map((i) => i.item.label), contains('Harissa'));
    }
    app.session.currentUserId = 1;
    final one = (await app.shopping.storeList()).map((s) => s.id).toSet();
    app.session.currentUserId = 7;
    expect((await app.shopping.storeList()).map((s) => s.id).toSet().intersection(one), isEmpty);
  });

  test('noms de rayons alignés sur les catégories de Courses', () {
    expect(MagasinStoreGateway.aisleName('Fruits & Légumes'), 'Fruits et légumes');
    expect(MagasinStoreGateway.aisleName('Rayon bio'), 'Rayon bio');
  });

  test('la liste des magasins suit le changement de compte', () async {
    await app.store(1, 'A');
    await app.store(2, 'B');
    final vm = StoreListViewModel(storeService: app.magasins, currentUserId: () => app.session.currentUserId);
    await vm.loadStores();
    expect(vm.stores.single.name, 'A');
    app.session.currentUserId = 2;
    await vm.loadStores();
    expect(vm.stores.single.name, 'B');
  });

  testWidgets('tableau de bord → Magasins, avec le thème de l\'application', (tester) async {
    await tester.runAsync(() => app.seed(1));
    await tester.runAsync(() => tester.pumpWidget(PanierMalinApp(
          service: app.recipes,
          shopping: app.shopping,
          magasins: app.magasins,
          currentUserId: () => app.session.currentUserId,
          shakeSource: _NoShakes(),
        )));
    await tester.runAsync(() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    final primary = Theme.of(tester.element(dashboard)).colorScheme.primary;
    await openGestion(tester, 'Magasins');
    expect(find.byType(StoreListScreen), findsOneWidget);
    expect(find.text('Aziza Ennasr'), findsOneWidget);
    expect(Theme.of(tester.element(find.byType(StoreListScreen))).colorScheme.primary, primary);
    expect(tester.takeException(), isNull);
  });
}
