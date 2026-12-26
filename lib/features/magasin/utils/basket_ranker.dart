import '../models/store.dart';
import '../models/store_price.dart';
import '../utils/geo_math.dart';

/// Lightweight geographic coordinate for pure-Dart calculations.
class GeoPoint {
  const GeoPoint({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;
}

/// Minimal basket item input for [BasketRanker].
class BasketItem {
  const BasketItem({
    required this.productId,
    required this.quantity,
    this.label,
  });

  final int productId;
  final double quantity;
  final String? label;
}

/// Price resolution status for a single basket item at a store.
enum BasketPriceStatus {
  /// Exact latest price recorded at this store.
  exact,

  /// Estimated from the average of other stores' latest prices.
  estimated,

  /// No price recorded at any store; excluded from totals.
  unpriced,
}

/// Priced breakdown for one [BasketItem] at a given store.
class PricedBasketItem {
  const PricedBasketItem({
    required this.item,
    required this.status,
    this.unitPrice,
    this.lineCost = 0.0,
    this.isStale = false,
    this.recordedAt,
  });

  final BasketItem item;
  final BasketPriceStatus status;
  final double? unitPrice;
  final double lineCost;
  final bool isStale;
  final String? recordedAt;

  bool get isEstimated => status == BasketPriceStatus.estimated;
  bool get isUnpriced => status == BasketPriceStatus.unpriced;
}

/// Ranked evaluation of a single [Store] for a shopping basket.
class RankedStore {
  const RankedStore({
    required this.store,
    required this.itemsCost,
    required this.travelCost,
    required this.total,
    required this.estimatedCount,
    required this.staleCount,
    required this.missingItems,
    required this.pricedItems,
    this.distanceKm,
  });

  final Store store;
  final double itemsCost;
  final double travelCost;
  final double total;
  final int estimatedCount;
  final int staleCount;
  final List<BasketItem> missingItems;
  final List<PricedBasketItem> pricedItems;
  final double? distanceKm;

  bool get hasEstimatedPrices => estimatedCount > 0;
  bool get hasMissingItems => missingItems.isNotEmpty;
  bool get hasStalePrices => staleCount > 0;
}

/// Pure-Dart optimal store ranker for a shopping basket.
///
/// Formula per store:
/// - `itemsCost = sum(unitPrice * quantity)` over exact and estimated items
/// - `travelCost = (distanceKm ?? 0.0) * travelCoefficientDtPerKm`
/// - `total = itemsCost + travelCost`
///
/// Missing-price rule:
/// - If a store has no price for `productId`, estimate using the average of
///   other stores' latest prices for that product (flagged `estimated`).
/// - If no store has a price for `productId`, mark it `unpriced`, exclude it
///   from `itemsCost`/`total`, and include it in `missingItems`.
class BasketRanker {
  const BasketRanker({
    this.travelCoefficientDtPerKm = defaultTravelCoefficientDtPerKm,
    this.staleThresholdDays = defaultStaleThresholdDays,
  });

  /// Default travel cost coefficient in DT per kilometer.
  static const double defaultTravelCoefficientDtPerKm = 0.250;

  /// Age in days after which a recorded price is flagged as stale.
  static const int defaultStaleThresholdDays = 90;

  final double travelCoefficientDtPerKm;
  final int staleThresholdDays;

  /// Ranks [stores] by lowest total basket + travel cost.
  ///
  /// [latestPrices] maps `storeId -> (productId -> StorePrice)`.
  /// [userPosition] may be `null` when GPS is unavailable (travelCost = 0).
  List<RankedStore> rank({
    required List<BasketItem> items,
    required List<Store> stores,
    required Map<int, Map<int, StorePrice>> latestPrices,
    GeoPoint? userPosition,
    double? travelCoefficientOverride,
    DateTime? now,
  }) {
    if (stores.isEmpty) return const [];

    final coeff = travelCoefficientOverride ?? travelCoefficientDtPerKm;
    final referenceNow = now ?? DateTime.now();

    final results = <RankedStore>[];

    for (final store in stores) {
      final storeId = store.id;
      final storePrices = storeId == null
          ? const <int, StorePrice>{}
          : (latestPrices[storeId] ?? const <int, StorePrice>{});

      final double? distanceKm = userPosition == null
          ? null
          : GeoMath.haversineDistanceMeters(
                  userPosition.latitude,
                  userPosition.longitude,
                  store.latitude,
                  store.longitude,
                ) /
                1000.0;
      final travelCost = (distanceKm ?? 0.0) * coeff;

      double itemsCost = 0.0;
      int estimatedCount = 0;
      int staleCount = 0;
      final missingItems = <BasketItem>[];
      final pricedItems = <PricedBasketItem>[];

      for (final item in items) {
        if (item.quantity <= 0) continue;

        final exactPrice = storePrices[item.productId];
        if (exactPrice != null) {
          final isStale = _isStale(exactPrice.recordedAt, referenceNow);
          if (isStale) staleCount++;
          final lineCost = exactPrice.price * item.quantity;
          itemsCost += lineCost;
          pricedItems.add(
            PricedBasketItem(
              item: item,
              status: BasketPriceStatus.exact,
              unitPrice: exactPrice.price,
              lineCost: lineCost,
              isStale: isStale,
              recordedAt: exactPrice.recordedAt,
            ),
          );
          continue;
        }

        // Missing in this store: average across all other stores.
        final otherPrices = <StorePrice>[];
        for (final other in stores) {
          if (other.id == storeId || other.id == null) continue;
          final candidate = latestPrices[other.id!]?[item.productId];
          if (candidate != null) {
            otherPrices.add(candidate);
          }
        }

        if (otherPrices.isNotEmpty) {
          final avgPrice =
              otherPrices.fold<double>(0.0, (sum, p) => sum + p.price) /
              otherPrices.length;
          final allStale = otherPrices.every(
            (p) => _isStale(p.recordedAt, referenceNow),
          );
          if (allStale) staleCount++;
          estimatedCount++;
          final lineCost = avgPrice * item.quantity;
          itemsCost += lineCost;
          pricedItems.add(
            PricedBasketItem(
              item: item,
              status: BasketPriceStatus.estimated,
              unitPrice: avgPrice,
              lineCost: lineCost,
              isStale: allStale,
            ),
          );
        } else {
          missingItems.add(item);
          pricedItems.add(
            PricedBasketItem(item: item, status: BasketPriceStatus.unpriced),
          );
        }
      }

      results.add(
        RankedStore(
          store: store,
          itemsCost: itemsCost,
          travelCost: travelCost,
          total: itemsCost + travelCost,
          estimatedCount: estimatedCount,
          staleCount: staleCount,
          missingItems: missingItems,
          pricedItems: pricedItems,
          distanceKm: distanceKm,
        ),
      );
    }

    results.sort((a, b) {
      final totalCmp = a.total.compareTo(b.total);
      if (totalCmp != 0) return totalCmp;
      final missingCmp = a.missingItems.length.compareTo(b.missingItems.length);
      if (missingCmp != 0) return missingCmp;
      final estCmp = a.estimatedCount.compareTo(b.estimatedCount);
      if (estCmp != 0) return estCmp;
      final distA = a.distanceKm ?? double.infinity;
      final distB = b.distanceKm ?? double.infinity;
      final distCmp = distA.compareTo(distB);
      if (distCmp != 0) return distCmp;
      return (a.store.id ?? 0).compareTo(b.store.id ?? 0);
    });

    return results;
  }

  bool _isStale(String recordedAt, DateTime referenceNow) {
    final parsed = DateTime.tryParse(recordedAt);
    if (parsed == null) return false;
    return referenceNow.difference(parsed).inDays > staleThresholdDays;
  }
}
