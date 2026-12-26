import '../models/store.dart';
import '../models/store_price.dart';
import '../services/store_service.dart';

/// Seeds realistic Tunisian neighborhood stores, aisles, and price history
/// when [userId] has no stores yet, so the app is immediately testable.
Future<void> seedDemoStoresIfEmpty(StoreService service, int userId) async {
  final existing = await service.getStores(userId);
  if (existing.isNotEmpty) return;

  final now = DateTime.now();
  String isoDaysAgo(int days) =>
      now.subtract(Duration(days: days)).toIso8601String();

  final carrefour = await service.createStore(
    Store(
      userId: userId,
      name: 'Carrefour La Marsa',
      type: StoreType.supermarket,
      latitude: 36.8782,
      longitude: 10.3247,
      address: 'Route de la Marsa, Tunis',
      openingHours: '08:30 - 22:00',
      notificationRadiusM: 250,
      isFavorite: true,
      visitCount: 5,
      createdAt: isoDaysAgo(30),
    ),
  );

  final monoprix = await service.createStore(
    Store(
      userId: userId,
      name: 'Monoprix El Menzah 6',
      type: StoreType.supermarket,
      latitude: 36.8495,
      longitude: 10.1712,
      address: 'Avenue Othman Ibn Affane, El Menzah 6',
      openingHours: '08:00 - 21:30',
      notificationRadiusM: 200,
      visitCount: 3,
      createdAt: isoDaysAgo(25),
    ),
  );

  final aziza = await service.createStore(
    Store(
      userId: userId,
      name: 'Aziza Lafayette',
      type: StoreType.grocery,
      latitude: 36.8115,
      longitude: 10.1795,
      address: 'Rue de Palestine, Lafayette, Tunis',
      openingHours: '07:30 - 21:00',
      notificationRadiusM: 150,
      visitCount: 7,
      createdAt: isoDaysAgo(20),
    ),
  );

  final marche = await service.createStore(
    Store(
      userId: userId,
      name: 'Marché Central de Tunis',
      type: StoreType.market,
      latitude: 36.7986,
      longitude: 10.1770,
      address: 'Rue d\'Allemagne, Tunis',
      openingHours: '06:30 - 15:00',
      notificationRadiusM: 200,
      visitCount: 2,
      createdAt: isoDaysAgo(15),
    ),
  );

  // Aisles for Carrefour & Monoprix.
  for (final storeId in [carrefour.id!, monoprix.id!]) {
    for (final aisle in const [
      'Fruits & Légumes',
      'Boulangerie',
      'Produits laitiers',
      'Pâtes & Riz',
      'Huiles & Condiments',
    ]) {
      await service.addAisle(storeId, aisle);
    }
  }

  // Prices in DT (TND, 3 decimals), including chronological history for Stats
  // and intentional gaps so BasketComparator demonstrates estimations.
  final prices = <StorePrice>[
    // Carrefour La Marsa
    StorePrice(
      storeId: carrefour.id!,
      productId: 1,
      price: 1.380,
      recordedAt: isoDaysAgo(20),
    ),
    StorePrice(
      storeId: carrefour.id!,
      productId: 1,
      price: 1.420,
      recordedAt: isoDaysAgo(2),
    ),
    StorePrice(
      storeId: carrefour.id!,
      productId: 2,
      price: 0.250,
      recordedAt: isoDaysAgo(2),
    ),
    StorePrice(
      storeId: carrefour.id!,
      productId: 3,
      price: 22.900,
      recordedAt: isoDaysAgo(14),
    ),
    StorePrice(
      storeId: carrefour.id!,
      productId: 3,
      price: 23.500,
      recordedAt: isoDaysAgo(1),
    ),
    StorePrice(
      storeId: carrefour.id!,
      productId: 4,
      price: 2.800,
      recordedAt: isoDaysAgo(1),
    ),
    StorePrice(
      storeId: carrefour.id!,
      productId: 5,
      price: 0.980,
      recordedAt: isoDaysAgo(3),
    ),
    StorePrice(
      storeId: carrefour.id!,
      productId: 7,
      price: 2.150,
      recordedAt: isoDaysAgo(3),
    ),

    // Monoprix El Menzah 6 (missing product 3 -> triggers estimation)
    StorePrice(
      storeId: monoprix.id!,
      productId: 1,
      price: 1.400,
      recordedAt: isoDaysAgo(10),
    ),
    StorePrice(
      storeId: monoprix.id!,
      productId: 1,
      price: 1.450,
      recordedAt: isoDaysAgo(1),
    ),
    StorePrice(
      storeId: monoprix.id!,
      productId: 2,
      price: 0.250,
      recordedAt: isoDaysAgo(1),
    ),
    StorePrice(
      storeId: monoprix.id!,
      productId: 4,
      price: 3.100,
      recordedAt: isoDaysAgo(2),
    ),
    StorePrice(
      storeId: monoprix.id!,
      productId: 5,
      price: 1.050,
      recordedAt: isoDaysAgo(2),
    ),
    StorePrice(
      storeId: monoprix.id!,
      productId: 7,
      price: 2.250,
      recordedAt: isoDaysAgo(2),
    ),

    // Aziza Lafayette (cheapest overall on dry goods)
    StorePrice(
      storeId: aziza.id!,
      productId: 1,
      price: 1.350,
      recordedAt: isoDaysAgo(12),
    ),
    StorePrice(
      storeId: aziza.id!,
      productId: 1,
      price: 1.360,
      recordedAt: isoDaysAgo(1),
    ),
    StorePrice(
      storeId: aziza.id!,
      productId: 2,
      price: 0.220,
      recordedAt: isoDaysAgo(1),
    ),
    StorePrice(
      storeId: aziza.id!,
      productId: 3,
      price: 21.800,
      recordedAt: isoDaysAgo(2),
    ),
    StorePrice(
      storeId: aziza.id!,
      productId: 4,
      price: 2.600,
      recordedAt: isoDaysAgo(1),
    ),
    StorePrice(
      storeId: aziza.id!,
      productId: 5,
      price: 0.890,
      recordedAt: isoDaysAgo(2),
    ),
    StorePrice(
      storeId: aziza.id!,
      productId: 7,
      price: 1.950,
      recordedAt: isoDaysAgo(2),
    ),

    // Marché Central de Tunis (fresh produce, missing dry goods)
    StorePrice(
      storeId: marche.id!,
      productId: 4,
      price: 1.900,
      recordedAt: isoDaysAgo(1),
    ),
    StorePrice(
      storeId: marche.id!,
      productId: 3,
      price: 20.500,
      recordedAt: isoDaysAgo(3),
    ),
  ];

  for (final p in prices) {
    await service.recordPrice(p);
  }
}
