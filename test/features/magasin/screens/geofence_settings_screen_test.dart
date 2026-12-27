import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/magasin/l10n/magasin_strings.dart';
import 'package:panier_malin/features/magasin/models/store.dart';
import 'package:panier_malin/features/magasin/ports/stubs/stub_product_reader.dart';
import 'package:panier_malin/features/magasin/ports/stubs/stub_shopping_list_reader.dart';
import 'package:panier_malin/features/magasin/screens/geofence_settings_screen.dart';
import 'package:panier_malin/features/magasin/services/geofence_manager.dart';
import 'package:panier_malin/features/magasin/services/notification_permission.dart';
import 'package:panier_malin/features/magasin/services/store_service.dart';
import 'package:panier_malin/features/magasin/view_models/geofence_settings_view_model.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/store_service_test.dart';

class FakeNotificationPermission implements NotificationPermission {
  FakeNotificationPermission({this.granted = false, this.grantOnRequest = false});
  bool granted;
  final bool grantOnRequest;
  int requests = 0;

  @override
  Future<bool> isGranted() async => granted;

  @override
  Future<bool> request() async {
    requests++;
    return granted = granted || grantOnRequest;
  }
}

/// Aucun magasin : le GPS n'est jamais démarré, on compte seulement les
/// tentatives de démarrage des alertes.
class _CountingStoreService extends StoreService {
  _CountingStoreService(FakeStoreRepository repo)
    : super(
        storeRepository: repo,
        priceRepository: FakePriceRepository(repo),
        productReader: StubProductReader(),
        shoppingListReader: StubShoppingListReader(),
      );
  int starts = 0;

  @override
  Future<List<Store>> getStores(int userId, {String? query, StoreType? type}) async {
    starts++;
    return const [];
  }
}

void main() {
  const geolocator = MethodChannel('flutter.baseflow.com/geolocator');
  final calls = <String>[];

  setUp(() {
    calls.clear();
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(geolocator, (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'isLocationServiceEnabled' || 'openAppSettings' => true,
            'checkPermission' || 'requestPermission' => 2, // whileInUse
            _ => null,
          };
        });
  });

  Future<(_CountingStoreService, GeofenceSettingsViewModel)> pump(
    WidgetTester tester,
    FakeNotificationPermission permission, {
    required bool enabled,
  }) async {
    SharedPreferences.setMockInitialValues({'magasin_geofence_enabled': enabled});
    final service = _CountingStoreService(FakeStoreRepository());
    final vm = GeofenceSettingsViewModel(
      storeService: service,
      geofenceManager: GeofenceManager.instance,
      notificationPermission: permission,
    );
    addTearDown(vm.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: vm,
        child: const MaterialApp(home: GeofenceSettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return (service, vm);
  }

  testWidgets('activer les alertes demande l\'autorisation de notification', (tester) async {
    final permission = FakeNotificationPermission(grantOnRequest: true);
    await pump(tester, permission, enabled: false);
    expect(permission.requests, 0, reason: 'rien demandé avant l\'activation');

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(permission.requests, 1);
    expect(find.text(MagasinStrings.geofenceToggleOn), findsOneWidget);
    expect(find.text(MagasinStrings.geofenceNotifGranted), findsOneWidget);
  });

  testWidgets('notifications bloquées : signalé, « Autoriser » débloque', (tester) async {
    final permission = FakeNotificationPermission(grantOnRequest: true);
    await pump(tester, permission, enabled: true);
    expect(permission.requests, 0);
    expect(find.text(MagasinStrings.geofenceToggleOnBlocked), findsOneWidget);
    expect(find.text(MagasinStrings.geofenceToggleOn), findsNothing);

    await tester.tap(find.text(MagasinStrings.geofenceNotifAllow));
    await tester.pumpAndSettle();
    expect(find.text(MagasinStrings.geofenceToggleOn), findsOneWidget);
    expect(calls, isNot(contains('openAppSettings')));
  });

  testWidgets('refus définitif : ouvre les paramètres, relus au retour', (tester) async {
    final permission = FakeNotificationPermission();
    await pump(tester, permission, enabled: true);
    await tester.tap(find.text(MagasinStrings.geofenceNotifAllow));
    await tester.pumpAndSettle();
    expect(calls, contains('openAppSettings'));

    permission.granted = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text(MagasinStrings.geofenceNotifGranted), findsOneWidget);
  });

  testWidgets('au redémarrage, les alertes reprennent avec la localisation au premier plan', (tester) async {
    final (service, vm) = await pump(tester, FakeNotificationPermission(granted: true), enabled: true);
    expect(service.starts, 1);
    expect(vm.enabled, isTrue);
    expect(vm.permissionState, GeofencePermissionState.foregroundOnly);
    expect(calls, isNot(contains('requestPermission')), reason: 'aucune demande sans action de l\'utilisateur');
  });
}
