import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/ui/app_widgets.dart';
import '../logic/recipe_insights.dart';
import '../services/recipe_report.dart';
import '../viewmodels/recipe_stats_view_model.dart';
import 'recipe_detail_screen.dart';
import 'recipe_report_screen.dart';

/// Statistiques de la gestion Recettes, sur le modèle de l'écran Budget de la
/// gestion 5 : mois ◀ ▶, jauge d'équilibre calorique, conseil du jour,
/// indicateurs, repas par mois, catégories, recettes préférées, badges, rapport PDF.
class RecipeStatsScreen extends StatelessWidget {
  const RecipeStatsScreen({super.key});

  String _monthLabel(DateTime m) {
    final s = DateFormat('MMMM yyyy', 'fr_FR').format(m);
    return '${s[0].toUpperCase()}${s.substring(1)}';
  }

  void _openReport(BuildContext context, RecipeStatsViewModel vm) {
    final stats = vm.stats;
    if (stats == null) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RecipeReportScreen(
          content: RecipeReportContent(
            month: vm.month,
            stats: stats,
            monthly: vm.monthly,
            badges: vm.badges,
            advice: vm.isCurrentMonth ? vm.advice : null,
            household: vm.household,
            generatedAt: vm.service.now,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<RecipeStatsViewModel>();
    final theme = Theme.of(context);
    final s = vm.stats;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Statistiques'),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Rapport PDF du mois',
            onPressed: s == null ? null : () => _openReport(context, vm),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: vm.load,
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
          Row(children: [
            IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Mois précédent', onPressed: () => vm.goToMonth(-1)),
            Expanded(
              child: TextButton(
                onPressed: vm.isCurrentMonth ? null : () => vm.goToMonth(0),
                child: Text(_monthLabel(vm.month), style: theme.textTheme.titleLarge),
              ),
            ),
            IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Mois suivant', onPressed: () => vm.goToMonth(1)),
          ]),
          if (vm.loading) const LinearProgressIndicator(),
          if (vm.error != null) Padding(padding: const EdgeInsets.all(8), child: Text(vm.error!)),
          if (s != null) ...[
            _BalanceCard(stats: s),
            if (vm.isCurrentMonth && vm.advice != null) _AdviceCard(advice: vm.advice!),
            const SectionTitle('Indicateurs du mois'),
            StatGrid(tiles: [
              StatTile(label: 'Repas cuisinés', value: '${s.cooked}', icon: Icons.restaurant),
              StatTile(
                label: 'Calories moyennes / repas',
                value: s.cooked == 0 ? '—' : '${s.averageKcal.round()} kcal',
                icon: Icons.local_fire_department_outlined,
              ),
              StatTile(
                label: 'Produits sauvés du gaspillage',
                value: '${s.savedProducts}',
                icon: Icons.eco_outlined,
                color: s.savedProducts > 0 ? Colors.green.shade700 : null,
              ),
              StatTile(label: 'Recettes différentes', value: '${s.distinctRecipes}', icon: Icons.menu_book_outlined),
              StatTile(label: 'Repas encore prévus', value: '${s.planned}', icon: Icons.event_outlined),
              StatTile(
                label: 'Recettes (perso. / importées)',
                value: '${vm.personalCount} / ${vm.importedCount}',
                icon: Icons.collections_bookmark_outlined,
              ),
            ]),
            const SectionTitle('Repas cuisinés par mois'),
            SizedBox(height: 200, child: _MonthlyChart(months: vm.monthly, selected: vm.month)),
            SectionTitle('Catégories cuisinées — ${_monthLabel(vm.month)}'),
            if (s.categories.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Text('Aucun repas cuisiné ce mois-ci.'))
            else
              _CategoryChart(categories: s.categories),
            const SectionTitle('Recettes préférées du mois'),
            if (s.top.isEmpty)
              const Padding(padding: EdgeInsets.all(16), child: Text('Aucun repas cuisiné ce mois-ci.'))
            else
              _TopChart(s.top),
            SectionTitle('Badges et défis', trailing: Text('${vm.unlockedBadges} / ${vm.badges.length}')),
            _BadgesGrid(vm.badges),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => _openReport(context, vm),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Exporter le rapport du mois'),
            ),
          ],
        ]),
      ),
    );
  }
}

Color balanceColor(BuildContext context, BalanceLevel level) => switch (level) {
      BalanceLevel.ok => Colors.green.shade700,
      BalanceLevel.low || BalanceLevel.high => Colors.orange.shade800,
      BalanceLevel.none => Theme.of(context).colorScheme.outline,
    };

/// Jauge circulaire : équilibre calorique des repas du mois (100 % = cible).
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.stats});
  final RecipeMonthStats stats;

  @override
  Widget build(BuildContext context) {
    final b = stats.balance;
    final theme = Theme.of(context);
    final color = balanceColor(context, b.level);
    final ratio = b.ratio;
    final target = b.dailyTarget;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          SizedBox(
            width: 120,
            height: 120,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: ratio ?? 0),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => CustomPaint(
                painter: _GaugePainter(value: v, color: color, track: theme.colorScheme.surfaceContainerHighest),
                child: Center(
                  child: Text(ratio == null ? '—' : '${(v * 100).round()} %',
                      style: theme.textTheme.headlineSmall?.copyWith(color: color, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Équilibre calorique', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(b.level.label, style: theme.textTheme.titleMedium?.copyWith(color: color)),
              const SizedBox(height: 6),
              Text(
                ratio == null
                    ? 'Marquez des repas comme cuisinés pour voir l\'équilibre.'
                    : 'Calories des ${b.meals} repas cuisinés comparées à leur cible '
                        '(foyer : ${target.round()} kcal/jour). Équilibré entre 85 et 115 %.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Cibles : petit-déj. ${(target * .25).round()} · déj. ${(target * .40).round()} · dîner ${(target * .35).round()} kcal',
                style: theme.textTheme.bodySmall,
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Arc de 270° ; trait marquant la cible (100 %) ; échelle jusqu'à 150 %.
class _GaugePainter extends CustomPainter {
  _GaugePainter({required this.value, required this.color, required this.track});
  final double value;
  final Color color;
  final Color track;

  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;
  static const _max = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arc = rect.deflate(8);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arc, _start, _sweep, false, base..color = track);
    final v = (value / _max).clamp(0.0, 1.0);
    if (v > 0) canvas.drawArc(arc, _start, _sweep * v, false, base..color = color);
    // Repère de la cible (100 %).
    final a = _start + _sweep / _max;
    final c = arc.center;
    final r = arc.width / 2;
    canvas.drawLine(
      c + Offset(math.cos(a), math.sin(a)) * (r - 10),
      c + Offset(math.cos(a), math.sin(a)) * (r + 10),
      Paint()
        ..color = Colors.black54
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_GaugePainter old) => old.value != value || old.color != color;
}

class _AdviceCard extends StatelessWidget {
  const _AdviceCard({required this.advice});
  final RecipeAdvice advice;

  @override
  Widget build(BuildContext context) {
    final color = switch (advice.tone) {
      AdviceTone.good => Colors.green.shade700,
      AdviceTone.caution => Colors.orange.shade800,
      AdviceTone.alert => Colors.red.shade700,
    };
    final recipe = advice.recipe;
    return Card(
      color: color.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.lightbulb_outline, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Conseil du jour · ${advice.title}', style: TextStyle(fontWeight: FontWeight.bold, color: color)),
              const SizedBox(height: 4),
              Text(advice.message),
              if (recipe?.id != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.menu_book_outlined, size: 18),
                    label: const Text('Voir la recette'),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => RecipeDetailScreen(recipeId: recipe!.id!)),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _MonthlyChart extends StatelessWidget {
  const _MonthlyChart({required this.months, required this.selected});
  final List<MonthCooking> months;
  final DateTime selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final maxY = months.fold<int>(0, (m, e) => math.max(m, e.meals));
    return BarChart(
      BarChartData(
        maxY: maxY == 0 ? 10 : maxY * 1.25,
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipItem: (group, _, rod, _) {
              final m = months[group.x];
              return BarTooltipItem(
                '${m.meals} repas\n${m.meals == 0 ? '' : '${m.averageKcal.round()} kcal en moyenne'}',
                TextStyle(color: scheme.onInverseSurface),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: true, reservedSize: 32)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, meta) {
                final i = value.toInt();
                if (i < 0 || i >= months.length) return const SizedBox.shrink();
                return SideTitleWidget(meta: meta, child: Text(DateFormat('MMM', 'fr_FR').format(months[i].month)));
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < months.length; i++)
            BarChartGroupData(x: i, barRods: [
              BarChartRodData(
                toY: months[i].meals.toDouble(),
                width: 22,
                color: sameMonth(months[i].month, selected) ? scheme.tertiary : scheme.primary,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              ),
            ]),
        ],
      ),
    );
  }
}

/// Camembert des catégories ; toucher une part affiche son détail.
class _CategoryChart extends StatefulWidget {
  const _CategoryChart({required this.categories});
  final Map<String, int> categories;

  @override
  State<_CategoryChart> createState() => _CategoryChartState();
}

class _CategoryChartState extends State<_CategoryChart> {
  int? _touched;

  static const _colors = [
    Color(0xFF2E7D32), Color(0xFFEF6C00), Color(0xFF1565C0), Color(0xFF6A1B9A),
    Color(0xFF00838F), Color(0xFFC62828), Color(0xFF4E342E), Color(0xFF9E9D24),
  ];

  @override
  Widget build(BuildContext context) {
    final entries = widget.categories.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = entries.fold<int>(0, (s, e) => s + e.value);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          SizedBox(
            width: 150,
            height: 150,
            child: PieChart(PieChartData(
              centerSpaceRadius: 30,
              sectionsSpace: 2,
              pieTouchData: PieTouchData(
                touchCallback: (event, response) {
                  if (!event.isInterestedForInteractions) return;
                  setState(() => _touched = response?.touchedSection?.touchedSectionIndex);
                },
              ),
              sections: [
                for (var i = 0; i < entries.length; i++)
                  PieChartSectionData(
                    value: entries[i].value.toDouble(),
                    color: _colors[i % _colors.length],
                    radius: _touched == i ? 48 : 40,
                    title: '${(100 * entries[i].value / total).round()} %',
                    titleStyle: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.bold),
                  ),
              ],
            )),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < entries.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    Container(width: 12, height: 12, color: _colors[i % _colors.length]),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${entries[i].key} · ${entries[i].value}',
                        style: TextStyle(fontWeight: _touched == i ? FontWeight.bold : null),
                      ),
                    ),
                  ]),
                ),
              const SizedBox(height: 4),
              Text('Touchez une part pour la mettre en avant.', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _TopChart extends StatelessWidget {
  const _TopChart(this.data);
  final List<(String, int)> data;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final maxCount = data.map((d) => d.$2).fold(0, math.max);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          for (final (title, count) in data)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                SizedBox(width: 130, child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, c) => Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        height: 20,
                        width: c.maxWidth * (maxCount == 0 ? 0 : count / maxCount),
                        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: 32, child: Text(' $count', textAlign: TextAlign.right)),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _BadgesGrid extends StatelessWidget {
  const _BadgesGrid(this.badges);
  final List<RecipeBadge> badges;

  static IconData iconFor(String id) => switch (id) {
        'first' => Icons.emoji_food_beverage_outlined,
        'streak' => Icons.local_fire_department,
        'antigaspi' => Icons.eco,
        'variety' => Icons.diversity_3,
        'balance' => Icons.balance,
        'planner' => Icons.calendar_month,
        'explorer' => Icons.travel_explore,
        _ => Icons.emoji_events,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StatGrid(tiles: [
      for (final b in badges)
        Card(
          color: b.unlocked ? Colors.amber.withValues(alpha: 0.15) : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(iconFor(b.id), color: b.unlocked ? Colors.amber.shade800 : theme.colorScheme.outline),
                const SizedBox(width: 6),
                Expanded(child: Text(b.title, style: theme.textTheme.titleSmall)),
                if (b.unlocked) Icon(Icons.verified, size: 18, color: Colors.amber.shade800),
              ]),
              const SizedBox(height: 4),
              Text(b.description, style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: b.ratio, minHeight: 6, borderRadius: BorderRadius.circular(3)),
              const SizedBox(height: 2),
              Text('${math.min(b.progress, b.goal)} / ${b.goal}', style: theme.textTheme.labelSmall),
            ]),
          ),
        ),
    ]);
  }
}
