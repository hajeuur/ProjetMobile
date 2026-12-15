import 'package:flutter_test/flutter_test.dart';
import 'package:produits_stock/features/products/models/product.dart';

void main() {
  group('Product', () {
    test('toMap/fromMap roundtrip preserves all fields', () {
      final now = DateTime(2026, 10, 11, 9, 30);
      final product = Product(
        id: 7,
        name: 'Lait demi-écrémé',
        barcode: '3017620422003',
        brand: 'Lactel',
        category: 'Crèmes et laits',
        quantity: 24,
        minStock: 6,
        unit: 'L',
        price: 1.45,
        imageUrl: 'https://images.example.com/1.jpg',
        description: 'Bouteille 1L',
        createdAt: now,
        updatedAt: now,
      );

      final restored = Product.fromMap(product.toMap());

      expect(restored.id, 7);
      expect(restored.name, 'Lait demi-écrémé');
      expect(restored.barcode, '3017620422003');
      expect(restored.brand, 'Lactel');
      expect(restored.quantity, 24);
      expect(restored.minStock, 6);
      expect(restored.unit, 'L');
      expect(restored.price, closeTo(1.45, 0.001));
      expect(restored.imageUrl, product.imageUrl);
      expect(restored.createdAt, now);
      expect(restored.updatedAt, now);
    });

    test('fromMap tolerates missing optional columns (defaults)', () {
      final product = Product.fromMap({
        'id': 1,
        'name': 'Pain',
        'quantity': 3,
        'min_stock': 1,
      });

      expect(product.unit, 'pcs');
      expect(product.price, 0);
      expect(product.barcode, isNull);
      expect(product.brand, isNull);
    });

    test('isLowStock is true when quantity <= minStock', () {
      const at = Product(name: 'A', quantity: 5, minStock: 5);
      const below = Product(name: 'B', quantity: 4, minStock: 5);
      const above = Product(name: 'C', quantity: 6, minStock: 5);

      expect(at.isLowStock, isTrue);
      expect(below.isLowStock, isTrue);
      expect(above.isLowStock, isFalse);
    });

    test('copyWith overrides only provided fields', () {
      const base = Product(name: 'Café', quantity: 10, minStock: 2);
      final updated = base.copyWith(quantity: 42);

      expect(updated.name, 'Café');
      expect(updated.minStock, 2);
      expect(updated.quantity, 42);
    });
  });
}
