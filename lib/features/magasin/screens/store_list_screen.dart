import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../api/overpass_client.dart';
import '../l10n/magasin_strings.dart';
import '../models/store.dart';
import '../services/store_service.dart';
import '../view_models/geofence_settings_view_model.dart';
import '../view_models/overpass_import_view_model.dart';
import '../view_models/store_list_view_model.dart';
import '../view_models/store_map_view_model.dart';
import 'basket_comparator_screen.dart';
import 'compass_screen.dart';
import 'geofence_settings_screen.dart';
import 'overpass_import_screen.dart';
import 'stats_screen.dart';
import 'store_detail_screen.dart';
import 'store_map_screen.dart';
import 'widgets/store_form_dialog.dart';

/// Screen 1 — List of user's registered stores with search, type filter,
/// favorite toggle, and CRUD actions.
class StoreListScreen extends StatefulWidget {
  const StoreListScreen({super.key, this.autoLoad = true});

  final bool autoLoad;

  @override
  State<StoreListScreen> createState() => _StoreListScreenState();
}

class _StoreListScreenState extends State<StoreListScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.autoLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<StoreListViewModel>().loadStores();
        }
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  IconData _iconForType(StoreType type) {
    switch (type) {
      case StoreType.supermarket:
        return Icons.store;
      case StoreType.grocery:
        return Icons.local_grocery_store;
      case StoreType.market:
        return Icons.storefront;
    }
  }

  Future<void> _refreshGeofencesIfPresent() async {
    try {
      await context.read<GeofenceSettingsViewModel>().refreshGeofences();
    } on ProviderNotFoundException {
      // Optional in isolated widget tests.
    }
  }

  Future<void> _onAddStore(StoreListViewModel vm) async {
    final created = await StoreFormDialog.show(context, userId: vm.userId);
    if (created != null && mounted) {
      await vm.createStore(created);
      // Re-register geofences for the new store.
      if (mounted) {
        await _refreshGeofencesIfPresent();
      }
    }
  }

  Future<void> _onDeleteStore(StoreListViewModel vm, Store store) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(MagasinStrings.deleteStoreTitle),
        content: Text(MagasinStrings.deleteStoreConfirm(store.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(MagasinStrings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(MagasinStrings.delete),
          ),
        ],
      ),
    );
    if (confirmed == true && store.id != null && mounted) {
      final ok = await vm.deleteStore(store.id!);
      if (ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(MagasinStrings.storeDeleted)),
        );
        // Re-register geofences to remove the deleted store.
        await _refreshGeofencesIfPresent();
      }
    }
  }

  Future<void> _openMap(StoreListViewModel listVm) async {
    final service = context.read<StoreService>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider(
          create: (_) =>
              StoreMapViewModel(storeService: service, userId: listVm.userId),
          child: const StoreMapScreen(),
        ),
      ),
    );
    if (mounted) {
      await listVm.loadStores();
    }
  }

  Future<void> _openOverpassImport(StoreListViewModel listVm) async {
    final service = context.read<StoreService>();
    final client = OverpassClient();
    final imported = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider(
          create: (_) => OverpassImportViewModel(
            storeService: service,
            overpassClient: client,
            userId: listVm.userId,
          ),
          child: const OverpassImportScreen(
            // Default position: Tunis city centre — replaced by real GPS in P6.
            userLat: 36.8065,
            userLon: 10.1815,
          ),
        ),
      ),
    );
    if (imported == true && mounted) {
      await listVm.loadStores();
      // Re-register geofences in case new stores were added.
      if (mounted) {
        await _refreshGeofencesIfPresent();
      }
    }
  }

  Future<void> _openGeofenceSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const GeofenceSettingsScreen()),
    );
  }

  Future<void> _openCompass(StoreListViewModel listVm) async {
    final service = context.read<StoreService>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CompassScreen(
          userId: listVm.userId,
          mostProfitableResolver: (_) =>
              service.findMostProfitableStore(listVm.userId),
        ),
      ),
    );
  }

  Future<void> _openComparator(StoreListViewModel listVm) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BasketComparatorScreen(userId: listVm.userId),
      ),
    );
  }

  Future<void> _openStats(StoreListViewModel listVm) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => StatsScreen(userId: listVm.userId)),
    );
  }

  Future<void> _openDetail(StoreListViewModel listVm, Store store) async {
    if (store.id == null) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            StoreDetailScreen(storeId: store.id!, userId: listVm.userId),
      ),
    );
    if (mounted) {
      await listVm.loadStores();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<StoreListViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(MagasinStrings.appTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.map_outlined),
            tooltip: MagasinStrings.openMapTooltip,
            onPressed: () => _openMap(vm),
          ),
          IconButton(
            icon: const Icon(Icons.shopping_basket_outlined),
            tooltip: MagasinStrings.comparatorTooltip,
            onPressed: () => _openComparator(vm),
          ),
          IconButton(
            icon: const Icon(Icons.explore_outlined),
            tooltip: MagasinStrings.compassTooltip,
            onPressed: () => _openCompass(vm),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              switch (value) {
                case 'import':
                  _openOverpassImport(vm);
                case 'stats':
                  _openStats(vm);
                case 'geofence':
                  _openGeofenceSettings();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'import',
                child: ListTile(
                  leading: Icon(Icons.download_rounded),
                  title: Text(MagasinStrings.importFromOsm),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'stats',
                child: ListTile(
                  leading: Icon(Icons.bar_chart_rounded),
                  title: Text(MagasinStrings.statsTooltip),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'geofence',
                child: ListTile(
                  leading: Icon(Icons.notifications_outlined),
                  title: Text(MagasinStrings.geofenceSettingsTooltip),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: MagasinStrings.addStoreTooltip,
        onPressed: () => _onAddStore(vm),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    decoration: InputDecoration(
                      hintText: MagasinStrings.searchHint,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: vm.query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                vm.setQuery('');
                              },
                            )
                          : null,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: vm.setQuery,
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<StoreSortOption>(
                  tooltip: MagasinStrings.sortTooltip,
                  icon: const Icon(Icons.sort),
                  initialValue: vm.sortOption,
                  onSelected: vm.setSortOption,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: StoreSortOption.name,
                      child: Text(MagasinStrings.sortByName),
                    ),
                    PopupMenuItem(
                      value: StoreSortOption.distance,
                      child: Text(MagasinStrings.sortByDistance),
                    ),
                    PopupMenuItem(
                      value: StoreSortOption.averageBasket,
                      child: Text(MagasinStrings.sortByAverageBasket),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              children: [
                FilterChip(
                  label: const Text(MagasinStrings.allTypes),
                  selected: vm.selectedType == null,
                  onSelected: (_) => vm.setTypeFilter(null),
                ),
                const SizedBox(width: 8),
                ...StoreType.values.map(
                  (type) => Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(MagasinStrings.storeTypeLabel(type)),
                      selected: vm.selectedType == type,
                      onSelected: (selected) =>
                          vm.setTypeFilter(selected ? type : null),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _buildBody(context, vm, theme)),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    StoreListViewModel vm,
    ThemeData theme,
  ) {
    if (vm.isLoading && vm.stores.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (vm.errorMessage != null && vm.stores.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(vm.errorMessage!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: vm.loadStores,
                child: const Text(MagasinStrings.retry),
              ),
            ],
          ),
        ),
      );
    }

    if (vm.stores.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.store_mall_directory_outlined,
                size: 56,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                MagasinStrings.storesEmptyTitle,
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                MagasinStrings.storesEmptySubtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _onAddStore(vm),
                icon: const Icon(Icons.add),
                label: const Text(MagasinStrings.addStoreTooltip),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: vm.loadStores,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        itemCount: vm.stores.length,
        itemBuilder: (context, index) {
          final store = vm.stores[index];
          final distanceM = vm.distanceMetersFor(store.id);
          final basketCost = vm.basketCostFor(store.id);
          final subtitleParts = [
            MagasinStrings.storeTypeLabel(store.type),
            if (vm.sortOption == StoreSortOption.distance && distanceM != null)
              MagasinStrings.distanceBadge(distanceM),
            if (vm.sortOption == StoreSortOption.averageBasket &&
                basketCost != null)
              MagasinStrings.basketEstimateBadge(basketCost),
            if (store.address != null && store.address!.isNotEmpty)
              store.address!,
          ];

          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Icon(
                  _iconForType(store.type),
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
              title: Text(store.name),
              subtitle: Text(subtitleParts.join(' • ')),
              onTap: () => _openDetail(vm, store),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(
                      store.isFavorite ? Icons.star : Icons.star_border,
                      color: store.isFavorite
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                    onPressed: store.id == null
                        ? null
                        : () => vm.toggleFavorite(store.id!),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.delete_outline,
                      color: theme.colorScheme.error,
                    ),
                    onPressed: () => _onDeleteStore(vm, store),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
