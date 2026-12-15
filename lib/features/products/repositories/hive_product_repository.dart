import 'package:hive_ce/hive.dart';

import '../../../core/db/app_database.dart';
import '../models/product.dart';
import 'product_repository.dart';

/// Repository local (Hive) — fonctionne hors-ligne, sans serveur MySQL/WAMP.
class HiveProductRepository implements ProductRepository {
  HiveProductRepository({AppDatabase? database})
      : _database = database ?? AppDatabase.instance;

  final AppDatabase _database;

  Future<Box<Map>> get _box => _database.productsBox;

  Product _decode(Map raw) => Product.fromMap(Map<String, Object?>.from(raw));

  @override
  Future<List<Product>> getAll({String? query, bool lowStockOnly = false}) async {
    final box = await _box;
    var items = box.values.map(_decode).toList();

    final q = query?.trim().toLowerCase();
    if (q != null && q.isNotEmpty) {
      items = items.where((p) {
        return p.name.toLowerCase().contains(q) ||
            (p.brand?.toLowerCase().contains(q) ?? false) ||
            (p.barcode?.toLowerCase().contains(q) ?? false) ||
            (p.category?.toLowerCase().contains(q) ?? false);
      }).toList();
    }
    if (lowStockOnly) {
      items = items.where((p) => p.isLowStock).toList();
    }

    items.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return items;
  }

  @override
  Future<Product?> getById(int id) async {
    final box = await _box;
    final raw = box.get(id.toString());
    return raw == null ? null : _decode(raw);
  }

  @override
  Future<Product?> getByBarcode(String barcode) async {
    final box = await _box;
    for (final raw in box.values) {
      final product = _decode(raw);
      if (product.barcode == barcode) return product;
    }
    return null;
  }

  @override
  Future<Product> save(Product product) async {
    final box = await _box;
    final now = DateTime.now();

    if (product.id == null) {
      final id = _nextId(box);
      final saved = product.copyWith(
        id: id,
        createdAt: product.createdAt ?? now,
        updatedAt: now,
      );
      await box.put(id.toString(), saved.toMap());
      return saved;
    }

    final existing = box.get(product.id.toString());
    final createdAt = existing == null
        ? product.createdAt
        : _decode(existing).createdAt;

    final saved = product.copyWith(
      createdAt: createdAt ?? product.createdAt ?? now,
      updatedAt: now,
    );
    await box.put(product.id.toString(), saved.toMap());
    return saved;
  }

  @override
  Future<void> delete(int id) async {
    final box = await _box;
    await box.delete(id.toString());
  }

  @override
  Future<Product?> adjustQuantity(int id, int delta) async {
    final product = await getById(id);
    if (product == null) return null;
    final newQty = (product.quantity + delta).clamp(0, 1 << 31);
    return save(product.copyWith(quantity: newQty));
  }

  @override
  Future<int> countLowStock() async {
    final box = await _box;
    return box.values.map(_decode).where((p) => p.isLowStock).length;
  }

  int _nextId(Box box) {
    var max = 0;
    for (final key in box.keys) {
      final id = int.tryParse('$key');
      if (id != null && id > max) max = id;
    }
    return max + 1;
  }
}
