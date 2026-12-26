import '../data/dao/store_price_dao.dart';
import '../data/repositories/price_repository.dart';
import '../data/repositories/store_repository.dart';
import '../models/overpass_candidate.dart';
import '../models/store.dart';
import '../models/store_aisle.dart';
import '../models/store_price.dart';
import '../ports/product_reader.dart';
import '../ports/shopping_list_reader.dart';
import '../utils/aisle_sorter.dart';
import '../utils/basket_ranker.dart';

/// Public service for Gestion 4 « Magasins ».
///
/// This is the **only** entry point for writes to `stores`, `store_aisles`,
/// and `store_prices`, and the public contract exposed to other gestions.
class StoreService {
  StoreService({
    required this._storeRepository,
    required this._priceRepository,
    required this._productReader,
    required this._shoppingListReader,
  });

  final StoreRepository _storeRepository;
  final PriceRepository _priceRepository;
  final ProductReader _productReader;
  final ShoppingListReader _shoppingListReader;

  // ── Stores ─────────────────────────────────────────────────────────────────

  Future<List<Store>> getStores(int userId, {String? query, StoreType? type}) =>
      _storeRepository.findByUser(userId, query: query, type: type);

  Future<Store?> getStoreById(int id, int userId) =>
      _storeRepository.findById(id, userId);

  Future<Store?> getFavoriteStore(int userId) =>
      _storeRepository.findFavorite(userId);

  Future<Store> createStore(Store store) {
    _validateStoreFields(store.name, store.notificationRadiusM);
    return _storeRepository.insertStore(
      store.copyWith(name: store.name.trim()),
    );
  }

  Future<void> updateStore(Store store) {
    if (store.id == null) {
      throw ArgumentError('Cannot update a Store without an id.');
    }
    _validateStoreFields(store.name, store.notificationRadiusM);
    return _storeRepository.updateStore(
      store.copyWith(name: store.name.trim()),
    );
  }

  Future<void> deleteStore(int id, int userId) =>
      _storeRepository.deleteStore(id, userId);

  /// Toggles the favorite flag of store [id] for [userId] and returns the new
  /// favorite state.
  Future<bool> toggleFavorite(int id, int userId) async {
    final existing = await _storeRepository.findById(id, userId);
    if (existing == null) {
      throw StateError('Store $id not found for user $userId.');
    }
    final nextFavorite = !existing.isFavorite;
    await _storeRepository.setFavorite(id, userId, isFavorite: nextFavorite);
    return nextFavorite;
  }

  /// Increments the visit counter for store [storeId] scoped to [userId].
  Future<void> recordStoreVisit(int storeId, int userId) =>
      _storeRepository.incrementVisitCount(storeId, userId);

  Future<List<Store>> importOverpassCandidates(
    int userId,
    List<OverpassCandidate> candidates,
  ) => _storeRepository.upsertOverpassCandidates(userId, candidates);

  // ── Aisles ─────────────────────────────────────────────────────────────────

  Future<List<StoreAisle>> getAisleOrder(int storeId) =>
      _storeRepository.findAislesByStore(storeId);

  Future<StoreAisle> addAisle(int storeId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Aisle name must not be empty.');
    }
    final existing = await _storeRepository.findAislesByStore(storeId);
    final nextOrder = existing.isEmpty
        ? 0
        : existing.map((a) => a.sortOrder).reduce((a, b) => a > b ? a : b) + 1;
    return _storeRepository.insertAisle(
      StoreAisle(storeId: storeId, name: trimmed, sortOrder: nextOrder),
    );
  }

  Future<void> renameAisle(StoreAisle aisle, String name) {
    if (aisle.id == null) {
      throw ArgumentError('Cannot rename a StoreAisle without an id.');
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Aisle name must not be empty.');
    }
    return _storeRepository.updateAisle(aisle.copyWith(name: trimmed));
  }

  Future<void> deleteAisle(int aisleId) =>
      _storeRepository.deleteAisle(aisleId);

  Future<void> reorderAisles(int storeId, List<int> orderedAisleIds) =>
      _storeRepository.reorderAisles(storeId, orderedAisleIds);

  // ── Prices ─────────────────────────────────────────────────────────────────

  Future<List<StorePrice>> getStorePrices(int storeId) =>
      _priceRepository.findByStore(storeId);

  Future<StorePrice?> getLatestPrice(int storeId, int productId) =>
      _priceRepository.findLatestForProduct(storeId, productId);

  Future<List<PricePoint>> getPriceHistory(int storeId, int productId) =>
      _priceRepository.findHistory(storeId, productId);

  Future<double?> getAveragePriceAcrossStores(int userId, int productId) =>
      _priceRepository.averagePriceAcrossStores(userId, productId);

  Future<StorePrice> recordPrice(StorePrice price) {
    if (price.price < 0) {
      throw ArgumentError('Price must be non-negative.');
    }
    return _priceRepository.insertPrice(price);
  }

  Future<void> updatePrice(StorePrice price) {
    if (price.id == null) {
      throw ArgumentError('Cannot update a StorePrice without an id.');
    }
    if (price.price < 0) {
      throw ArgumentError('Price must be non-negative.');
    }
    return _priceRepository.updatePrice(price);
  }

  Future<void> deletePrice(int priceId) =>
      _priceRepository.deletePrice(priceId);

  // ── Read-only ports delegation ─────────────────────────────────────────────

  Future<ProductSummary?> getProductById(int id) =>
      _productReader.getProductById(id);

  Future<List<ProductSummary>> getProductsByIds(List<int> ids) =>
      _productReader.getProductsByIds(ids);

  Future<List<ProductSummary>> searchProducts(String query) =>
      _productReader.searchProducts(query);

  Future<List<ShoppingItemSummary>> getActiveShoppingList(int userId) =>
      _shoppingListReader.getActiveListItems(userId);

  Future<int> getUncheckedShoppingItemCount(int userId) =>
      _shoppingListReader.getUncheckedItemCount(userId);

  // ── Basket ranking (P8) ────────────────────────────────────────────────────

  /// Ranks all stores of [userId] for the active shopping list using
  /// [BasketRanker] (latest prices + missing-price average estimation +
  /// travel cost).
  Future<List<RankedStore>> rankStoresForBasket(
    int userId, {
    GeoPoint? userPosition,
    double travelCoefficientDtPerKm =
        BasketRanker.defaultTravelCoefficientDtPerKm,
    bool includeChecked = false,
    DateTime? now,
  }) async {
    final stores = await _storeRepository.findByUser(userId);
    if (stores.isEmpty) return const [];

    final listItems = await _shoppingListReader.getActiveListItems(userId);
    final filtered = includeChecked
        ? listItems
        : listItems.where((i) => !i.isChecked).toList();
    final basketItems = filtered
        .map(
          (i) => BasketItem(
            productId: i.productId,
            quantity: i.quantity,
            label: i.label,
          ),
        )
        .toList();

    final productIds = basketItems.map((i) => i.productId).toSet().toList();
    final latestPrices = <int, Map<int, StorePrice>>{};
    if (productIds.isNotEmpty) {
      for (final store in stores) {
        final storeId = store.id;
        if (storeId == null) continue;
        latestPrices[storeId] = await _priceRepository.findLatestForStore(
          storeId,
          productIds,
        );
      }
    }

    return BasketRanker(travelCoefficientDtPerKm: travelCoefficientDtPerKm)
        .rank(
          items: basketItems,
          stores: stores,
          latestPrices: latestPrices,
          userPosition: userPosition,
          now: now,
        );
  }

  /// Returns the most profitable store for [userId]'s active shopping list,
  /// or `null` if the user has no stores.
  Future<Store?> findMostProfitableStore(
    int userId, {
    GeoPoint? userPosition,
    double travelCoefficientDtPerKm =
        BasketRanker.defaultTravelCoefficientDtPerKm,
  }) async {
    final ranked = await rankStoresForBasket(
      userId,
      userPosition: userPosition,
      travelCoefficientDtPerKm: travelCoefficientDtPerKm,
    );
    return ranked.isEmpty ? null : ranked.first.store;
  }

  // ── Aisle sorting (P9) ─────────────────────────────────────────────────────

  /// Sorts [items] according to the aisle order of [storeId] using
  /// [AisleSorter].
  ///
  /// Exposed for Gestion 5 (Liste de courses). Unmatched items are placed at
  /// the end in their original order.
  Future<List<ShoppingItemSummary>> sortItemsByAisle(
    int storeId,
    List<ShoppingItemSummary> items, {
    Map<String, List<String>>? categoryAisleMap,
  }) async {
    if (items.isEmpty) return const [];
    final aisles = await _storeRepository.findAislesByStore(storeId);
    final productIds = items.map((i) => i.productId).toSet().toList();
    final products = productIds.isEmpty
        ? const <ProductSummary>[]
        : await _productReader.getProductsByIds(productIds);
    final productsById = {for (final p in products) p.id: p};

    return AisleSorter(categoryAisleMap: categoryAisleMap)
        .sort(items: items, aisles: aisles, productsById: productsById);
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  void _validateStoreFields(String name, int notificationRadiusM) {
    if (name.trim().isEmpty) {
      throw ArgumentError('Store name must not be empty.');
    }
    if (notificationRadiusM <= 0) {
      throw ArgumentError('Notification radius must be greater than 0.');
    }
  }
}
