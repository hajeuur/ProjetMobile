import 'package:sqflite/sqflite.dart';

import '../../models/overpass_candidate.dart';
import '../../models/store.dart';
import '../../models/store_aisle.dart';
import '../dao/store_aisle_dao.dart';
import '../dao/store_dao.dart';

/// Repository wrapping [StoreDao] and [StoreAisleDao] with transaction support.
class StoreRepository {
  StoreRepository(this._db, {StoreDao? storeDao, StoreAisleDao? aisleDao})
    : _storeDao = storeDao ?? StoreDao(_db),
      _aisleDao = aisleDao ?? StoreAisleDao(_db);

  final DatabaseExecutor _db;
  final StoreDao _storeDao;
  final StoreAisleDao _aisleDao;

  // ── Stores ─────────────────────────────────────────────────────────────────

  Future<List<Store>> findByUser(
    int userId, {
    String? query,
    StoreType? type,
  }) => _storeDao.findByUser(userId, query: query, type: type);

  Future<Store?> findById(int id, int userId) => _storeDao.findById(id, userId);

  Future<Store?> findFavorite(int userId) => _storeDao.findFavorite(userId);

  Future<Store> insertStore(Store store) async {
    final id = await _storeDao.insert(store);
    return store.copyWith(id: id);
  }

  Future<void> updateStore(Store store) => _storeDao.update(store);

  Future<void> deleteStore(int id, int userId) => _storeDao.delete(id, userId);

  Future<void> setFavorite(int id, int userId, {required bool isFavorite}) =>
      _storeDao.setFavorite(id, userId, isFavorite: isFavorite);

  Future<void> incrementVisitCount(int id, int userId) =>
      _storeDao.incrementVisitCount(id, userId);

  /// Idempotently import Overpass [candidates] for [userId].
  ///
  /// Existing stores with the same `(userId, osmId)` are skipped; only newly
  /// inserted [Store]s are returned.
  Future<List<Store>> upsertOverpassCandidates(
    int userId,
    List<OverpassCandidate> candidates,
  ) async {
    if (candidates.isEmpty) return [];

    Future<List<Store>> run(DatabaseExecutor executor) async {
      final dao = StoreDao(executor);
      final inserted = <Store>[];
      for (final candidate in candidates) {
        final existing = await dao.findByOsmId(userId, candidate.osmId);
        if (existing != null) continue;
        final toInsert = candidate.toStore(userId: userId);
        final id = await dao.insert(toInsert);
        inserted.add(toInsert.copyWith(id: id));
      }
      return inserted;
    }

    final db = _db;
    if (db is Database) {
      return db.transaction((txn) => run(txn));
    }
    return run(db);
  }

  // ── Aisles ─────────────────────────────────────────────────────────────────

  Future<List<StoreAisle>> findAislesByStore(int storeId) =>
      _aisleDao.findByStore(storeId);

  Future<StoreAisle> insertAisle(StoreAisle aisle) async {
    final id = await _aisleDao.insert(aisle);
    return aisle.copyWith(id: id);
  }

  Future<void> updateAisle(StoreAisle aisle) => _aisleDao.update(aisle);

  Future<void> deleteAisle(int aisleId) => _aisleDao.delete(aisleId);

  /// Atomically persist the new aisle order given by [orderedAisleIds].
  Future<void> reorderAisles(int storeId, List<int> orderedAisleIds) async {
    final existing = await _aisleDao.findByStore(storeId);
    final byId = {for (final a in existing) a.id: a};
    final reordered = <StoreAisle>[];
    for (var i = 0; i < orderedAisleIds.length; i++) {
      final aisle = byId[orderedAisleIds[i]];
      if (aisle != null) {
        reordered.add(aisle.copyWith(sortOrder: i));
      }
    }
    if (reordered.isEmpty) return;

    final db = _db;
    if (db is Database) {
      await db.transaction(
        (txn) => _aisleDao.updateOrders(reordered, txn: txn),
      );
    } else {
      await _aisleDao.updateOrders(reordered);
    }
  }
}
