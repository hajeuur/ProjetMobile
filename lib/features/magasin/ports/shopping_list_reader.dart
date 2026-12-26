/// Lightweight shopping-list item exposed to Gestion 4 (read-only).
class ShoppingItemSummary {
  const ShoppingItemSummary({
    required this.id,
    required this.productId,
    required this.label,
    required this.quantity,
    this.isChecked = false,
    this.aisleHint,
  });

  final int id;
  final int productId;
  final String label;
  final double quantity;
  final bool isChecked;
  final String? aisleHint;

  ShoppingItemSummary copyWith({
    int? id,
    int? productId,
    String? label,
    double? quantity,
    bool? isChecked,
    String? aisleHint,
  }) => ShoppingItemSummary(
    id: id ?? this.id,
    productId: productId ?? this.productId,
    label: label ?? this.label,
    quantity: quantity ?? this.quantity,
    isChecked: isChecked ?? this.isChecked,
    aisleHint: aisleHint ?? this.aisleHint,
  );
}

/// Read-only port to Gestion 5 (Liste de courses).
///
/// Implemented by [StubShoppingListReader] until Gestion 5 delivers its real
/// adapter.
abstract class ShoppingListReader {
  Future<List<ShoppingItemSummary>> getActiveListItems(int userId);
  Future<int> getUncheckedItemCount(int userId);
}
