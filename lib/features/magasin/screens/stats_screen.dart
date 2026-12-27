import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/magasin_strings.dart';
import '../services/store_service.dart';
import '../view_models/stats_view_model.dart';

/// Statistics screen showing most-visited stores and per-store product price
/// evolution using `fl_chart`.
class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key, this.userId = 1});

  final int userId;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<StatsViewModel>(
      create: (ctx) =>
          StatsViewModel(storeService: ctx.read<StoreService>(), userId: userId)
            ..loadStats(),
      child: const _StatsView(),
    );
  }
}

class _StatsView extends StatelessWidget {
  const _StatsView();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<StatsViewModel>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text(MagasinStrings.statsTitle)),
      body: vm.isLoading && vm.products.isEmpty && vm.mostVisitedStores.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : vm.errorMessage != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(vm.errorMessage!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: vm.loadStats,
                      child: const Text(MagasinStrings.retry),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: vm.loadStats,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _MostVisitedSection(vm: vm, theme: theme),
                  const SizedBox(height: 24),
                  _PriceEvolutionSection(vm: vm, theme: theme),
                ],
              ),
            ),
    );
  }
}

class _MostVisitedSection extends StatelessWidget {
  const _MostVisitedSection({required this.vm, required this.theme});

  final StatsViewModel vm;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final stores = vm.mostVisitedStores;
    final maxVisits = stores.isEmpty
        ? 1.0
        : stores
              .map((s) => s.visitCount)
              .reduce((a, b) => a > b ? a : b)
              .toDouble();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              MagasinStrings.statsMostVisitedTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (stores.isEmpty)
              Text(
                MagasinStrings.statsMostVisitedEmpty,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else ...[
              SizedBox(
                height: 210,
                child: BarChart(
                  BarChartData(
                    alignment: BarChartAlignment.spaceAround,
                    maxY: (maxVisits + 1).ceilToDouble(),
                    gridData: const FlGridData(show: true),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 32,
                          interval: ((maxVisits + 1) / 4).ceilToDouble().clamp(
                            1.0,
                            double.infinity,
                          ),
                          getTitlesWidget: (value, meta) {
                            if (value % 1 != 0) return const SizedBox.shrink();
                            return Text(
                              value.toInt().toString(),
                              style: theme.textTheme.bodySmall,
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 36,
                          getTitlesWidget: (value, meta) {
                            final idx = value.toInt();
                            if (idx < 0 || idx >= stores.length) {
                              return const SizedBox.shrink();
                            }
                            final name = stores[idx].name;
                            final shortName = name.length > 9
                                ? '${name.substring(0, 8)}…'
                                : name;
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                shortName,
                                maxLines: 1,
                                style: theme.textTheme.bodySmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    barGroups: [
                      for (var i = 0; i < stores.length; i++)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: stores[i].visitCount.toDouble(),
                              width: 20,
                              color: theme.colorScheme.primary,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(4),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: stores
                    .map(
                      (s) => Chip(
                        label: Text(
                          '${s.name} : ${MagasinStrings.statsVisitCountLabel(s.visitCount)}',
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PriceEvolutionSection extends StatelessWidget {
  const _PriceEvolutionSection({required this.vm, required this.theme});

  final StatsViewModel vm;
  final ThemeData theme;

  List<Color> _seriesPalette(ColorScheme scheme) => [
    scheme.primary,
    scheme.secondary,
    scheme.tertiary,
    scheme.error,
    scheme.primaryContainer,
  ];

  @override
  Widget build(BuildContext context) {
    final products = vm.products;
    final series = vm.priceSeries;
    final palette = _seriesPalette(theme.colorScheme);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              MagasinStrings.statsPriceEvolutionTitle,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (products.isEmpty)
              Text(
                MagasinStrings.statsNoProducts,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else ...[
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: vm.selectedProductId,
                decoration: const InputDecoration(
                  labelText: MagasinStrings.statsSelectProductLabel,
                  border: OutlineInputBorder(),
                ),
                items: products
                    .map(
                      (p) => DropdownMenuItem<int>(
                        value: p.id,
                        child: Text(
                          p.unit != null ? '${p.name} (${p.unit})' : p.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) vm.selectProduct(value);
                },
              ),
              const SizedBox(height: 16),
              if (series.isEmpty)
                Text(
                  MagasinStrings.statsPriceEvolutionEmpty,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else ...[
                _buildLineChart(series, palette),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < series.length; i++)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: palette[i % palette.length],
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            series[i].store.name,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLineChart(List<StorePriceSeries> series, List<Color> palette) {
    final allDates = <String>{};
    double minPrice = double.infinity;
    double maxPrice = 0;

    String dateKey(String iso) => iso.length >= 10 ? iso.substring(0, 10) : iso;

    for (final s in series) {
      for (final p in s.points) {
        allDates.add(dateKey(p.recordedAt));
        if (p.price < minPrice) minPrice = p.price;
        if (p.price > maxPrice) maxPrice = p.price;
      }
    }
    final sortedDates = allDates.toList()..sort();
    final dateIndex = {
      for (var i = 0; i < sortedDates.length; i++) sortedDates[i]: i.toDouble(),
    };

    final minY = (minPrice - 0.5).clamp(0.0, double.infinity);
    final maxY = maxPrice + 0.5;
    final ySpan = (maxY - minY).clamp(0.5, double.infinity);
    final yInterval = (ySpan / 4).clamp(0.1, double.infinity);
    final xInterval = sortedDates.length <= 4
        ? 1.0
        : (sortedDates.length / 4).ceilToDouble();

    return SizedBox(
      height: 220,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: sortedDates.length <= 1
              ? 1.0
              : (sortedDates.length - 1).toDouble(),
          minY: minY,
          maxY: maxY,
          gridData: const FlGridData(show: true),
          borderData: FlBorderData(show: true),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 48,
                interval: yInterval,
                getTitlesWidget: (value, meta) {
                  if (value == meta.min || value == meta.max) {
                    return const SizedBox.shrink();
                  }
                  return Text(
                    value.toStringAsFixed(2),
                    style: theme.textTheme.bodySmall,
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                interval: xInterval,
                getTitlesWidget: (value, meta) {
                  if (value % 1 != 0) return const SizedBox.shrink();
                  final idx = value.toInt();
                  if (idx < 0 || idx >= sortedDates.length) {
                    return const SizedBox.shrink();
                  }
                  // Show MM-DD from YYYY-MM-DD.
                  final d = sortedDates[idx];
                  final label = d.length >= 10 ? d.substring(5, 10) : d;
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(label, style: theme.textTheme.bodySmall),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            for (var i = 0; i < series.length; i++)
              LineChartBarData(
                isCurved: false,
                color: palette[i % palette.length],
                barWidth: 2.5,
                dotData: const FlDotData(show: true),
                spots: series[i].points
                    .map(
                      (p) => FlSpot(
                        dateIndex[dateKey(p.recordedAt)] ?? 0,
                        p.price,
                      ),
                    )
                    .toList(),
              ),
          ],
        ),
      ),
    );
  }
}
