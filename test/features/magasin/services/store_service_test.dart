import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/magasin/data/dao/store_price_dao.dart';
import 'package:panier_malin/features/magasin/data/repositories/price_repository.dart';
import 'package:panier_malin/features/magasin/data/repositories/store_repository.dart';
import 'package:panier_malin/features/magasin/models/overpass_candidate.dart';
import 'package:panier_malin/features/magasin/models/store.dart';
import 'package:panier_malin/features/magasin/models/store_aisle.dart';
import 'package:panier_malin/features/magasin/models/store_price.dart';
import 'package:panier_malin/features/magasin/ports/stubs/stub_product_reader.dart';
import 'package:panier_malin/features/magasin/ports/stubs/stub_shopping_list_reader.dart';
import 'package:panier_malin/features/magasin/services/store_service.dart';

class FakeStoreRepository implements StoreRepository {
  final List<Store> _stores = [];
  final List<StoreAisle> _aisles = [];
  int _nextStoreId = 1;
  int _nextAisleId = 1;

  @override
  Future<List<Store>> findByUser(
    int userId, {
    String? query,
    StoreType? type,
  }) async {
    return _stores.where((s) {
      if (s.userId != userId) return false;
      if (query != null &&
          query.isNotEmpty &&
          !s.name.toLowerCase().contains(query.toLowerCase())) {
        return false;
      }
      if (type != null && s.type != type) return false;
      return true;
    }).toList();
  }

  @override
  Future<Store?> findById(int id, int userId) async {
    for (final s in _stores) {
      if (s.id == id && s.userId == userId) return s;
    }
    return null;
  }

  @override
  Future<Store?> findFavorite(int userId) async {
    for (final s in _stores) {
      if (s.userId == userId && s.isFavorite) return s;
    }
    return null;
  }

  @override
  Future<Store> insertStore(Store store) async {
    final created = store.copyWith(id: _nextStoreId++);
    _stores.add(created);
    return created;
  }

  @override
  Future<void> updateStore(Store store) async {
    final idx = _stores.indexWhere(
      (s) => s.id == store.id && s.userId == store.userId,
    );
    if (idx != -1) _stores[idx] = store;
  }

  @override
  Future<void> deleteStore(int id, int userId) async {
    _stores.removeWhere((s) => s.id == id && s.userId == userId);
    _aisles.removeWhere((a) => a.storeId == id);
  }

  @override
  Future<void> setFavorite(
    int id,
    int userId, {
    required bool isFavorite,
  }) async {
    final idx = _stores.indexWhere((s) => s.id == id && s.userId == userId);
    if (idx != -1) {
      _stores[idx] = _stores[idx].copyWith(isFavorite: isFavorite);
    }
  }

  @override
  Future<void> incrementVisitCount(int id, int userId) async {
    final idx = _stores.indexWhere((s) => s.id == id && s.userId == userId);
    if (idx != -1) {
      _stores[idx] = _stores[idx].copyWith(
        visitCount: _stores[idx].visitCount + 1,
      );
    }
  }

  @override
  Future<List<Store>> upsertOverpassCandidates(
    int userId,
    List<OverpassCandidate> candidates,
  ) async {
    final inserted = <Store>[];
    for (final c in candidates) {
      final exists = _stores.any(
        (s) => s.userId == userId && s.osmId == c.osmId,
      );
      if (exists) continue;
      final store = await insertStore(c.toStore(userId: userId));
      inserted.add(store);
    }
    return inserted;
  }

  @override
  Future<List<StoreAisle>> findAislesByStore(int storeId) async {
    final list = _aisles.where((a) => a.storeId == storeId).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  @override
  Future<StoreAisle> insertAisle(StoreAisle aisle) async {
    final created = aisle.copyWith(id: _nextAisleId++);
    _aisles.add(created);
    return created;
  }

  @override
  Future<void> updateAisle(StoreAisle aisle) async {
    final idx = _aisles.indexWhere((a) => a.id == aisle.id);
    if (idx != -1) _aisles[idx] = aisle;
  }

  @override
  Future<void> deleteAisle(int aisleId) async {
    _aisles.removeWhere((a) => a.id == aisleId);
  }

  @override
  Future<void> reorderAisles(int storeId, List<int> orderedAisleIds) async {
    for (var i = 0; i < orderedAisleIds.length; i++) {
      final idx = _aisles.indexWhere(
        (a) => a.id == orderedAisleIds[i] && a.storeId == storeId,
      );
      if (idx != -1) {
        _aisles[idx] = _aisles[idx].copyWith(sortOrder: i);
      }
    }
  }
}

class FakePriceRepository implements PriceRepository {
  FakePriceRepository(this._storeRepo);

  final FakeStoreRepository _storeRepo;
  final List<StorePrice> _prices = [];
  int _nextId = 1;

  @override
  Future<List<StorePrice>> findByStore(int storeId) async {
    final list = _prices.where((p) => p.storeId == storeId).toList()
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    return list;
  }

  @override
  Future<StorePrice?> findLatestForProduct(int storeId, int productId) async {
    final matching =
        _prices
            .where((p) => p.storeId == storeId && p.productId == productId)
            .toList()
          ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    return matching.isEmpty ? null : matching.first;
  }

  @override
  Future<Map<int, StorePrice>> findLatestForStore(
    int storeId,
    List<int> productIds,
  ) async {
    final result = <int, StorePrice>{};
    for (final pid in productIds) {
      final latest = await findLatestForProduct(storeId, pid);
      if (latest != null) result[pid] = latest;
    }
    return result;
  }

  @override
  Future<Map<int, List<double>>> findLatestAcrossOtherStores(
    int excludeStoreId,
    List<int> productIds,
    int userId,
  ) async {
    final userStores = await _storeRepo.findByUser(userId);
    final result = <int, List<double>>{};
    for (final store in userStores) {
      if (store.id == excludeStoreId || store.id == null) continue;
      for (final pid in productIds) {
        final latest = await findLatestForProduct(store.id!, pid);
        if (latest != null) {
          result.putIfAbsent(pid, () => []).add(latest.price);
        }
      }
    }
    return result;
  }

  @override
  Future<List<PricePoint>> findHistory(int storeId, int productId) async {
    final matching =
        _prices
            .where((p) => p.storeId == storeId && p.productId == productId)
            .toList()
          ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    return matching
        .map(
          (p) => PricePoint(
            storeId: p.storeId,
            productId: p.productId,
            price: p.price,
            recordedAt: p.recordedAt,
          ),
        )
        .toList();
  }

  @override
  Future<double?> averagePriceAcrossStores(int userId, int productId) async {
    final userStores = await _storeRepo.findByUser(userId);
    final values = <double>[];
    for (final store in userStores) {
      if (store.id == null) continue;
      final latest = await findLatestForProduct(store.id!, productId);
      if (latest != null) values.add(latest.price);
    }
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  @override
  Future<StorePrice> insertPrice(StorePrice price) async {
    final created = price.copyWith(id: _nextId++);
    _prices.add(created);
    return created;
  }

  @override
  Future<void> updatePrice(StorePrice price) async {
    final idx = _prices.indexWhere((p) => p.id == price.id);
    if (idx != -1) _prices[idx] = price;
  }

  @override
  Future<void> deletePrice(int priceId) async {
    _prices.removeWhere((p) => p.id == priceId);
  }
}

void main() {
  late FakeStoreRepository storeRepo;
  late FakePriceRepository priceRepo;
  late StoreService service;

  setUp(() {
    storeRepo = FakeStoreRepository();
    priceRepo = FakePriceRepository(storeRepo);
    service = StoreService(
      storeRepository: storeRepo,
      priceRepository: priceRepo,
      productReader: StubProductReader(),
      shoppingListReader: StubShoppingListReader(),
    );
  });

  Store makeStore({
    int userId = 1,
    String name = 'Carrefour Lac',
    StoreType type = StoreType.supermarket,
    int radius = 200,
  }) => Store(
    userId: userId,
    name: name,
    type: type,
    latitude: 36.838,
    longitude: 10.242,
    notificationRadiusM: radius,
    createdAt: '2026-11-25T10:00:00.000',
  );

  group('StoreService — Stores', () {
    test('createStore trims name, assigns id, and filters by user', () async {
      final created = await service.createStore(
        makeStore(name: '  Monoprix Menzah  '),
      );
      expect(created.id, isNotNull);
      expect(created.name, 'Monoprix Menzah');

      final user1Stores = await service.getStores(1);
      final user2Stores = await service.getStores(2);
      expect(user1Stores, hasLength(1));
      expect(user2Stores, isEmpty);
    });

    test('createStore rejects empty name or non-positive radius', () async {
      expect(
        () => service.createStore(makeStore(name: '   ')),
        throwsArgumentError,
      );
      expect(
        () => service.createStore(makeStore(radius: 0)),
        throwsArgumentError,
      );
    });

    test('updateStore rejects missing id and updates valid store', () async {
      expect(() => service.updateStore(makeStore()), throwsArgumentError);

      final created = await service.createStore(makeStore());
      await service.updateStore(created.copyWith(name: 'Carrefour Express'));
      final fetched = await service.getStoreById(created.id!, 1);
      expect(fetched?.name, 'Carrefour Express');
    });

    test('toggleFavorite flips flag and throws if store missing', () async {
      await expectLater(service.toggleFavorite(999, 1), throwsStateError);

      final created = await service.createStore(makeStore());
      final first = await service.toggleFavorite(created.id!, 1);
      expect(first, isTrue);
      expect((await service.getFavoriteStore(1))?.id, created.id);

      final second = await service.toggleFavorite(created.id!, 1);
      expect(second, isFalse);
      expect(await service.getFavoriteStore(1), isNull);
    });

    test('importOverpassCandidates deduplicates by osmId per user', () async {
      const candidates = [
        OverpassCandidate(
          osmId: 'node/100',
          name: 'Aziza Ariana',
          type: StoreType.grocery,
          latitude: 36.86,
          longitude: 10.19,
        ),
        OverpassCandidate(
          osmId: 'node/101',
          name: 'MG Marsa',
          type: StoreType.supermarket,
          latitude: 36.88,
          longitude: 10.32,
        ),
      ];

      final first = await service.importOverpassCandidates(1, candidates);
      expect(first, hasLength(2));

      final second = await service.importOverpassCandidates(1, candidates);
      expect(second, isEmpty);

      final otherUser = await service.importOverpassCandidates(2, candidates);
      expect(otherUser, hasLength(2));
    });
  });

  group('StoreService — Aisles', () {
    test(
      'addAisle assigns sequential sortOrder and reorder updates it',
      () async {
        final store = await service.createStore(makeStore());
        final a0 = await service.addAisle(store.id!, 'Boulangerie');
        final a1 = await service.addAisle(store.id!, 'Produits laitiers');
        final a2 = await service.addAisle(store.id!, 'Épicerie');

        expect([a0.sortOrder, a1.sortOrder, a2.sortOrder], [0, 1, 2]);

        await service.reorderAisles(store.id!, [a2.id!, a0.id!, a1.id!]);
        final ordered = await service.getAisleOrder(store.id!);
        expect(ordered.map((a) => a.name).toList(), [
          'Épicerie',
          'Boulangerie',
          'Produits laitiers',
        ]);
      },
    );

    test('renameAisle and deleteAisle validate and persist changes', () async {
      final store = await service.createStore(makeStore());
      final aisle = await service.addAisle(store.id!, 'Boissons');

      expect(() => service.renameAisle(aisle, '  '), throwsArgumentError);
      await service.renameAisle(aisle, 'Eaux & Jus');

      var aisles = await service.getAisleOrder(store.id!);
      expect(aisles.single.name, 'Eaux & Jus');

      await service.deleteAisle(aisle.id!);
      aisles = await service.getAisleOrder(store.id!);
      expect(aisles, isEmpty);
    });
  });

  group('StoreService — Prices', () {
    test(
      'recordPrice validates non-negative price and tracks history',
      () async {
        final s1 = await service.createStore(makeStore(name: 'Magasin A'));
        final s2 = await service.createStore(makeStore(name: 'Magasin B'));

        expect(
          () => service.recordPrice(
            StorePrice(
              storeId: s1.id!,
              productId: 1,
              price: -1.5,
              recordedAt: '2026-11-25T09:00:00.000',
            ),
          ),
          throwsArgumentError,
        );

        await service.recordPrice(
          StorePrice(
            storeId: s1.id!,
            productId: 1,
            price: 1.350,
            recordedAt: '2026-11-20T09:00:00.000',
          ),
        );
        final latestS1 = await service.recordPrice(
          StorePrice(
            storeId: s1.id!,
            productId: 1,
            price: 1.450,
            recordedAt: '2026-11-25T09:00:00.000',
          ),
        );
        await service.recordPrice(
          StorePrice(
            storeId: s2.id!,
            productId: 1,
            price: 1.550,
            recordedAt: '2026-11-25T09:00:00.000',
          ),
        );

        final latest = await service.getLatestPrice(s1.id!, 1);
        expect(latest?.price, 1.450);

        final history = await service.getPriceHistory(s1.id!, 1);
        expect(history.map((p) => p.price).toList(), [1.350, 1.450]);

        final avg = await service.getAveragePriceAcrossStores(1, 1);
        expect(avg, closeTo(1.500, 0.001));

        await service.updatePrice(latestS1.copyWith(price: 1.400));
        expect((await service.getLatestPrice(s1.id!, 1))?.price, 1.400);

        await service.deletePrice(latestS1.id!);
        expect((await service.getLatestPrice(s1.id!, 1))?.price, 1.350);
      },
    );
  });

  group('StoreService — Stub ports', () {
    test('exposes Tunisian products and 6-item shopping list', () async {
      final product = await service.getProductById(1);
      expect(product?.name, contains('Lait'));

      final search = await service.searchProducts('harissa');
      expect(search, hasLength(1));

      final list = await service.getActiveShoppingList(1);
      final count = await service.getUncheckedShoppingItemCount(1);
      expect(list, hasLength(6));
      expect(count, 6);
    });
  });

  group('StoreService — Aisle sorting (P9)', () {
    test('sortItemsByAisle orders items by store aisle order and keeps unmatched last', () async {
      final store = await service.createStore(
        const Store(
          userId: 1,
          name: 'Monoprix Lac',
          type: StoreType.supermarket,
          latitude: 36.83,
          longitude: 10.23,
          createdAt: '2026-11-28T10:00:00.000',
        ),
      );
      await service.addAisle(store.id!, 'Fruits & Légumes');
      await service.addAisle(store.id!, 'Boulangerie');
      await service.addAisle(store.id!, 'Produits laitiers');

      final items = await service.getActiveShoppingList(1);
      final sorted = await service.sortItemsByAisle(store.id!, items);

      // Matched items come first in aisle order:
      // 104 (Fruits & Légumes), 102 (Boulangerie), 101 (Produits laitiers),
      // followed by unmatched items in their original order: 103, 105, 106.
      expect(sorted.map((i) => i.id).toList(), [104, 102, 101, 103, 105, 106]);
    });

    test('recordStoreVisit increments visitCount for user store', () async {
      final store = await service.createStore(
        const Store(
          userId: 1,
          name: 'Aziza',
          type: StoreType.supermarket,
          latitude: 36.8,
          longitude: 10.1,
          createdAt: '2026-11-28T10:00:00.000',
        ),
      );
      await service.recordStoreVisit(store.id!, 1);
      await service.recordStoreVisit(store.id!, 1);
      final updated = await service.getStoreById(store.id!, 1);
      expect(updated?.visitCount, 2);
    });

    test(
      'sortItemsByAisle returns empty for empty items and uses custom map',
      () async {
        final store = await service.createStore(makeStore(name: 'Test Store'));
        await service.addAisle(store.id!, 'Rayon Frais');
        await service.addAisle(store.id!, 'Rayon Sec');

        expect(await service.sortItemsByAisle(store.id!, const []), isEmpty);

        final items = await service.getActiveShoppingList(1);
        final sorted = await service.sortItemsByAisle(
          store.id!,
          items,
          categoryAisleMap: const {
            'boulangerie': ['rayon sec'],
            'produits laitiers': ['rayon frais'],
          },
        );
        final idxMilk = sorted.indexWhere((i) => i.id == 101);
        final idxBread = sorted.indexWhere((i) => i.id == 102);
        expect(idxMilk, lessThan(idxBread));
      },
    );
  });

  group('StoreService — Edge cases & basket ranking', () {
    test('updateStore rejects empty name or non-positive radius', () async {
      final created = await service.createStore(makeStore());
      expect(
        () => service.updateStore(created.copyWith(name: '   ')),
        throwsArgumentError,
      );
      expect(
        () => service.updateStore(created.copyWith(notificationRadiusM: -10)),
        throwsArgumentError,
      );
    });

    test(
      'addAisle rejects empty name and uses max(sortOrder) + 1 after gaps',
      () async {
        final store = await service.createStore(makeStore());
        expect(() => service.addAisle(store.id!, '   '), throwsArgumentError);

        final a0 = await service.addAisle(store.id!, 'Aisle 0');
        final a1 = await service.addAisle(store.id!, 'Aisle 1');
        await service.deleteAisle(a0.id!);
        final a2 = await service.addAisle(store.id!, 'Aisle 2');
        expect(a1.sortOrder, 1);
        expect(a2.sortOrder, 2);
      },
    );

    test('renameAisle rejects aisle without id', () async {
      const unsaved = StoreAisle(storeId: 1, name: 'Test', sortOrder: 0);
      expect(
        () => service.renameAisle(unsaved, 'Updated'),
        throwsArgumentError,
      );
    });

    test('recordPrice allows 0.0 and updatePrice validates id and non-negative price', () async {
      final store = await service.createStore(makeStore());
      final zero = await service.recordPrice(
        StorePrice(
          storeId: store.id!,
          productId: 1,
          price: 0.0,
          recordedAt: '2026-11-28T10:00:00.000',
        ),
      );
      expect(zero.price, 0.0);

      expect(
        () => service.updatePrice(
          const StorePrice(
            storeId: 1,
            productId: 1,
            price: 1.0,
            recordedAt: '2026-11-28T10:00:00.000',
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => service.updatePrice(zero.copyWith(price: -0.5)),
        throwsArgumentError,
      );
    });

    test('rankStoresForBasket and findMostProfitableStore handle empty stores and checked items', () async {
      expect(await service.rankStoresForBasket(1), isEmpty);
      expect(await service.findMostProfitableStore(1), isNull);

      final cheap = await service.createStore(makeStore(name: 'Cheap'));
      final pricey = await service.createStore(makeStore(name: 'Pricey'));

      await service.recordPrice(
        StorePrice(
          storeId: cheap.id!,
          productId: 1,
          price: 1.100,
          recordedAt: '2026-11-28T10:00:00.000',
        ),
      );
      await service.recordPrice(
        StorePrice(
          storeId: pricey.id!,
          productId: 1,
          price: 2.000,
          recordedAt: '2026-11-28T10:00:00.000',
        ),
      );

      final ranked = await service.rankStoresForBasket(1);
      expect(ranked.first.store.id, cheap.id);
      final best = await service.findMostProfitableStore(1);
      expect(best?.id, cheap.id);
    });
  });
}
