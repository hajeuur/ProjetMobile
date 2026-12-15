import 'package:hive_ce/hive.dart';

import '../../features/products/models/product.dart';
import '../../features/products/repositories/hive_product_repository.dart';

const String _metaBoxName = 'app_meta';
const String _seededKey = 'demo_seeded';

/// Produits de démonstration (mêmes lignes que le seed SQL d'origine).
const List<Product> demoProducts = [
  Product(
    name: 'Lait demi-écrémé 1L',
    barcode: '3017620422003',
    brand: 'Lactel',
    category: 'Crèmes et laits',
    quantity: 24,
    minStock: 6,
    unit: 'L',
    price: 1.450,
    description: 'Bouteille 1L',
  ),
  Product(
    name: 'Café moulu 250g',
    barcode: '3017620425004',
    brand: 'Lavazza',
    category: 'Cafés',
    quantity: 2,
    minStock: 5,
    unit: 'pcs',
    price: 8.900,
    description: 'Torréfaction moyenne',
  ),
  Product(
    name: 'Riz long grain 1kg',
    barcode: '6111000000017',
    brand: 'Casino',
    category: 'Céréales',
    quantity: 15,
    minStock: 4,
    unit: 'kg',
    price: 3.200,
  ),
  Product(
    name: "Huile d'olive 1L",
    barcode: '6111000000024',
    brand: 'Lesieur',
    category: 'Huiles',
    quantity: 8,
    minStock: 3,
    unit: 'L',
    price: 12.500,
    description: 'Vierge extra',
  ),
  Product(
    name: 'Eau minérale 1.5L',
    barcode: '5449000000996',
    brand: 'Cristaline',
    category: 'Eaux',
    quantity: 48,
    minStock: 12,
    unit: 'L',
    price: 0.750,
    description: 'Pack de 6',
  ),
];

/// Remplit la base Hive avec les produits de démo au tout premier lancement.
Future<void> seedDemoDataIfNeeded() async {
  final meta = await Hive.openBox(_metaBoxName);
  if (meta.get(_seededKey) == true) return;

  final repository = HiveProductRepository();
  if ((await repository.getAll()).isEmpty) {
    for (final product in demoProducts) {
      await repository.save(product);
    }
  }
  await meta.put(_seededKey, true);
}
