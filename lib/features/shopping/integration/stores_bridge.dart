import '../../magasin/models/store.dart';
import '../../magasin/models/store_price.dart';
import '../../magasin/services/store_service.dart';
import '../logic/categories.dart';
import '../logic/text_similarity.dart';
import 'gateways.dart';

/// Implémentation réelle du `StoreGateway` attendu par la gestion 5 : magasins,
/// rayons et relevés de prix de la gestion 4, pour le compte connecté.
class MagasinStoreGateway implements StoreGateway {
  MagasinStoreGateway(this.service, this.currentUserId);

  final StoreService service;
  final int Function() currentUserId;

  @override
  Future<List<StoreRef>> stores() async => [
        for (final s in await service.getStores(currentUserId()))
          StoreRef(
            id: s.id!,
            name: s.name,
            type: switch (s.type) {
              StoreType.supermarket => 'supermarché',
              StoreType.grocery => 'épicerie',
              StoreType.market => 'marché',
            },
            aisles: [for (final a in await service.getAisleOrder(s.id!)) aisleName(a.name)],
            // osmType (NODE, WAY…) n'est pas conservé par la gestion 4 : le
            // partage Open Prices se fait donc sans localisation.
            osmId: int.tryParse(s.osmId ?? ''),
          ),
      ];

  /// « Fruits & Légumes » → « Fruits et légumes » : même nom que la catégorie
  /// de la gestion 5, pour que le tri par rayon les reconnaisse.
  static String aisleName(String name) {
    String key(String s) => normalize(s).split(' ').where((w) => w != 'et').join(' ');
    for (final c in kCategories) {
      if (key(c) == key(name)) return c;
    }
    return name;
  }

  /// Une ligne sans produit reconnu est ignorée : un relevé de prix de la
  /// gestion 4 est toujours rattaché à un produit.
  @override
  Future<void> recordPaidPrices(int storeId, DateTime date, List<PaidPrice> prices) async {
    if (await service.getStoreById(storeId, currentUserId()) == null) return;
    for (final p in prices) {
      if (p.productId == null) continue;
      await service.recordPrice(StorePrice(
        storeId: storeId,
        productId: p.productId!,
        price: p.unitPrice,
        recordedAt: date.toIso8601String(),
      ));
    }
  }
}
