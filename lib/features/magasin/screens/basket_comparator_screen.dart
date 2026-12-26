import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../services/store_service.dart';
import '../utils/basket_ranker.dart';
import '../utils/geo_math.dart';
import '../view_models/basket_comparator_view_model.dart';
import 'compass_screen.dart';

/// Screen 6 — Basket comparator ranking stores by items cost + travel cost.
///
/// Feeds the winning store directly to [CompassScreen].
class BasketComparatorScreen extends StatelessWidget {
  const BasketComparatorScreen({
    super.key,
    this.userId = 1,
    this.positionProvider,
    this.viewModel,
  });

  final int userId;
  final CurrentPositionProvider? positionProvider;
  final BasketComparatorViewModel? viewModel;

  @override
  Widget build(BuildContext context) {
    final existingVm = viewModel;
    if (existingVm != null) {
      return ChangeNotifierProvider<BasketComparatorViewModel>.value(
        value: existingVm,
        child: const _BasketComparatorBody(),
      );
    }
    final service = context.read<StoreService>();
    return ChangeNotifierProvider(
      create: (_) => BasketComparatorViewModel(
        storeService: service,
        userId: userId,
        positionProvider: positionProvider,
      )..load(),
      child: const _BasketComparatorBody(),
    );
  }
}

class _BasketComparatorBody extends StatelessWidget {
  const _BasketComparatorBody();

  void _openCompass(
    BuildContext context,
    BasketComparatorViewModel vm,
    int? storeId,
  ) {
    final service = context.read<StoreService>();
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CompassScreen(
          userId: vm.userId,
          initialStoreId: storeId,
          mostProfitableResolver: (_) => service.findMostProfitableStore(
            vm.userId,
            userPosition: vm.userPosition,
            travelCoefficientDtPerKm: vm.travelCoefficientDtPerKm,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<BasketComparatorViewModel>();
    final theme = Theme.of(context);
    final winner = vm.winner;

    return Scaffold(
      appBar: AppBar(
        title: const Text(MagasinStrings.comparatorTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: MagasinStrings.retry,
            onPressed: vm.isLoading ? null : () => vm.load(),
          ),
        ],
      ),
      floatingActionButton: winner != null && winner.store.id != null
          ? FloatingActionButton.extended(
              onPressed: () => _openCompass(context, vm, winner.store.id),
              icon: const Icon(Icons.explore),
              label: const Text(MagasinStrings.comparatorNavigateWinner),
            )
          : null,
      body: _buildBody(context, vm, theme),
    );
  }

  Widget _buildBody(
    BuildContext context,
    BasketComparatorViewModel vm,
    ThemeData theme,
  ) {
    if (vm.isLoading && vm.rankedStores.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (vm.errorMessage != null && vm.rankedStores.isEmpty) {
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
                onPressed: () => vm.load(),
                child: const Text(MagasinStrings.retry),
              ),
            ],
          ),
        ),
      );
    }

    if (vm.rankedStores.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.store_mall_directory_outlined,
                size: 56,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                MagasinStrings.comparatorNoStores,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      children: [
        _HeaderControls(vm: vm),
        const SizedBox(height: 12),
        for (var i = 0; i < vm.rankedStores.length; i++)
          _RankedStoreCard(
            rank: i + 1,
            ranked: vm.rankedStores[i],
            onCompassTap: vm.rankedStores[i].store.id == null
                ? null
                : () => _openCompass(context, vm, vm.rankedStores[i].store.id),
          ),
      ],
    );
  }
}

class _HeaderControls extends StatelessWidget {
  const _HeaderControls({required this.vm});

  final BasketComparatorViewModel vm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.shopping_basket_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    vm.basketItemCount == 0
                        ? MagasinStrings.comparatorEmptyBasket
                        : MagasinStrings.comparatorBasketCount(
                            vm.basketItemCount,
                          ),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            if (!vm.hasGps) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.location_off_outlined,
                    size: 16,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      MagasinStrings.comparatorNoGpsNote,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Text(
              MagasinStrings.comparatorTravelCoeffLabel(
                vm.travelCoefficientDtPerKm,
              ),
              style: theme.textTheme.bodyMedium,
            ),
            Slider(
              value: vm.travelCoefficientDtPerKm.clamp(0.0, 1.0),
              min: 0.0,
              max: 1.0,
              divisions: 20,
              label: '${vm.travelCoefficientDtPerKm.toStringAsFixed(2)} DT/km',
              onChanged: (v) => vm.setTravelCoefficient(v),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankedStoreCard extends StatelessWidget {
  const _RankedStoreCard({
    required this.rank,
    required this.ranked,
    required this.onCompassTap,
  });

  final int rank;
  final RankedStore ranked;
  final VoidCallback? onCompassTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWinner = rank == 1;
    final store = ranked.store;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isWinner
            ? BorderSide(color: theme.colorScheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: isWinner
              ? theme.colorScheme.primary
              : theme.colorScheme.surfaceContainerHighest,
          foregroundColor: isWinner
              ? theme.colorScheme.onPrimary
              : theme.colorScheme.onSurface,
          child: Text('#$rank'),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                store.name,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Text(
              MagasinStrings.formatPrice(ranked.total),
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  '${MagasinStrings.comparatorItemsCostLabel}: '
                  '${MagasinStrings.formatPrice(ranked.itemsCost)}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  '${MagasinStrings.comparatorTravelCostLabel}: '
                  '${MagasinStrings.formatPrice(ranked.travelCost)}',
                  style: theme.textTheme.bodySmall,
                ),
                if (ranked.distanceKm != null)
                  Text(
                    GeoMath.formatDistance(ranked.distanceKm! * 1000.0),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            if (isWinner ||
                ranked.hasEstimatedPrices ||
                ranked.hasMissingItems ||
                ranked.hasStalePrices) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (isWinner)
                    _Badge(
                      label: MagasinStrings.comparatorWinnerBadge,
                      bg: theme.colorScheme.primaryContainer,
                      fg: theme.colorScheme.onPrimaryContainer,
                    ),
                  if (ranked.hasEstimatedPrices)
                    _Badge(
                      label: MagasinStrings.comparatorEstimatedBadge(
                        ranked.estimatedCount,
                      ),
                      bg: theme.colorScheme.secondaryContainer,
                      fg: theme.colorScheme.onSecondaryContainer,
                    ),
                  if (ranked.hasMissingItems)
                    _Badge(
                      label: MagasinStrings.comparatorMissingBadge(
                        ranked.missingItems.length,
                      ),
                      bg: theme.colorScheme.errorContainer,
                      fg: theme.colorScheme.onErrorContainer,
                    ),
                  if (ranked.hasStalePrices)
                    _Badge(
                      label: MagasinStrings.comparatorStaleBadge(
                        ranked.staleCount,
                      ),
                      bg: theme.colorScheme.tertiaryContainer,
                      fg: theme.colorScheme.onTertiaryContainer,
                    ),
                ],
              ),
            ],
          ],
        ),
        children: [
          const Divider(height: 1),
          for (final item in ranked.pricedItems)
            ListTile(
              dense: true,
              title: Text(
                '${item.item.label ?? 'Produit #${item.item.productId}'} '
                '× ${item.item.quantity}',
              ),
              subtitle: _buildItemSubtitle(item),
              trailing: Text(
                item.isUnpriced
                    ? '—'
                    : MagasinStrings.formatPrice(item.lineCost),
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontStyle: item.isEstimated ? FontStyle.italic : null,
                ),
              ),
            ),
          if (onCompassTap != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  onPressed: onCompassTap,
                  icon: const Icon(Icons.explore_outlined),
                  label: const Text(MagasinStrings.compassPointHere),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget? _buildItemSubtitle(PricedBasketItem item) {
    final notes = <String>[];
    if (item.isEstimated) notes.add(MagasinStrings.comparatorEstimatedTag);
    if (item.isUnpriced) notes.add(MagasinStrings.comparatorUnpricedTag);
    if (item.isStale) notes.add(MagasinStrings.comparatorStaleTag);
    if (notes.isEmpty) return null;
    return Text(notes.join(' • '));
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
      ),
    );
  }
}
