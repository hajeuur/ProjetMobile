import 'dart:math';

/// Catégories d'aliments utilisées par PanierCaptcha.
///
/// NOTE : PanierCaptcha est une démo locale hors ligne et ne constitue pas
/// une véritable protection anti-bot de production.
enum CaptchaFoodCategory {
  vegetable('légume', 'légumes'),
  fruit('fruit', 'fruits'),
  dairy('produit laitier', 'produits laitiers'),
  drink('boisson', 'boissons');

  const CaptchaFoodCategory(this.singular, this.plural);

  final String singular;
  final String plural;

  String labelForCount(int count) => count > 1 ? plural : singular;
}

/// Élément alimentaire affiché dans la grille du captcha.
class CaptchaFoodItem {
  const CaptchaFoodItem({
    required this.id,
    required this.name,
    required this.emoji,
    required this.category,
  });

  final String id;
  final String name;
  final String emoji;
  final CaptchaFoodCategory category;
}

/// Défi généré localement pour PanierCaptcha (démo locale uniquement).
class CaptchaChallenge {
  const CaptchaChallenge({
    required this.id,
    required this.gridItems,
    required this.requirements,
    required this.instruction,
    required this.createdAt,
    required this.expiresAt,
  });

  final String id;
  final List<CaptchaFoodItem> gridItems;
  final Map<CaptchaFoodCategory, int> requirements;
  final String instruction;
  final DateTime createdAt;
  final DateTime expiresAt;

  /// Vérifie que la grille contient suffisamment d'aliments pour résoudre le défi.
  bool get isSolvable {
    if (requirements.isEmpty) return false;
    for (final entry in requirements.entries) {
      if (entry.value <= 0) return false;
      final available =
          gridItems.where((item) => item.category == entry.key).length;
      if (available < entry.value) return false;
    }
    return true;
  }

  /// Vérifie si la sélection exacte d'identifiants respecte la consigne.
  bool matchesSelection(Iterable<String> selectedItemIds) {
    final itemById = {for (final item in gridItems) item.id: item};
    final uniqueIds = selectedItemIds.toSet();
    final counts = <CaptchaFoodCategory, int>{};

    for (final id in uniqueIds) {
      final item = itemById[id];
      if (item == null) return false;
      counts[item.category] = (counts[item.category] ?? 0) + 1;
    }

    for (final category in CaptchaFoodCategory.values) {
      final expected = requirements[category] ?? 0;
      final actual = counts[category] ?? 0;
      if (actual != expected) return false;
    }
    return true;
  }
}

/// Générateur pur Dart de défis PanierCaptcha (démo locale uniquement).
class PanierCaptchaGenerator {
  PanierCaptchaGenerator({
    Random? random,
    DateTime Function()? clock,
    this.gridSize = 9,
    this.challengeTtl = const Duration(seconds: 30),
  })  : _random = random ?? Random.secure(),
        _clock = clock ?? DateTime.now;

  final Random _random;
  final DateTime Function() _clock;
  final int gridSize;
  final Duration challengeTtl;

  static const List<CaptchaFoodItem> catalog = [
    // Légumes
    CaptchaFoodItem(
      id: 'veg_carrot',
      name: 'Carotte',
      emoji: '🥕',
      category: CaptchaFoodCategory.vegetable,
    ),
    CaptchaFoodItem(
      id: 'veg_broccoli',
      name: 'Brocoli',
      emoji: '🥦',
      category: CaptchaFoodCategory.vegetable,
    ),
    CaptchaFoodItem(
      id: 'veg_eggplant',
      name: 'Aubergine',
      emoji: '🍆',
      category: CaptchaFoodCategory.vegetable,
    ),
    CaptchaFoodItem(
      id: 'veg_pepper',
      name: 'Poivron',
      emoji: '🫑',
      category: CaptchaFoodCategory.vegetable,
    ),
    CaptchaFoodItem(
      id: 'veg_corn',
      name: 'Maïs',
      emoji: '🌽',
      category: CaptchaFoodCategory.vegetable,
    ),
    CaptchaFoodItem(
      id: 'veg_cucumber',
      name: 'Concombre',
      emoji: '🥒',
      category: CaptchaFoodCategory.vegetable,
    ),
    // Fruits
    CaptchaFoodItem(
      id: 'fruit_apple',
      name: 'Pomme',
      emoji: '🍎',
      category: CaptchaFoodCategory.fruit,
    ),
    CaptchaFoodItem(
      id: 'fruit_banana',
      name: 'Banane',
      emoji: '🍌',
      category: CaptchaFoodCategory.fruit,
    ),
    CaptchaFoodItem(
      id: 'fruit_strawberry',
      name: 'Fraise',
      emoji: '🍓',
      category: CaptchaFoodCategory.fruit,
    ),
    CaptchaFoodItem(
      id: 'fruit_grapes',
      name: 'Raisin',
      emoji: '🍇',
      category: CaptchaFoodCategory.fruit,
    ),
    CaptchaFoodItem(
      id: 'fruit_orange',
      name: 'Orange',
      emoji: '🍊',
      category: CaptchaFoodCategory.fruit,
    ),
    CaptchaFoodItem(
      id: 'fruit_pear',
      name: 'Poire',
      emoji: '🍐',
      category: CaptchaFoodCategory.fruit,
    ),
    // Produits laitiers
    CaptchaFoodItem(
      id: 'dairy_cheese',
      name: 'Fromage',
      emoji: '🧀',
      category: CaptchaFoodCategory.dairy,
    ),
    CaptchaFoodItem(
      id: 'dairy_milk',
      name: 'Lait',
      emoji: '🥛',
      category: CaptchaFoodCategory.dairy,
    ),
    CaptchaFoodItem(
      id: 'dairy_butter',
      name: 'Beurre',
      emoji: '🧈',
      category: CaptchaFoodCategory.dairy,
    ),
    CaptchaFoodItem(
      id: 'dairy_icecream',
      name: 'Crème glacée',
      emoji: '🍨',
      category: CaptchaFoodCategory.dairy,
    ),
    // Boissons
    CaptchaFoodItem(
      id: 'drink_juice',
      name: 'Jus',
      emoji: '🧃',
      category: CaptchaFoodCategory.drink,
    ),
    CaptchaFoodItem(
      id: 'drink_coffee',
      name: 'Café',
      emoji: '☕',
      category: CaptchaFoodCategory.drink,
    ),
    CaptchaFoodItem(
      id: 'drink_tea',
      name: 'Thé',
      emoji: '🍵',
      category: CaptchaFoodCategory.drink,
    ),
    CaptchaFoodItem(
      id: 'drink_soda',
      name: 'Soda',
      emoji: '🥤',
      category: CaptchaFoodCategory.drink,
    ),
  ];

  CaptchaChallenge generate({String? id}) {
    final categories = CaptchaFoodCategory.values.toList()..shuffle(_random);
    final categoryCount = _random.nextInt(4) == 0 ? 1 : 2;
    final selectedCategories = categories.take(categoryCount).toList();

    final requirements = <CaptchaFoodCategory, int>{};
    for (final cat in selectedCategories) {
      final qty = categoryCount == 1
          ? 2 + _random.nextInt(2) // 2 ou 3
          : 1 + _random.nextInt(2); // 1 ou 2
      requirements[cat] = qty;
    }

    final chosen = <CaptchaFoodItem>[];
    final chosenIds = <String>{};

    // Garantit au moins le nombre requis d'éléments pour chaque catégorie demandée.
    for (final entry in requirements.entries) {
      final pool = catalog.where((item) => item.category == entry.key).toList()
        ..shuffle(_random);
      for (final item in pool.take(entry.value)) {
        chosen.add(item);
        chosenIds.add(item.id);
      }
    }

    // Complète le reste de la grille avec des distracteurs (priorité aux autres catégories).
    final otherCategoryPool = catalog
        .where(
          (item) =>
              !requirements.containsKey(item.category) &&
              !chosenIds.contains(item.id),
        )
        .toList()
      ..shuffle(_random);

    for (final item in otherCategoryPool) {
      if (chosen.length >= gridSize) break;
      chosen.add(item);
      chosenIds.add(item.id);
    }

    if (chosen.length < gridSize) {
      final remainingPool = catalog
          .where((item) => !chosenIds.contains(item.id))
          .toList()
        ..shuffle(_random);
      for (final item in remainingPool) {
        if (chosen.length >= gridSize) break;
        chosen.add(item);
        chosenIds.add(item.id);
      }
    }

    chosen.shuffle(_random);

    final now = _clock();
    final challengeId = id ?? _generateId();
    return CaptchaChallenge(
      id: challengeId,
      gridItems: List.unmodifiable(chosen),
      requirements: Map.unmodifiable(requirements),
      instruction: buildInstruction(requirements),
      createdAt: now,
      expiresAt: now.add(challengeTtl),
    );
  }

  String _generateId() {
    final bytes = List<int>.generate(8, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Construit la consigne lisible en français (ex. « Mettez 2 légumes et 1 fruit dans le panier »).
  static String buildInstruction(Map<CaptchaFoodCategory, int> requirements) {
    final parts = [
      for (final entry in requirements.entries)
        '${entry.value} ${entry.key.labelForCount(entry.value)}',
    ];
    if (parts.isEmpty) {
      return 'Mettez les aliments demandés dans le panier';
    }
    if (parts.length == 1) {
      return 'Mettez ${parts.first} dans le panier';
    }
    final allButLast = parts.sublist(0, parts.length - 1).join(', ');
    return 'Mettez $allButLast et ${parts.last} dans le panier';
  }
}
