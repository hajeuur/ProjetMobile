import '../../../core/config/app_config.dart';
import '../models/product.dart';
import 'api_product_repository.dart';
import 'hive_product_repository.dart';

/// Contrat du dépôt de données `products`.
/// Deux implémentations : Hive locale (par défaut), ou API PHP/WAMP.
abstract class ProductRepository {
  /// Implémentation par défaut selon [AppConfig].
  factory ProductRepository() => AppConfig.useWampApi
      ? ApiProductRepository(baseUrl: AppConfig.apiBaseUrl)
      : HiveProductRepository();

  Future<List<Product>> getAll({String? query, bool lowStockOnly = false});

  Future<Product?> getById(int id);

  Future<Product?> getByBarcode(String barcode);

  /// Crée ou met à jour selon la présence de `id`. Retourne l'entité persistée.
  Future<Product> save(Product product);

  Future<void> delete(int id);

  /// Ajuste le stock (+/- delta, jamais en dessous de 0).
  Future<Product?> adjustQuantity(int id, int delta);

  Future<int> countLowStock();
}
