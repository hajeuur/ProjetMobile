import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:panier_malin/features/magasin/l10n/magasin_strings.dart';
import 'package:panier_malin/features/magasin/models/store.dart';
import 'package:panier_malin/features/magasin/models/store_price.dart';
import 'package:panier_malin/features/magasin/ports/product_reader.dart';
import 'package:panier_malin/features/magasin/ports/stubs/stub_product_reader.dart';
import 'package:panier_malin/features/magasin/ports/stubs/stub_shopping_list_reader.dart';
import 'package:panier_malin/features/magasin/screens/stats_screen.dart';
import 'package:panier_malin/features/magasin/services/store_service.dart';

import '../services/store_service_test.dart';

void main() {
  testWidgets('StatsScreen renders visit BarChart and price LineChart', (
    tester,
  ) async {
    final storeRepo = FakeStoreRepository();
    final priceRepo = FakePriceRepository(storeRepo);
    final service = StoreService(
      storeRepository: storeRepo,
      priceRepository: priceRepo,
      productReader: StubProductReader(
        products: const [
          ProductSummary(id: 1, name: 'Lait', category: 'Produits laitiers'),
        ],
      ),
      shoppingListReader: StubShoppingListReader(),
    );

    await tester.runAsync(() async {
      final s1 = await service.createStore(
        const Store(
          userId: 1,
          name: 'Carrefour Lac',
          type: StoreType.supermarket,
          latitude: 36.835,
          longitude: 10.23,
          createdAt: '2026-11-25T10:00:00.000',
        ),
      );
      await service.recordStoreVisit(s1.id!, 1);
      await service.recordStoreVisit(s1.id!, 1);
      await service.recordPrice(
        StorePrice(
          storeId: s1.id!,
          productId: 1,
          price: 1.350,
          recordedAt: '2026-11-01T10:00:00.000',
        ),
      );
      await service.recordPrice(
        StorePrice(
          storeId: s1.id!,
          productId: 1,
          price: 1.450,
          recordedAt: '2026-11-15T10:00:00.000',
        ),
      );
    });

    await tester.pumpWidget(
      Provider<StoreService>.value(
        value: service,
        child: const MaterialApp(home: StatsScreen()),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pumpAndSettle();

    expect(find.text(MagasinStrings.statsTitle), findsOneWidget);
    expect(find.text(MagasinStrings.statsMostVisitedTitle), findsOneWidget);
    expect(find.text(MagasinStrings.statsPriceEvolutionTitle), findsOneWidget);
    expect(find.byType(BarChart), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);
    expect(find.text('Carrefour Lac : 2 visites'), findsOneWidget);
    expect(find.text('Lait'), findsOneWidget, reason: 'produit sans unité');
    expect(find.textContaining('null'), findsNothing);
  });
}
