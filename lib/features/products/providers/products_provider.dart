import 'package:flutter/foundation.dart';

import '../models/product.dart';
import '../repositories/product_repository.dart';
import '../services/nfc_service.dart';
import '../services/open_food_facts_service.dart';

/// État global du module Produits & Stock.
class ProductsProvider extends ChangeNotifier {
  ProductsProvider({
    ProductRepository? repository,
    OpenFoodFactsService? offService,
    NfcService? nfcService,
  })  : _repository = repository ?? ProductRepository(),
        _offService = offService ?? OpenFoodFactsService(),
        _nfcService = nfcService ?? NfcService();

  final ProductRepository _repository;
  final OpenFoodFactsService _offService;
  final NfcService _nfcService;

  List<Product> _products = const [];
  bool _loading = false;
  String? _error;
  String _query = '';
  bool _lowStockOnly = false;

  List<Product> get products => _products;
  bool get loading => _loading;
  String? get error => _error;
  String get query => _query;
  bool get lowStockOnly => _lowStockOnly;

  int get lowStockCount =>
      _products.where((p) => p.isLowStock).length;

  Future<void> load({String? query, bool? lowStockOnly}) async {
    _query = query ?? _query;
    _lowStockOnly = lowStockOnly ?? _lowStockOnly;
    _loading = true;
    _error = null;
    notifyListeners();

    try {
      _products = await _repository.getAll(
        query: _query,
        lowStockOnly: _lowStockOnly,
      );
    } catch (e) {
      _error = 'Erreur de chargement : $e';
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> setQuery(String query) => load(query: query);

  Future<void> setLowStockOnly(bool value) => load(lowStockOnly: value);

  Product? byId(int id) {
    for (final p in _products) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Recherche un produit par code-barres dans le stock local.
  Future<Product?> findByBarcode(String barcode) =>
      _repository.getByBarcode(barcode);

  /// Interroge Open Food Facts pour pré-remplir un produit scanné.
  /// Renvoie `null` si le code est inconnu d'OFF ou en cas d'erreur réseau.
  Future<Product?> lookupBarcode(String barcode) async {
    try {
      final result = await _offService.lookupByBarcode(barcode);
      return result.product;
    } catch (_) {
      return null;
    }
  }

  /// Lit une balise NFC (stub : à brancher sur flutter_nfc_kit).
  Future<NfcResult> readNfcTag() => _nfcService.readTag();

  Future<void> save(Product product) async {
    await _repository.save(product);
    await load();
  }

  Future<void> delete(Product product) async {
    if (product.id == null) return;
    await _repository.delete(product.id!);
    await load();
  }

  Future<void> adjustQuantity(Product product, int delta) async {
    if (product.id == null) return;
    await _repository.adjustQuantity(product.id!, delta);
    await load();
  }

  @override
  void dispose() {
    _offService.dispose();
    super.dispose();
  }
}
