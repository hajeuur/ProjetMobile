import '../product_reader.dart';

/// In-memory stub for [ProductReader] with common Tunisian grocery products.
///
/// Used in standalone mode and tests until Gestion 2 delivers its real
/// implementation.
class StubProductReader implements ProductReader {
  StubProductReader({List<ProductSummary>? products})
    : _products = products ?? defaultProducts;

  final List<ProductSummary> _products;

  static const List<ProductSummary> defaultProducts = [
    ProductSummary(
      id: 1,
      name: 'Lait demi-écrémé Délice 1L',
      category: 'Produits laitiers',
      defaultAisle: 'Produits laitiers',
      unit: 'L',
    ),
    ProductSummary(
      id: 2,
      name: 'Pain baguette',
      category: 'Boulangerie',
      defaultAisle: 'Boulangerie',
      unit: 'pièce',
    ),
    ProductSummary(
      id: 3,
      name: 'Huile d\'olive extra vierge 1L',
      category: 'Épicerie salée',
      defaultAisle: 'Huiles & Condiments',
      unit: 'L',
    ),
    ProductSummary(
      id: 4,
      name: 'Tomates fraîches',
      category: 'Fruits & Légumes',
      defaultAisle: 'Fruits & Légumes',
      unit: 'kg',
    ),
    ProductSummary(
      id: 5,
      name: 'Pâtes spaghetti Warda 500g',
      category: 'Épicerie salée',
      defaultAisle: 'Pâtes & Riz',
      unit: 'paquet',
    ),
    ProductSummary(
      id: 6,
      name: 'Sucre blanc 1kg',
      category: 'Épicerie sucrée',
      defaultAisle: 'Épicerie sucrée',
      unit: 'kg',
    ),
    ProductSummary(
      id: 7,
      name: 'Harissa du Cap Bon 135g',
      category: 'Condiments',
      defaultAisle: 'Huiles & Condiments',
      unit: 'boîte',
    ),
    ProductSummary(
      id: 8,
      name: 'Thon entier à l\'huile 160g',
      category: 'Conserves',
      defaultAisle: 'Conserves',
      unit: 'boîte',
    ),
  ];

  @override
  Future<ProductSummary?> getProductById(int id) async {
    for (final product in _products) {
      if (product.id == id) return product;
    }
    return null;
  }

  @override
  Future<List<ProductSummary>> getProductsByIds(List<int> ids) async {
    final idSet = ids.toSet();
    return _products.where((p) => idSet.contains(p.id)).toList();
  }

  @override
  Future<List<ProductSummary>> searchProducts(String query) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return List.unmodifiable(_products);
    return _products
        .where(
          (p) =>
              p.name.toLowerCase().contains(normalized) ||
              p.category.toLowerCase().contains(normalized),
        )
        .toList();
  }
}
