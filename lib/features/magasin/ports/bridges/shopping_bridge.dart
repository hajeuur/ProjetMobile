import '../../../shopping/models/shopping_list.dart';
import '../../../shopping/services/shopping_service.dart';
import '../shopping_list_reader.dart';

/// Real [ShoppingListReader]: the active list of Gestion 5, read through
/// `ShoppingService` (never through its tables).
///
/// The service is read lazily because Gestion 5 itself needs Gestion 4's
/// stores: both services are created one after the other in `main.dart`.
class ShoppingServiceListReader implements ShoppingListReader {
  ShoppingServiceListReader(this._shopping);

  final ShoppingService Function() _shopping;

  /// `ShoppingService` only serves the logged-in user: nothing is returned for
  /// another account.
  @override
  Future<List<ShoppingItemSummary>> getActiveListItems(int userId) async {
    final shopping = _shopping();
    if (shopping.userId != userId) return const [];
    return [
      for (final i in await shopping.activeListItems())
        ShoppingItemSummary(
          id: i.id!,
          // No linked product: a negative id never matches a price, so the
          // item is reported as "without price" instead of being hidden.
          productId: i.productId ?? -i.id!,
          label: i.label,
          quantity: unitsOf(i),
          isChecked: i.checked,
          aisleHint: i.aisle,
        ),
    ];
  }

  @override
  Future<int> getUncheckedItemCount(int userId) async {
    final shopping = _shopping();
    return shopping.userId == userId ? shopping.pendingItemCount() : 0;
  }

  /// Number of articles to multiply by a unit price. Same rule as Gestion 5:
  /// "250 g" is one article, not 250.
  static double unitsOf(ShoppingItem item) {
    final q = item.quantity;
    if (q == null || q <= 0) return 1;
    const countUnits = {'', 'pièce', 'piece', 'pc', 'x'};
    return countUnits.contains((item.unit ?? '').toLowerCase()) ? q : 1;
  }
}
