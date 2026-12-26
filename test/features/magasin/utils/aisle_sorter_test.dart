import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/magasin/models/store_aisle.dart';
import 'package:panier_malin/features/magasin/ports/product_reader.dart';
import 'package:panier_malin/features/magasin/ports/shopping_list_reader.dart';
import 'package:panier_malin/features/magasin/utils/aisle_sorter.dart';

void main() {
  const aisles = [
    StoreAisle(id: 3, storeId: 1, name: 'Produits laitiers', sortOrder: 2),
    StoreAisle(id: 1, storeId: 1, name: 'Fruits & Légumes', sortOrder: 0),
    StoreAisle(id: 2, storeId: 1, name: 'Boulangerie', sortOrder: 1),
    StoreAisle(id: 4, storeId: 1, name: 'Huiles & Condiments', sortOrder: 3),
  ];

  group('AisleSorter', () {
    test('returns empty list when items is empty', () {
      final sorted = AisleSorter().sort(items: const [], aisles: aisles);
      expect(sorted, isEmpty);
    });

    test('preserves original order when store has no aisles', () {
      const items = [
        ShoppingItemSummary(id: 1, productId: 1, label: 'Lait', quantity: 1),
        ShoppingItemSummary(id: 2, productId: 2, label: 'Pain', quantity: 2),
      ];
      final sorted = AisleSorter().sort(items: items, aisles: const []);
      expect(sorted.map((i) => i.id).toList(), [1, 2]);
    });

    test('sorts by aisleHint following store sortOrder', () {
      const items = [
        ShoppingItemSummary(
          id: 1,
          productId: 10,
          label: 'Harissa',
          quantity: 1,
          aisleHint: 'Huiles & Condiments',
        ),
        ShoppingItemSummary(
          id: 2,
          productId: 11,
          label: 'Lait',
          quantity: 2,
          aisleHint: 'produits laitiers',
        ),
        ShoppingItemSummary(
          id: 3,
          productId: 12,
          label: 'Tomates',
          quantity: 1,
          aisleHint: 'Fruits et Legumes',
        ),
        ShoppingItemSummary(
          id: 4,
          productId: 13,
          label: 'Baguette',
          quantity: 3,
          aisleHint: 'Boulangerie',
        ),
      ];

      final sorted = AisleSorter().sort(items: items, aisles: aisles);
      expect(sorted.map((i) => i.id).toList(), [3, 4, 2, 1]);
    });

    test(
      'matches via product category & configurable map when hint absent',
      () {
        const items = [
          ShoppingItemSummary(
            id: 1,
            productId: 100,
            label: 'Fromage blanc',
            quantity: 1,
          ),
          ShoppingItemSummary(
            id: 2,
            productId: 101,
            label: 'Croissant',
            quantity: 4,
          ),
          ShoppingItemSummary(
            id: 3,
            productId: 102,
            label: 'Pommes',
            quantity: 2,
          ),
        ];
        const products = {
          100: ProductSummary(
            id: 100,
            name: 'Fromage blanc',
            category: 'Produits laitiers',
          ),
          101: ProductSummary(
            id: 101,
            name: 'Croissant',
            category: 'Boulangerie',
          ),
          102: ProductSummary(
            id: 102,
            name: 'Pommes',
            category: 'Fruits & Légumes',
          ),
        };

        final sorted = AisleSorter().sort(
          items: items,
          aisles: aisles,
          productsById: products,
        );
        expect(sorted.map((i) => i.id).toList(), [3, 2, 1]);
      },
    );

    test('supports custom configurable categoryAisleMap', () {
      const storeAisles = [
        StoreAisle(id: 1, storeId: 1, name: 'Rayon Frais', sortOrder: 0),
        StoreAisle(id: 2, storeId: 1, name: 'Rayon Sec', sortOrder: 1),
      ];
      const items = [
        ShoppingItemSummary(id: 1, productId: 1, label: 'Pâtes', quantity: 1),
        ShoppingItemSummary(id: 2, productId: 2, label: 'Yaourt', quantity: 1),
      ];
      const products = {
        1: ProductSummary(id: 1, name: 'Pâtes', category: 'sec'),
        2: ProductSummary(id: 2, name: 'Yaourt', category: 'frais'),
      };

      final sorter = AisleSorter(
        categoryAisleMap: const {
          'frais': ['rayon frais'],
          'sec': ['rayon sec'],
        },
      );

      final sorted = sorter.sort(
        items: items,
        aisles: storeAisles,
        productsById: products,
      );
      expect(sorted.map((i) => i.id).toList(), [2, 1]);
    });

    test('is stable within the same aisle and puts unmatched items last', () {
      const items = [
        ShoppingItemSummary(id: 1, productId: 1, label: 'Pile AA', quantity: 2),
        ShoppingItemSummary(
          id: 2,
          productId: 2,
          label: 'Lait UHT',
          quantity: 1,
          aisleHint: 'Produits laitiers',
        ),
        ShoppingItemSummary(
          id: 3,
          productId: 3,
          label: 'Ampoule LED',
          quantity: 1,
        ),
        ShoppingItemSummary(
          id: 4,
          productId: 4,
          label: 'Yaourt nature',
          quantity: 4,
          aisleHint: 'Produits laitiers',
        ),
        ShoppingItemSummary(
          id: 5,
          productId: 5,
          label: 'Bananes',
          quantity: 1,
          aisleHint: 'Fruits & Légumes',
        ),
      ];

      final detailed = AisleSorter().sortDetailed(items: items, aisles: aisles);
      expect(detailed.map((e) => e.item.id).toList(), [5, 2, 4, 1, 3]);
      expect(detailed[0].matchedAisle?.name, 'Fruits & Légumes');
      expect(detailed[1].matchedAisle?.name, 'Produits laitiers');
      expect(detailed[2].matchedAisle?.name, 'Produits laitiers');
      expect(detailed[3].matchedAisle, isNull);
      expect(detailed[4].matchedAisle, isNull);
    });

    test(
      'respects matching priority: aisleHint > defaultAisle > category > label',
      () {
        const items = [
          ShoppingItemSummary(
            id: 1,
            productId: 1,
            label: 'Tomates',
            quantity: 1,
            aisleHint: 'Huiles & Condiments',
          ),
          ShoppingItemSummary(
            id: 2,
            productId: 2,
            label: 'Tomates',
            quantity: 1,
          ),
        ];
        const products = {
          1: ProductSummary(
            id: 1,
            name: 'Tomates',
            category: 'Fruits & Légumes',
            defaultAisle: 'Boulangerie',
          ),
          2: ProductSummary(
            id: 2,
            name: 'Tomates',
            category: 'Fruits & Légumes',
            defaultAisle: 'Boulangerie',
          ),
        };

        final detailed = AisleSorter().sortDetailed(
          items: items,
          aisles: aisles,
          productsById: products,
        );
        expect(detailed[0].item.id, 2);
        expect(detailed[0].matchedAisle?.name, 'Boulangerie');
        expect(detailed[1].item.id, 1);
        expect(detailed[1].matchedAisle?.name, 'Huiles & Condiments');
      },
    );

    test('matches multi-word labels via token overlap', () {
      const storeAisles = [
        StoreAisle(
          id: 1,
          storeId: 1,
          name: 'Boulangerie Artisanale',
          sortOrder: 0,
        ),
        StoreAisle(id: 2, storeId: 1, name: 'Rayon Beauté', sortOrder: 1),
      ];
      const items = [
        ShoppingItemSummary(id: 1, productId: 1, label: 'Pile AA', quantity: 1),
        ShoppingItemSummary(
          id: 2,
          productId: 2,
          label: 'Farine artisanale',
          quantity: 1,
        ),
      ];

      final detailed = AisleSorter().sortDetailed(
        items: items,
        aisles: storeAisles,
      );
      expect(detailed[0].item.id, 2);
      expect(detailed[0].matchedAisle?.name, 'Boulangerie Artisanale');
      expect(detailed[1].item.id, 1);
      expect(detailed[1].matchedAisle, isNull);
    });

    test('ignores short (< 3 chars) tokens in substring matching', () {
      const storeAisles = [
        StoreAisle(id: 1, storeId: 1, name: 'Rayon de Beauté', sortOrder: 0),
      ];
      const items = [
        ShoppingItemSummary(id: 1, productId: 1, label: 'de', quantity: 1),
      ];

      final detailed = AisleSorter().sortDetailed(
        items: items,
        aisles: storeAisles,
      );
      expect(detailed.single.matchedAisle, isNull);
    });

    test('normalizes French diacritics and punctuation', () {
      expect(
        AisleSorter.normalize('  Fruits & Légumes — À la carte!  '),
        'fruits legumes a la carte',
      );
      expect(AisleSorter.normalize('   '), '');
    });
  });
}
