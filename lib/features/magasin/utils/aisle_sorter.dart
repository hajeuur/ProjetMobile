import '../models/store_aisle.dart';
import '../ports/product_reader.dart';
import '../ports/shopping_list_reader.dart';

/// Result entry pairing a [ShoppingItemSummary] with its matched [StoreAisle]
/// (or `null` if no aisle in the store matched).
class AisleSortedItem {
  const AisleSortedItem({required this.item, this.matchedAisle});

  final ShoppingItemSummary item;
  final StoreAisle? matchedAisle;
}

/// Pure-Dart sorter that orders shopping-list items according to a store's
/// aisle sequence (`store_aisles.sort_order`).
///
/// Matching order for each item:
/// 1. Direct match on `item.aisleHint` against store aisle names.
/// 2. Direct match on `product.defaultAisle` against store aisle names.
/// 3. Configurable [categoryAisleMap] lookup using `product.category` (or
///    `item.label` keywords) matched against store aisle names.
/// 4. Direct keyword overlap between `item.label` / `product.category` and
///    store aisle names.
///
/// Items in the same aisle preserve their original relative order (stable sort).
/// Unmatched items are placed at the end in their original relative order.
class AisleSorter {
  AisleSorter({Map<String, List<String>>? categoryAisleMap})
    : categoryAisleMap = categoryAisleMap ?? defaultCategoryAisleMap;

  /// Maps normalized category or keyword keys to candidate aisle-name keywords.
  final Map<String, List<String>> categoryAisleMap;

  /// Default French/Tunisian grocery category & keyword mapping.
  static const Map<String, List<String>> defaultCategoryAisleMap = {
    'produits laitiers': ['laitier', 'lait', 'cremerie', 'fromage', 'yaourt'],
    'boulangerie': ['boulangerie', 'pain', 'patisserie', 'viennoiserie'],
    'fruits & legumes': ['fruit', 'legume', 'primeur', 'maraicher'],
    'epicerie salee': ['epicerie salee', 'pates', 'riz', 'huile', 'condiment'],
    'epicerie sucree': ['epicerie sucree', 'sucre', 'biscuit', 'confiserie'],
    'condiments': ['condiment', 'huile', 'epice', 'sauce', 'harissa'],
    'conserves': ['conserve', 'thon', 'boite'],
    'boissons': ['boisson', 'eau', 'jus', 'soda', 'cafe', 'the'],
    'viandes & poissons': ['viande', 'boucherie', 'volaille', 'poisson'],
    'surgeles': ['surgele', 'glace'],
    'hygiene & entretien': ['hygiene', 'entretien', 'menage', 'droguerie'],
  };

  /// Sorts [items] according to [aisles]'s `sortOrder`.
  List<ShoppingItemSummary> sort({
    required List<ShoppingItemSummary> items,
    required List<StoreAisle> aisles,
    Map<int, ProductSummary> productsById = const {},
  }) => sortDetailed(
    items: items,
    aisles: aisles,
    productsById: productsById,
  ).map((entry) => entry.item).toList();

  /// Sorts [items] and retains the matched [StoreAisle] for each item.
  List<AisleSortedItem> sortDetailed({
    required List<ShoppingItemSummary> items,
    required List<StoreAisle> aisles,
    Map<int, ProductSummary> productsById = const {},
  }) {
    if (items.isEmpty) return const [];
    if (aisles.isEmpty) {
      return [for (final item in items) AisleSortedItem(item: item)];
    }

    final orderedAisles = [...aisles]
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final normalizedAisles = [
      for (var i = 0; i < orderedAisles.length; i++)
        _IndexedAisle(
          index: i,
          aisle: orderedAisles[i],
          normalizedName: normalize(orderedAisles[i].name),
        ),
    ];

    final indexed = <_SortableEntry>[];
    for (var originalIndex = 0; originalIndex < items.length; originalIndex++) {
      final item = items[originalIndex];
      final product = productsById[item.productId];
      final matched = _matchAisle(item, product, normalizedAisles);
      indexed.add(
        _SortableEntry(
          originalIndex: originalIndex,
          aisleIndex: matched?.index,
          result: AisleSortedItem(item: item, matchedAisle: matched?.aisle),
        ),
      );
    }

    indexed.sort((a, b) {
      final aIdx = a.aisleIndex;
      final bIdx = b.aisleIndex;
      if (aIdx == null && bIdx == null) {
        return a.originalIndex.compareTo(b.originalIndex);
      }
      if (aIdx == null) return 1;
      if (bIdx == null) return -1;
      final byAisle = aIdx.compareTo(bIdx);
      if (byAisle != 0) return byAisle;
      return a.originalIndex.compareTo(b.originalIndex);
    });

    return [for (final entry in indexed) entry.result];
  }

  _IndexedAisle? _matchAisle(
    ShoppingItemSummary item,
    ProductSummary? product,
    List<_IndexedAisle> aisles,
  ) {
    // 1. Explicit item aisleHint.
    final byHint = _findBestAisleForText(item.aisleHint, aisles);
    if (byHint != null) return byHint;

    // 2. Product defaultAisle.
    final byDefault = _findBestAisleForText(product?.defaultAisle, aisles);
    if (byDefault != null) return byDefault;

    // 3. Configurable category/keyword map using product category.
    if (product != null && product.category.trim().isNotEmpty) {
      final byCategoryMap = _findViaKeywordMap(product.category, aisles);
      if (byCategoryMap != null) return byCategoryMap;

      final byCategoryDirect = _findBestAisleForText(product.category, aisles);
      if (byCategoryDirect != null) return byCategoryDirect;
    }

    // 4. Configurable keyword map / direct match using item label.
    final byLabelMap = _findViaKeywordMap(item.label, aisles);
    if (byLabelMap != null) return byLabelMap;

    return _findBestAisleForText(item.label, aisles);
  }

  _IndexedAisle? _findViaKeywordMap(String text, List<_IndexedAisle> aisles) {
    final normText = normalize(text);
    if (normText.isEmpty) return null;

    for (final entry in categoryAisleMap.entries) {
      final normKey = normalize(entry.key);
      if (normKey.isEmpty) continue;
      if (normText == normKey || normText.contains(normKey)) {
        for (final keyword in entry.value) {
          final match = _findBestAisleForText(keyword, aisles);
          if (match != null) return match;
        }
      }
    }
    return null;
  }

  _IndexedAisle? _findBestAisleForText(
    String? text,
    List<_IndexedAisle> aisles,
  ) {
    if (text == null) return null;
    final norm = normalize(text);
    if (norm.isEmpty) return null;

    // Exact match first.
    for (final aisle in aisles) {
      if (aisle.normalizedName == norm) return aisle;
    }

    // Substring match (either direction, ignoring very short tokens).
    for (final aisle in aisles) {
      if (aisle.normalizedName.isEmpty) continue;
      if ((norm.length >= 3 && aisle.normalizedName.contains(norm)) ||
          (aisle.normalizedName.length >= 3 &&
              norm.contains(aisle.normalizedName))) {
        return aisle;
      }
    }

    // Token-level overlap for multi-word labels/aisles.
    final tokens = norm.split(' ').where((t) => t.length >= 3).toSet();
    if (tokens.isNotEmpty) {
      for (final aisle in aisles) {
        final aisleTokens = aisle.normalizedName
            .split(' ')
            .where((t) => t.length >= 3)
            .toSet();
        if (tokens.intersection(aisleTokens).isNotEmpty) {
          return aisle;
        }
      }
    }

    return null;
  }

  /// Lowercases, folds common French diacritics, and collapses punctuation/spaces.
  static String normalize(String input) {
    final lower = input.toLowerCase().trim();
    if (lower.isEmpty) return '';
    final buffer = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      final ch = lower[i];
      buffer.write(_foldChar(ch));
    }
    return buffer
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _foldChar(String ch) {
    switch (ch) {
      case 'à':
      case 'á':
      case 'â':
      case 'ä':
        return 'a';
      case 'ç':
        return 'c';
      case 'è':
      case 'é':
      case 'ê':
      case 'ë':
        return 'e';
      case 'î':
      case 'ï':
      case 'ì':
      case 'í':
        return 'i';
      case 'ô':
      case 'ö':
      case 'ò':
      case 'ó':
        return 'o';
      case 'ù':
      case 'û':
      case 'ü':
      case 'ú':
        return 'u';
      case 'ÿ':
        return 'y';
      default:
        return ch;
    }
  }
}

class _IndexedAisle {
  const _IndexedAisle({
    required this.index,
    required this.aisle,
    required this.normalizedName,
  });

  final int index;
  final StoreAisle aisle;
  final String normalizedName;
}

class _SortableEntry {
  const _SortableEntry({
    required this.originalIndex,
    required this.aisleIndex,
    required this.result,
  });

  final int originalIndex;
  final int? aisleIndex;
  final AisleSortedItem result;
}
