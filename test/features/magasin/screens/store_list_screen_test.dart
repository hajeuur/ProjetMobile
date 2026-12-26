import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/magasin/data/repositories/price_repository.dart';
import 'package:panier_malin/features/magasin/data/repositories/store_repository.dart';
import 'package:panier_malin/features/magasin/data/store_schema.dart';
import 'package:panier_malin/features/magasin/l10n/magasin_strings.dart';
import 'package:panier_malin/features/magasin/models/store.dart';
import 'package:panier_malin/features/magasin/models/store_price.dart';
import 'package:panier_malin/features/magasin/ports/stubs/stub_product_reader.dart';
import 'package:panier_malin/features/magasin/ports/stubs/stub_shopping_list_reader.dart';
import 'package:panier_malin/features/magasin/screens/store_list_screen.dart';
import 'package:panier_malin/features/magasin/services/store_service.dart';
import 'package:panier_malin/features/magasin/utils/basket_ranker.dart';
import 'package:panier_malin/features/magasin/view_models/store_list_view_model.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late StoreService service;
  late StoreListViewModel viewModel;

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
      onCreate: (d, _) => StoreSchema.create(d),
    );
    service = StoreService(
      storeRepository: StoreRepository(db),
      priceRepository: PriceRepository(db),
      productReader: StubProductReader(),
      shoppingListReader: StubShoppingListReader(),
    );
    viewModel = StoreListViewModel(storeService: service, userId: 1);
  });

  tearDown(() async {
    await db.close();
  });

  Widget buildTestApp() {
    return MultiProvider(
      providers: [
        Provider<StoreService>.value(value: service),
        ChangeNotifierProvider<StoreListViewModel>.value(value: viewModel),
      ],
      child: const MaterialApp(home: StoreListScreen(autoLoad: false)),
    );
  }

  testWidgets('shows empty state when user has no stores', (tester) async {
    await tester.runAsync(() => viewModel.loadStores());
    await tester.pumpWidget(buildTestApp());
    await tester.pump();

    expect(find.text(MagasinStrings.storesEmptyTitle), findsOneWidget);
    expect(find.text(MagasinStrings.addStoreTooltip), findsOneWidget);
  });

  testWidgets('displays stores and filters by search query', (tester) async {
    await tester.runAsync(() async {
      await service.createStore(
        const Store(
          userId: 1,
          name: 'Carrefour La Marsa',
          type: StoreType.supermarket,
          latitude: 36.878,
          longitude: 10.324,
          address: 'Avenue Habib Bourguiba',
          createdAt: '2026-11-25T10:00:00.000',
        ),
      );
      await service.createStore(
        const Store(
          userId: 1,
          name: 'Épicerie Ali',
          type: StoreType.grocery,
          latitude: 36.806,
          longitude: 10.181,
          createdAt: '2026-11-25T10:05:00.000',
        ),
      );
      await viewModel.loadStores();
    });

    await tester.pumpWidget(buildTestApp());
    await tester.pump();

    expect(find.text('Carrefour La Marsa'), findsOneWidget);
    expect(find.text('Épicerie Ali'), findsOneWidget);

    await tester.runAsync(() => viewModel.setQuery('Carrefour'));
    await tester.pump();

    expect(find.text('Carrefour La Marsa'), findsOneWidget);
    expect(find.text('Épicerie Ali'), findsNothing);
  });

  testWidgets('asks confirmation before deleting a store', (tester) async {
    await tester.runAsync(() async {
      await service.createStore(
        const Store(
          userId: 1,
          name: 'Monoprix Menzah',
          type: StoreType.supermarket,
          latitude: 36.845,
          longitude: 10.178,
          createdAt: '2026-11-25T10:00:00.000',
        ),
      );
      await viewModel.loadStores();
    });

    await tester.pumpWidget(buildTestApp());
    await tester.pump();

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();

    expect(find.text(MagasinStrings.deleteStoreTitle), findsOneWidget);

    await tester.tap(find.text(MagasinStrings.delete));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Monoprix Menzah'), findsNothing);
    expect(find.text(MagasinStrings.storesEmptyTitle), findsOneWidget);
  });

  testWidgets('sorts stores by distance and average basket', (tester) async {
    await tester.runAsync(() async {
      final near = await service.createStore(
        const Store(
          userId: 1,
          name: 'Zara Market',
          type: StoreType.market,
          latitude: 36.8065,
          longitude: 10.1815,
          createdAt: '2026-11-25T10:00:00.000',
        ),
      );
      final far = await service.createStore(
        const Store(
          userId: 1,
          name: 'Alpha Super',
          type: StoreType.supermarket,
          latitude: 36.9000,
          longitude: 10.3000,
          createdAt: '2026-11-25T10:05:00.000',
        ),
      );
      await service.recordPrice(
        StorePrice(
          storeId: far.id!,
          productId: 1,
          price: 1.500,
          recordedAt: '2026-11-26T10:00:00.000',
        ),
      );
      await service.recordPrice(
        StorePrice(
          storeId: near.id!,
          productId: 1,
          price: 3.000,
          recordedAt: '2026-11-26T10:00:00.000',
        ),
      );

      final vmWithGps = StoreListViewModel(
        storeService: service,
        positionProvider: () async =>
            const GeoPoint(latitude: 36.8065, longitude: 10.1815),
      );
      await vmWithGps.loadStores();
      expect(vmWithGps.stores.first.name, 'Alpha Super');

      await vmWithGps.setSortOption(StoreSortOption.distance);
      expect(vmWithGps.stores.first.name, 'Zara Market');

      await vmWithGps.setSortOption(StoreSortOption.averageBasket);
      expect(vmWithGps.stores.first.name, 'Alpha Super');
    });
  });

  testWidgets('places unpriced stores after priced stores in averageBasket', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final priced = await service.createStore(
        const Store(
          userId: 1,
          name: 'Zebra Priced',
          type: StoreType.market,
          latitude: 36.8065,
          longitude: 10.1815,
          createdAt: '2026-11-25T10:00:00.000',
        ),
      );
      await service.createStore(
        const Store(
          userId: 1,
          name: 'AAA Unpriced',
          type: StoreType.supermarket,
          latitude: 36.8065,
          longitude: 10.1815,
          createdAt: '2026-11-25T10:05:00.000',
        ),
      );
      await service.recordPrice(
        StorePrice(
          storeId: priced.id!,
          productId: 1,
          price: 4.500,
          recordedAt: '2026-11-26T10:00:00.000',
        ),
      );

      final vm = StoreListViewModel(
        storeService: service,
        positionProvider: () async => null,
      );
      await vm.loadStores();
      await vm.setSortOption(StoreSortOption.averageBasket);
      expect(vm.stores.map((s) => s.name).toList(), [
        'Zebra Priced',
        'AAA Unpriced',
      ]);
    });
  });
}
