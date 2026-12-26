import 'package:sqflite/sqflite.dart';

import '../../models/store_price.dart';
import '../dao/store_price_dao.dart';

/// Repository wrapping [StorePriceDao] for price queries and mutations.
class PriceRepository {
  PriceRepository(DatabaseExecutor db, {StorePriceDao? priceDao})
    : _priceDao = priceDao ?? StorePriceDao(db);

  final StorePriceDao _priceDao;

  Future<List<StorePrice>> findByStore(int storeId) =>
      _priceDao.findByStore(storeId);

  Future<StorePrice?> findLatestForProduct(int storeId, int productId) async {
    final map = await _priceDao.findLatestForStore(storeId, [productId]);
    return map[productId];
  }

  Future<Map<int, StorePrice>> findLatestForStore(
    int storeId,
    List<int> productIds,
  ) => _priceDao.findLatestForStore(storeId, productIds);

  Future<Map<int, List<double>>> findLatestAcrossOtherStores(
    int excludeStoreId,
    List<int> productIds,
    int userId,
  ) =>
      _priceDao.findLatestAcrossOtherStores(excludeStoreId, productIds, userId);

  Future<List<PricePoint>> findHistory(int storeId, int productId) =>
      _priceDao.findHistory(storeId, productId);

  Future<double?> averagePriceAcrossStores(int userId, int productId) =>
      _priceDao.averagePriceAcrossStores(userId, productId);

  Future<StorePrice> insertPrice(StorePrice price) async {
    final id = await _priceDao.insert(price);
    return price.copyWith(id: id);
  }

  Future<void> updatePrice(StorePrice price) => _priceDao.update(price);

  Future<void> deletePrice(int priceId) => _priceDao.delete(priceId);
}
