import 'package:flutter/foundation.dart';

import '../models/product.dart';
import '../models/product_recommendation.dart';
import '../repositories/product_repository.dart';
import '../services/ai_recommendation_service.dart';
import '../services/nfc_service.dart';
import '../services/open_food_facts_service.dart';

/// État global du module Produits & Stock.
class ProductsProvider extends ChangeNotifier {
  ProductsProvider({
    ProductRepository? repository,
    OpenFoodFactsService? offService,
    NfcService? nfcService,
    AiRecommendationService? aiService,
  })  : _repository = repository ?? ProductRepository(),
        _offService = offService ?? OpenFoodFactsService(),
        _nfcService = nfcService ?? NfcService(),
        _aiService = aiService ?? AiRecommendationService();

  final ProductRepository _repository;
  final OpenFoodFactsService _offService;
  final NfcService _nfcService;
  final AiRecommendationService _aiService;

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

  /// Génère des recommandations IA basées sur l'ensemble du stock.
  Future<AiRecommendationResult> getAiRecommendations({
    String? userPrompt,
    String? apiKey,
  }) async {
    final allProducts = await _repository.getAll();
    return _aiService.getRecommendations(
      products: allProducts,
      userPrompt: userPrompt,
      apiKey: apiKey,
    );
  }

  /// Applique une recommandation (réapprovisionne un produit existant ou crée un nouveau produit).
  Future<void> applyRecommendation(ProductRecommendation recommendation) async {
    final qty = recommendation.suggestedQuantity ?? 1;
    final existing = recommendation.existingProduct;
    if (existing != null && existing.id != null) {
      await adjustQuantity(existing, qty);
      return;
    }

    await save(
      Product(
        name: recommendation.title,
        category: recommendation.suggestedCategory,
        quantity: qty,
        minStock: 3,
        unit: recommendation.suggestedUnit,
        price: recommendation.estimatedPrice ?? 0,
        description: recommendation.reason,
      ),
    );
  }

  @override
  void dispose() {
    _offService.dispose();
    _aiService.dispose();
    super.dispose();
  }
}
