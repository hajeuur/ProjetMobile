import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

/// Point d'accès unique à la base locale Hive.
///
/// La boîte `products` stocke un enregistrement par produit, indexé par son
/// identifiant sous forme de chaîne (`"1"`, `"2"`, ...).
class AppDatabase {
  AppDatabase._() : _productsBoxName = defaultProductsBoxName;

  /// Utilisé par les tests pour créer une instance indépendante.
  @visibleForTesting
  AppDatabase.test({String? boxName})
      : _productsBoxName = boxName ?? defaultProductsBoxName;

  static final AppDatabase instance = AppDatabase._();

  static const String defaultProductsBoxName = 'products';

  final String _productsBoxName;

  Box<Map>? _box;

  String get productsBoxName => _productsBoxName;

  Future<Box<Map>> get productsBox async {
    return _box ??= await _open();
  }

  Future<Box<Map>> _open() async {
    if (Hive.isBoxOpen(_productsBoxName)) {
      return Hive.box<Map>(_productsBoxName);
    }
    return Hive.openBox<Map>(_productsBoxName);
  }

  Future<void> close() async {
    await _box?.close();
    _box = null;
  }
}
