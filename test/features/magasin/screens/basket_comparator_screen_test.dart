import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:panier_malin/features/magasin/data/store_schema.dart';
import 'package:panier_malin/features/magasin/l10n/magasin_strings.dart';
import 'package:panier_malin/features/magasin/magasin_module.dart';
import 'package:panier_malin/features/magasin/models/store.dart';
import 'package:panier_malin/features/magasin/models/store_price.dart';
import 'package:panier_malin/features/magasin/screens/basket_comparator_screen.dart';
import 'package:panier_malin/features/magasin/services/store_service.dart';
import 'package:panier_malin/features/magasin/utils/basket_ranker.dart';
import 'package:panier_malin/features/magasin/view_models/basket_comparator_view_model.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  late StoreService service;

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON'),
      onCreate: (d, _) => StoreSchema.create(d),
    );
    service = MagasinModule.createService(db: db);
  });

  tearDown(() async {
    await db.close();
  });

  testWidgets('BasketComparatorScreen ranks stores and shows winner', (
    tester,
  ) async {
    late BasketComparatorViewModel vm;

    await tester.runAsync(() async {
      final s1 = await service.createStore(
        const Store(
          userId: 1,
          name: 'Aziza Centre',
          type: StoreType.supermarket,
          latitude: 36.8065,
          longitude: 10.1815,
          createdAt: '2026-11-28T10:00:00.000',
        ),
      );
      final s2 = await service.createStore(
        const Store(
          userId: 1,
          name: 'Monoprix Lac',
          type: StoreType.supermarket,
          latitude: 36.8350,
          longitude: 10.2300,
          createdAt: '2026-11-28T10:00:00.000',
        ),
      );

      // StubShoppingListReader includes productId 1 (Lait, qty 2).
      await service.recordPrice(
        StorePrice(
          storeId: s1.id!,
          productId: 1,
          price: 1.300,
          recordedAt: '2026-11-25T10:00:00.000',
        ),
      );
      await service.recordPrice(
        StorePrice(
          storeId: s2.id!,
          productId: 1,
          price: 1.600,
          recordedAt: '2026-11-25T10:00:00.000',
        ),
      );

      vm = BasketComparatorViewModel(
        storeService: service,
        userId: 1,
        positionProvider: () async =>
            const GeoPoint(latitude: 36.8065, longitude: 10.1815),
      );
      await vm.load();
    });

    await tester.pumpWidget(
      Provider<StoreService>.value(
        value: service,
        child: MaterialApp(
          home: BasketComparatorScreen(userId: 1, viewModel: vm),
        ),
      ),
    );
    await tester.pump();

    expect(find.text(MagasinStrings.comparatorTitle), findsOneWidget);
    expect(find.text('Aziza Centre'), findsOneWidget);
    expect(find.text('Monoprix Lac'), findsOneWidget);
    expect(find.text(MagasinStrings.comparatorWinnerBadge), findsOneWidget);
    expect(find.text(MagasinStrings.comparatorNavigateWinner), findsOneWidget);
  });
}
