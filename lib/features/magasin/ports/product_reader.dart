/// Lightweight product summary exposed to Gestion 4 (read-only).
class ProductSummary {
  const ProductSummary({
    required this.id,
    required this.name,
    required this.category,
    this.defaultAisle,
    this.unit,
  });

  final int id;
  final String name;
  final String category;
  final String? defaultAisle;
  final String? unit;
}

/// Read-only port to Gestion 2 (Produits / Stock).
///
/// Implemented by [StubProductReader] until Gestion 2 delivers its real
/// adapter.
abstract class ProductReader {
  Future<ProductSummary?> getProductById(int id);
  Future<List<ProductSummary>> getProductsByIds(List<int> ids);
  Future<List<ProductSummary>> searchProducts(String query);
}
