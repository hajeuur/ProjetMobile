import '../shopping_list_reader.dart';

/// In-memory stub for [ShoppingListReader] providing a 6-item Tunisian
/// shopping list.
///
/// Used in standalone mode and tests until Gestion 5 delivers its real
/// implementation.
class StubShoppingListReader implements ShoppingListReader {
  StubShoppingListReader({List<ShoppingItemSummary>? items})
    : _items = items ?? defaultItems;

  final List<ShoppingItemSummary> _items;

  static const List<ShoppingItemSummary> defaultItems = [
    ShoppingItemSummary(
      id: 101,
      productId: 1,
      label: 'Lait demi-écrémé Délice 1L',
      quantity: 2,
      aisleHint: 'Produits laitiers',
    ),
    ShoppingItemSummary(
      id: 102,
      productId: 2,
      label: 'Pain baguette',
      quantity: 3,
      aisleHint: 'Boulangerie',
    ),
    ShoppingItemSummary(
      id: 103,
      productId: 3,
      label: 'Huile d\'olive extra vierge 1L',
      quantity: 1,
      aisleHint: 'Huiles & Condiments',
    ),
    ShoppingItemSummary(
      id: 104,
      productId: 4,
      label: 'Tomates fraîches (kg)',
      quantity: 1.5,
      aisleHint: 'Fruits & Légumes',
    ),
    ShoppingItemSummary(
      id: 105,
      productId: 5,
      label: 'Pâtes spaghetti Warda 500g',
      quantity: 2,
      aisleHint: 'Pâtes & Riz',
    ),
    ShoppingItemSummary(
      id: 106,
      productId: 7,
      label: 'Harissa du Cap Bon 135g',
      quantity: 1,
      aisleHint: 'Huiles & Condiments',
    ),
  ];

  @override
  Future<List<ShoppingItemSummary>> getActiveListItems(int userId) async =>
      _items.where((item) => !item.isChecked).toList();

  @override
  Future<int> getUncheckedItemCount(int userId) async =>
      _items.where((item) => !item.isChecked).length;
}
