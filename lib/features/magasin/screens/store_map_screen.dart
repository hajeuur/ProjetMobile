import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../models/store.dart';
import '../view_models/store_map_view_model.dart';
import 'store_detail_screen.dart';
import 'widgets/store_form_dialog.dart';

/// Screen 2 — OpenStreetMap view of stores using `flutter_map`.
///
/// Long-pressing anywhere on the map opens [StoreFormDialog] prefilled with
/// the tapped coordinates to add a new store.
class StoreMapScreen extends StatefulWidget {
  const StoreMapScreen({super.key});

  @override
  State<StoreMapScreen> createState() => _StoreMapScreenState();
}

class _StoreMapScreenState extends State<StoreMapScreen> {
  static const LatLng _defaultCenter = LatLng(36.8065, 10.1815); // Tunis

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<StoreMapViewModel>().loadStores();
      }
    });
  }

  Future<void> _onLongPress(StoreMapViewModel vm, LatLng point) async {
    final created = await StoreFormDialog.show(
      context,
      initialLatitude: point.latitude,
      initialLongitude: point.longitude,
      userId: vm.userId,
    );
    if (created != null && mounted) {
      await vm.createStoreFromMap(created);
    }
  }

  Future<void> _openDetail(StoreMapViewModel vm, Store store) async {
    if (store.id == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            StoreDetailScreen(storeId: store.id!, userId: vm.userId),
      ),
    );
    if (mounted) {
      await vm.loadStores();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<StoreMapViewModel>();
    final theme = Theme.of(context);
    final initialCenter = vm.stores.isNotEmpty
        ? LatLng(vm.stores.first.latitude, vm.stores.first.longitude)
        : _defaultCenter;

    return Scaffold(
      appBar: AppBar(title: const Text(MagasinStrings.mapTitle)),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: 13,
              onTap: (_, _) => vm.selectStore(null),
              onLongPress: (_, latLng) => _onLongPress(vm, latLng),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'tn.paniermalin.panier_malin',
              ),
              MarkerLayer(
                markers: vm.stores
                    .map(
                      (store) => Marker(
                        point: LatLng(store.latitude, store.longitude),
                        width: 44,
                        height: 44,
                        child: GestureDetector(
                          onTap: () => vm.selectStore(store),
                          child: Icon(
                            Icons.location_on,
                            size: 38,
                            color: vm.selectedStore?.id == store.id
                                ? theme.colorScheme.tertiary
                                : theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: Card(
              color: theme.colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.touch_app_outlined,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        MagasinStrings.mapLongPressHint,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (vm.isLoading)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(),
            ),
          if (vm.selectedStore != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              vm.selectedStore!.name,
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              MagasinStrings.storeTypeLabel(
                                vm.selectedStore!.type,
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            if (vm.selectedStore!.address != null &&
                                vm.selectedStore!.address!.isNotEmpty)
                              Text(
                                vm.selectedStore!.address!,
                                style: theme.textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                      FilledButton(
                        onPressed: () => _openDetail(vm, vm.selectedStore!),
                        child: const Text(MagasinStrings.mapOpenDetails),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
