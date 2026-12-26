import 'package:flutter_test/flutter_test.dart';

import 'package:panier_malin/features/magasin/models/store.dart';
import 'package:panier_malin/features/magasin/models/store_price.dart';
import 'package:panier_malin/features/magasin/utils/basket_ranker.dart';

Store _store(
  int id,
  String name, {
  double lat = 36.8065,
  double lon = 10.1815,
}) {
  return Store(
    id: id,
    userId: 1,
    name: name,
    type: StoreType.supermarket,
    latitude: lat,
    longitude: lon,
    createdAt: '2026-11-25T10:00:00.000',
  );
}

StorePrice _price(
  int storeId,
  int productId,
  double price, {
  String recordedAt = '2026-11-20T10:00:00.000',
}) {
  return StorePrice(
    storeId: storeId,
    productId: productId,
    price: price,
    recordedAt: recordedAt,
  );
}

void main() {
  final now = DateTime(2026, 11, 28);
  const userPos = GeoPoint(latitude: 36.8065, longitude: 10.1815);
  const ranker = BasketRanker(travelCoefficientDtPerKm: 0.250);

  group('BasketRanker (table-driven)', () {
    final cases =
        <
          ({
            String name,
            List<BasketItem> items,
            List<Store> stores,
            Map<int, Map<int, StorePrice>> prices,
            GeoPoint? userPosition,
            double? coeff,
            void Function(List<RankedStore> result) verify,
          })
        >[
          (
            name: 'empty stores returns empty ranking',
            items: const [BasketItem(productId: 1, quantity: 1, label: 'Lait')],
            stores: const [],
            prices: const {},
            userPosition: userPos,
            coeff: null,
            verify: (result) {
              expect(result, isEmpty);
            },
          ),
          (
            name: 'empty basket ranks by travel cost (0 itemsCost)',
            items: const [],
            stores: [
              _store(1, 'Far', lat: 36.8500, lon: 10.1815),
              _store(2, 'Near', lat: 36.8065, lon: 10.1815),
            ],
            prices: const {},
            userPosition: userPos,
            coeff: null,
            verify: (result) {
              expect(result, hasLength(2));
              expect(result.first.store.id, 2);
              expect(result.first.itemsCost, 0.0);
              expect(result.first.travelCost, closeTo(0.0, 1e-6));
              expect(result.first.missingItems, isEmpty);
              expect(result.last.store.id, 1);
              expect(result.last.travelCost, greaterThan(0.0));
            },
          ),
          (
            name: 'no GPS sets travelCost=0 and distanceKm=null',
            items: const [BasketItem(productId: 1, quantity: 1, label: 'Lait')],
            stores: [
              _store(1, 'Expensive', lat: 36.8065, lon: 10.1815),
              _store(2, 'Cheap', lat: 36.9000, lon: 10.3000),
            ],
            prices: {
              1: {1: _price(1, 1, 2.000)},
              2: {1: _price(2, 1, 1.350)},
            },
            userPosition: null,
            coeff: null,
            verify: (result) {
              expect(result.first.store.id, 2);
              expect(result.first.distanceKm, isNull);
              expect(result.first.travelCost, 0.0);
              expect(result.first.total, closeTo(1.350, 1e-6));
            },
          ),
          (
            name: 'single store: missing item marked unpriced and excluded from total',
            items: const [
              BasketItem(productId: 1, quantity: 2, label: 'Lait'),
              BasketItem(productId: 2, quantity: 1, label: 'Huile'),
            ],
            stores: [_store(1, 'OnlyStore')],
            prices: {
              1: {1: _price(1, 1, 1.350)},
            },
            userPosition: userPos,
            coeff: null,
            verify: (result) {
              expect(result, hasLength(1));
              final only = result.first;
              expect(only.itemsCost, closeTo(2.700, 1e-6));
              expect(only.total, closeTo(2.700, 1e-6));
              expect(only.estimatedCount, 0);
              expect(only.missingItems.map((e) => e.productId), [2]);
              expect(only.pricedItems.last.status, BasketPriceStatus.unpriced);
            },
          ),
          (
            name: 'quantity > 1 multiplies unit price',
            items: const [
              BasketItem(productId: 1, quantity: 3, label: 'Lait'),
              BasketItem(productId: 2, quantity: 2.5, label: 'Tomates'),
            ],
            stores: [_store(1, 'Market')],
            prices: {
              1: {1: _price(1, 1, 1.300), 2: _price(1, 2, 2.000)},
            },
            userPosition: userPos,
            coeff: null,
            verify: (result) {
              expect(
                result.first.itemsCost,
                closeTo(3 * 1.300 + 2.5 * 2.000, 1e-6),
              );
            },
          ),
          (
            name: 'missing price estimated as average of other stores, unpriced excluded',
            items: const [
              BasketItem(productId: 1, quantity: 2, label: 'Lait'),
              BasketItem(productId: 2, quantity: 1, label: 'Café'),
              BasketItem(productId: 3, quantity: 1, label: 'Inconnu'),
            ],
            stores: [
              _store(1, 'Store A'),
              _store(2, 'Store B'),
              _store(3, 'Store C'),
            ],
            prices: {
              1: {
                1: _price(1, 1, 1.200),
              }, // missing product 2 -> avg(4.000, 6.000) = 5.000
              2: {1: _price(2, 1, 1.400), 2: _price(2, 2, 4.000)},
              3: {1: _price(3, 1, 1.500), 2: _price(3, 2, 6.000)},
            },
            userPosition: null,
            coeff: null,
            verify: (result) {
              final storeA = result.firstWhere((r) => r.store.id == 1);
              expect(storeA.estimatedCount, 1);
              // 2 * 1.200 + 1 * 5.000 = 7.400
              expect(storeA.itemsCost, closeTo(7.400, 1e-6));
              expect(storeA.missingItems.map((m) => m.productId), [3]);
              final est = storeA.pricedItems.firstWhere(
                (p) => p.item.productId == 2,
              );
              expect(est.status, BasketPriceStatus.estimated);
              expect(est.unitPrice, closeTo(5.000, 1e-6));
            },
          ),
          (
            name: 'travel cost can flip winner when distant store is only slightly cheaper',
            items: const [BasketItem(productId: 1, quantity: 1, label: 'Lait')],
            stores: [
              _store(1, 'Near', lat: 36.8065, lon: 10.1815), // 0 km
              _store(2, 'Far', lat: 36.8965, lon: 10.1815), // ~10 km north
            ],
            prices: {
              1: {1: _price(1, 1, 1.500)},
              2: {
                1: _price(2, 1, 1.200),
              }, // 0.300 DT cheaper, but ~2.5 DT travel
            },
            userPosition: userPos,
            coeff: 0.250,
            verify: (result) {
              expect(result.first.store.id, 1);
              expect(result.last.store.id, 2);
              expect(result.last.travelCost, greaterThan(2.0));
              expect(result.first.total, lessThan(result.last.total));
            },
          ),
          (
            name: 'stale prices (> 90 days) are flagged without blocking calculation',
            items: const [
              BasketItem(productId: 1, quantity: 1, label: 'Lait'),
              BasketItem(productId: 2, quantity: 1, label: 'Sucre'),
            ],
            stores: [_store(1, 'OldPriceStore')],
            prices: {
              1: {
                1: _price(
                  1,
                  1,
                  1.350,
                  recordedAt: '2026-08-01T10:00:00.000',
                ), // 119 days
                2: _price(
                  1,
                  2,
                  1.400,
                  recordedAt: '2026-10-15T10:00:00.000',
                ), // 44 days
              },
            },
            userPosition: userPos,
            coeff: null,
            verify: (result) {
              final r = result.first;
              expect(r.hasStalePrices, isTrue);
              expect(r.staleCount, 1);
              expect(r.itemsCost, closeTo(2.750, 1e-6));
              expect(r.pricedItems[0].isStale, isTrue);
              expect(r.pricedItems[1].isStale, isFalse);
            },
          ),
        ];

    for (final c in cases) {
      test(c.name, () {
        final result = ranker.rank(
          items: c.items,
          stores: c.stores,
          latestPrices: c.prices,
          userPosition: c.userPosition,
          travelCoefficientOverride: c.coeff,
          now: now,
        );
        c.verify(result);
      });
    }
  });

  group('BasketRanker — edge cases', () {
    test('skips items with quantity <= 0', () {
      final result = ranker.rank(
        items: const [
          BasketItem(productId: 1, quantity: 0, label: 'Zero'),
          BasketItem(productId: 2, quantity: -2, label: 'Negative'),
          BasketItem(productId: 3, quantity: 1, label: 'Valid'),
        ],
        stores: [_store(1, 'Store')],
        latestPrices: {
          1: {3: _price(1, 3, 2.500)},
        },
        now: now,
      );

      expect(result.single.itemsCost, closeTo(2.500, 1e-6));
      expect(result.single.pricedItems, hasLength(1));
      expect(result.single.missingItems, isEmpty);
    });

    test('tie-breaks by fewer missingItems, fewer estimatedCount, shorter distance', () {
      final result = ranker.rank(
        items: const [
          BasketItem(productId: 1, quantity: 1, label: 'A'),
          BasketItem(productId: 2, quantity: 1, label: 'B'),
        ],
        stores: [
          _store(1, 'AllExactFar', lat: 36.8500, lon: 10.1815),
          _store(2, 'OneEstimatedNear', lat: 36.8065, lon: 10.1815),
          _store(3, 'AllExactNear', lat: 36.8065, lon: 10.1815),
        ],
        latestPrices: {
          1: {1: _price(1, 1, 1.000), 2: _price(1, 2, 1.000)},
          2: {
            1: _price(2, 1, 1.000),
          }, // product 2 estimated as 1.000 -> total 2.000
          3: {1: _price(3, 1, 1.000), 2: _price(3, 2, 1.000)},
        },
        userPosition: userPos,
        travelCoefficientOverride: 0.0,
        now: now,
      );

      expect(result.map((r) => r.store.id).toList(), [3, 1, 2]);
    });

    test('stale threshold boundary (90 days fresh vs 91 days stale) and invalid date', () {
      final exact90 = now.subtract(const Duration(days: 90)).toIso8601String();
      final day91 = now.subtract(const Duration(days: 91)).toIso8601String();
      final result = ranker.rank(
        items: const [
          BasketItem(productId: 1, quantity: 1, label: 'Exact90'),
          BasketItem(productId: 2, quantity: 1, label: 'Day91'),
          BasketItem(productId: 3, quantity: 1, label: 'BadDate'),
        ],
        stores: [_store(1, 'Store')],
        latestPrices: {
          1: {
            1: _price(1, 1, 1.000, recordedAt: exact90),
            2: _price(1, 2, 1.000, recordedAt: day91),
            3: _price(1, 3, 1.000, recordedAt: 'not-a-date'),
          },
        },
        now: now,
      );

      expect(result.single.staleCount, 1);
      expect(result.single.pricedItems[0].isStale, isFalse);
      expect(result.single.pricedItems[1].isStale, isTrue);
      expect(result.single.pricedItems[2].isStale, isFalse);
    });

    test(
      'estimated item is stale only when all other store prices are stale',
      () {
        final fresh = now.subtract(const Duration(days: 5)).toIso8601String();
        final old = now.subtract(const Duration(days: 120)).toIso8601String();
        final result = ranker.rank(
          items: const [
            BasketItem(productId: 1, quantity: 1, label: 'Mixed'),
            BasketItem(productId: 2, quantity: 1, label: 'AllOld'),
          ],
          stores: [
            _store(1, 'Target'),
            _store(2, 'OtherA'),
            _store(3, 'OtherB'),
          ],
          latestPrices: {
            1: const {},
            2: {
              1: _price(2, 1, 2.000, recordedAt: fresh),
              2: _price(2, 2, 3.000, recordedAt: old),
            },
            3: {
              1: _price(3, 1, 4.000, recordedAt: old),
              2: _price(3, 2, 5.000, recordedAt: old),
            },
          },
          now: now,
        );

        final target = result.firstWhere((r) => r.store.id == 1);
        expect(target.staleCount, 1);
        expect(target.pricedItems[0].isStale, isFalse);
        expect(target.pricedItems[1].isStale, isTrue);
      },
    );

    test('handles unsaved store with null id safely', () {
      const unsaved = Store(
        userId: 1,
        name: 'Unsaved',
        type: StoreType.grocery,
        latitude: 36.8,
        longitude: 10.1,
        createdAt: '2026-11-28T10:00:00.000',
      );
      final result = ranker.rank(
        items: const [BasketItem(productId: 1, quantity: 1, label: 'Lait')],
        stores: [unsaved, _store(1, 'Saved')],
        latestPrices: {
          1: {1: _price(1, 1, 1.350)},
        },
        now: now,
      );

      expect(result, hasLength(2));
      final unsavedResult = result.firstWhere((r) => r.store.id == null);
      expect(unsavedResult.estimatedCount, 1);
      expect(unsavedResult.itemsCost, closeTo(1.350, 1e-6));
    });
  });
}
