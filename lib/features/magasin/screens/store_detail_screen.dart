import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../models/store.dart';
import '../services/store_service.dart';
import '../view_models/store_detail_view_model.dart';
import 'aisle_editor_screen.dart';
import 'compass_screen.dart';
import 'price_records_screen.dart';
import 'widgets/store_form_dialog.dart';

/// Screen 3 — Detailed view of a single store with links to aisles and prices.
class StoreDetailScreen extends StatelessWidget {
  const StoreDetailScreen({super.key, required this.storeId, this.userId = 1});

  final int storeId;
  final int userId;

  @override
  Widget build(BuildContext context) {
    final service = context.read<StoreService>();
    return ChangeNotifierProvider(
      create: (_) => StoreDetailViewModel(
        storeService: service,
        storeId: storeId,
        userId: userId,
      )..load(),
      child: const _StoreDetailBody(),
    );
  }
}

class _StoreDetailBody extends StatelessWidget {
  const _StoreDetailBody();

  Future<void> _onEdit(
    BuildContext context,
    StoreDetailViewModel vm,
    Store store,
  ) async {
    final updated = await StoreFormDialog.show(
      context,
      existing: store,
      userId: vm.userId,
    );
    if (updated != null && context.mounted) {
      await vm.updateStore(updated);
    }
  }

  Future<void> _onDelete(
    BuildContext context,
    StoreDetailViewModel vm,
    Store store,
  ) async {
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
    if (confirmed == true && context.mounted) {
      final ok = await vm.deleteStore();
      if (ok && context.mounted) {
        Navigator.of(context).pop(true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<StoreDetailViewModel>();
    final theme = Theme.of(context);
    final store = vm.store;

    return Scaffold(
      appBar: AppBar(
        title: Text(store?.name ?? MagasinStrings.appTitle),
        actions: store == null
            ? null
            : [
                IconButton(
                  icon: const Icon(Icons.explore_outlined),
                  tooltip: MagasinStrings.compassPointHere,
                  onPressed: () {
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => CompassScreen(
                          userId: vm.userId,
                          initialStoreId: store.id,
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  icon: Icon(
                    store.isFavorite ? Icons.star : Icons.star_border,
                    color: store.isFavorite ? theme.colorScheme.primary : null,
                  ),
                  onPressed: vm.toggleFavorite,
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _onEdit(context, vm, store),
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline,
                    color: theme.colorScheme.error,
                  ),
                  onPressed: () => _onDelete(context, vm, store),
                ),
              ],
      ),
      body: _buildContent(context, vm, theme, store),
    );
  }

  Widget _buildContent(
    BuildContext context,
    StoreDetailViewModel vm,
    ThemeData theme,
    Store? store,
  ) {
    if (vm.isLoading && store == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (vm.errorMessage != null && store == null) {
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
                onPressed: vm.load,
                child: const Text(MagasinStrings.retry),
              ),
            ],
          ),
        ),
      );
    }

    if (store == null) {
      return const Center(child: Text(MagasinStrings.storeNotFound));
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  MagasinStrings.infoSectionTitle,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                _InfoRow(
                  icon: Icons.category_outlined,
                  label: MagasinStrings.typeLabel,
                  value: MagasinStrings.storeTypeLabel(store.type),
                ),
                if (store.address != null && store.address!.isNotEmpty)
                  _InfoRow(
                    icon: Icons.place_outlined,
                    label: MagasinStrings.addressLabel,
                    value: store.address!,
                  ),
                if (store.openingHours != null &&
                    store.openingHours!.isNotEmpty)
                  _InfoRow(
                    icon: Icons.schedule_outlined,
                    label: MagasinStrings.openingHoursLabel,
                    value: store.openingHours!,
                  ),
                _InfoRow(
                  icon: Icons.notifications_active_outlined,
                  label: MagasinStrings.radiusLabel.replaceAll(' *', ''),
                  value: MagasinStrings.radiusValue(store.notificationRadiusM),
                ),
                _InfoRow(
                  icon: Icons.my_location_outlined,
                  label: MagasinStrings.coordinatesLabel,
                  value:
                      '${store.latitude.toStringAsFixed(5)}, '
                      '${store.longitude.toStringAsFixed(5)}',
                ),
                _InfoRow(
                  icon: Icons.source_outlined,
                  label: MagasinStrings.sourceLabel,
                  value: store.source == StoreSource.osm
                      ? MagasinStrings.sourceOsm
                      : MagasinStrings.sourceManual,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.format_list_numbered),
            title: const Text(MagasinStrings.aislesCardTitle),
            subtitle: Text(MagasinStrings.aislesCountLabel(vm.aisleCount)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => AisleEditorScreen(
                    storeId: store.id!,
                    storeName: store.name,
                  ),
                ),
              );
              if (context.mounted) await vm.load();
            },
          ),
        ),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.sell_outlined),
            title: const Text(MagasinStrings.pricesCardTitle),
            subtitle: Text(MagasinStrings.pricesCountLabel(vm.priceCount)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => PriceRecordsScreen(
                    storeId: store.id!,
                    storeName: store.name,
                  ),
                ),
              );
              if (context.mounted) await vm.load();
            },
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(value, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
