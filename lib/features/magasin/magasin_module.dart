import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:sqflite/sqflite.dart';

import 'api/overpass_client.dart';
import 'data/repositories/price_repository.dart';
import 'data/repositories/store_repository.dart';
import 'ports/product_reader.dart';
import 'ports/shopping_list_reader.dart';
import 'ports/stubs/stub_product_reader.dart';
import 'ports/stubs/stub_shopping_list_reader.dart';
import 'services/geofence_manager.dart';
import 'services/store_service.dart';
import 'view_models/geofence_settings_view_model.dart';
import 'view_models/overpass_import_view_model.dart';
import 'view_models/store_list_view_model.dart';

/// Dependency-injection wiring for Gestion 4 « Magasins ».
///
/// Integration: pass real [ProductReader] (Gestion 2) and [ShoppingListReader]
/// (Gestion 5) implementations to [createService] when available; defaults to
/// in-memory stubs so the module works standalone.
class MagasinModule {
  MagasinModule._();

  static StoreService createService({
    required Database db,
    ProductReader? productReader,
    ShoppingListReader? shoppingListReader,
  }) => StoreService(
    storeRepository: StoreRepository(db),
    priceRepository: PriceRepository(db),
    productReader: productReader ?? StubProductReader(),
    shoppingListReader: shoppingListReader ?? StubShoppingListReader(),
  );

  /// Initialize the [GeofenceManager] singleton.
  ///
  /// Call once in [WidgetsBinding.addPostFrameCallback] or main() after
  /// [runApp], passing the real or stub [ShoppingListReader].
  static Future<void> initGeofenceManager({
    required ShoppingListReader shoppingListReader,
    StoreService? storeService,
    int userId = 1,
  }) => GeofenceManager.instance.init(
    shoppingListReader: shoppingListReader,
    userId: userId,
    onStoreVisit: storeService?.recordStoreVisit,
  );

  static List<SingleChildWidget> providers(
    StoreService service, {
    int userId = 1,
    OverpassClient? overpassClient,
  }) => [
    Provider<StoreService>.value(value: service),
    Provider<OverpassClient>.value(value: overpassClient ?? OverpassClient()),
    Provider<GeofenceManager>.value(value: GeofenceManager.instance),
    ChangeNotifierProvider<StoreListViewModel>(
      create: (_) => StoreListViewModel(storeService: service, userId: userId),
    ),
    ChangeNotifierProvider<OverpassImportViewModel>(
      create: (_) => OverpassImportViewModel(
        storeService: service,
        overpassClient: overpassClient ?? OverpassClient(),
        userId: userId,
      ),
    ),
    ChangeNotifierProvider<GeofenceSettingsViewModel>(
      create: (_) => GeofenceSettingsViewModel(
        storeService: service,
        userId: userId,
        geofenceManager: GeofenceManager.instance,
      ),
    ),
  ];
}
