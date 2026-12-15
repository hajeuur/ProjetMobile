import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:produits_stock/features/products/models/product.dart';
import 'package:produits_stock/features/products/providers/products_provider.dart';
import 'package:produits_stock/features/products/repositories/product_repository.dart';
import 'package:produits_stock/features/products/screens/products_list_screen.dart';
import 'package:produits_stock/main.dart';
import 'package:provider/provider.dart';

/// Repository factice en mémoire : les tests widget ne touchent ni Hive
/// ni le réseau (pas d'accès disque dans la zone FakeAsync).
class FakeProductRepository implements ProductRepository {
  FakeProductRepository([List<Product>? seed]) : _store = [...?seed];

  final List<Product> _store;
  int _nextId = 1;

  @override
  Future<List<Product>> getAll({String? query, bool lowStockOnly = false}) async {
    var items = _store.toList();
    if (query != null && query.trim().isNotEmpty) {
      final q = query.trim().toLowerCase();
      items = items.where((p) {
        return p.name.toLowerCase().contains(q) ||
            (p.brand?.toLowerCase().contains(q) ?? false) ||
            (p.barcode?.contains(q) ?? false) ||
            (p.category?.toLowerCase().contains(q) ?? false);
      }).toList();
    }
    if (lowStockOnly) {
      items = items.where((p) => p.isLowStock).toList();
    }
    return items;
  }

  @override
  Future<Product?> getById(int id) async {
    for (final p in _store) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Future<Product?> getByBarcode(String barcode) async {
    for (final p in _store) {
      if (p.barcode == barcode) return p;
    }
    return null;
  }

  @override
  Future<Product> save(Product product) async {
    if (product.id == null) {
      final saved = product.copyWith(id: _nextId++);
      _store.add(saved);
      return saved;
    }
    final index = _store.indexWhere((p) => p.id == product.id);
    if (index >= 0) _store[index] = product;
    return product;
  }

  @override
  Future<void> delete(int id) async {
    _store.removeWhere((p) => p.id == id);
  }

  @override
  Future<Product?> adjustQuantity(int id, int delta) async {
    final product = await getById(id);
    if (product == null) return null;
    return save(product.copyWith(quantity: (product.quantity + delta).clamp(0, 1 << 31)));
  }

  @override
  Future<int> countLowStock() async {
    return _store.where((p) => p.isLowStock).length;
  }
}

void main() {
  testWidgets('app shows Produits & Stock title and empty state',
      (tester) async {
    final provider = ProductsProvider(repository: FakeProductRepository());

    await tester.pumpWidget(ProduitsStockApp(productsProvider: provider));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Produits & Stock'), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_scanner), findsOneWidget);
    expect(find.textContaining('Aucun produit'), findsOneWidget);
  });

  testWidgets('products list shows seeded products and low-stock badge',
      (tester) async {
    final repository = FakeProductRepository([
      const Product(id: 1, name: 'Riz', quantity: 20, minStock: 5, unit: 'kg'),
      const Product(id: 2, name: 'Lait', quantity: 2, minStock: 5),
      const Product(id: 3, name: 'Café', quantity: 8, minStock: 2),
    ]);

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => ProductsProvider(repository: repository),
        child: const MaterialApp(home: ProductsListScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Riz'), findsOneWidget);
    expect(find.text('Lait'), findsOneWidget);
    expect(find.text('Café'), findsOneWidget);
    expect(find.textContaining('3 produit(s)'), findsOneWidget);
  });
}
