import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/activity_type.dart';
import '../models/daily_report.dart';
import '../services/statistiques.dart';
import '../viewmodels/statistiques_viewmodel.dart';
import 'widgets_statistiques.dart';

/// Onglet « Statistiques » : graphiques sur 7 ou 30 jours (fl_chart).
class StatistiquesScreen extends StatelessWidget {
  const StatistiquesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<StatistiquesViewModel>();

    Widget contenu;
    if (vm.isLoading && vm.jours.isEmpty) {
      contenu = const Center(child: CircularProgressIndicator());
    } else if (vm.erreur != null) {
      contenu = MessageCentre(icone: Icons.error_outline, texte: vm.erreur!);
    } else if (vm.membreId == null) {
      contenu = const MessageCentre(
        icone: Icons.people_outline,
        texte: 'Aucun membre dans le foyer.',
      );
    } else {
      contenu = RefreshIndicator(
        onRefresh: vm.charger,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            if (vm.membres.length > 1)
              ChoixMembre(
                membres: vm.membres,
                membreId: vm.membreId,
                onChanged: vm.choisirMembre,
              ),
            _ChoixPeriode(vm: vm),
            if (vm.isLoading) const LinearProgressIndicator(),
            _CartePas(vm: vm),
            _CarteObjectif(vm: vm),
            _CarteEtages(vm: vm),
            _CarteBilan(vm: vm),
            _CarteRepartition(vm: vm),
            _CarteChiffresCles(vm: vm),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Statistiques')),
      body: contenu,
    );
  }
}

class _ChoixPeriode extends StatelessWidget {
  const _ChoixPeriode({required this.vm});
  final StatistiquesViewModel vm;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: SegmentedButton<int>(
        segments: [
          for (final jours in StatistiquesViewModel.periodes)
            ButtonSegment(value: jours, label: Text('$jours jours')),
        ],
        selected: {vm.periode},
        onSelectionChanged: (choix) => vm.choisirPeriode(choix.first),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Outils communs aux graphiques
// ---------------------------------------------------------------------------

/// Libellé de l'axe horizontal : initiale du jour sur 7 jours, numéro du
/// jour tous les 5 jours sur 30 jours (sinon les textes se chevauchent).
String? _libelleJour(List<JourStat> jours, int index) {
  if (index < 0 || index >= jours.length) return null;
  final jour = jours[index].jour;
  if (jours.length <= 7) {
    const initiales = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
    return initiales[jour.weekday - 1];
  }
  final dernier = index == jours.length - 1;
  return (dernier || (jours.length - 1 - index) % 5 == 0)
      ? '${jour.day}'
      : null;
}

FlTitlesData _titres(
  BuildContext context,
  List<JourStat> jours, {
  double reserveGauche = 40,
}) {
  final style = Theme.of(context).textTheme.labelSmall;
  return FlTitlesData(
    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: reserveGauche,
        getTitlesWidget: (valeur, meta) {
          // Pas de libellé tout en haut (souvent un nombre « pas rond »).
          if (valeur == meta.max && valeur != meta.min) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(formaterCompact(valeur), style: style),
          );
        },
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 28,
        interval: 1,
        getTitlesWidget: (valeur, meta) {
          final texte = _libelleJour(jours, valeur.round());
          if (texte == null || valeur != valeur.roundToDouble()) {
            return const SizedBox.shrink();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(texte, style: style),
          );
        },
      ),
    ),
  );
}

FlGridData _grille(BuildContext context) => FlGridData(
  drawVerticalLine: false,
  getDrawingHorizontalLine: (_) => FlLine(
    color: Theme.of(context).colorScheme.outlineVariant,
    strokeWidth: 0.6,
  ),
);

/// Une valeur « ronde » au-dessus de [maximum] pour le haut de l'axe.
double _hautAxe(double maximum) {
  if (maximum <= 0) return 10;
  final puissance = pow(10, (log(maximum) / ln10).floor()).toDouble();
  return (maximum * 1.15 / puissance).ceil() * puissance;
}

// ---------------------------------------------------------------------------
// Pas par jour (barres + ligne d'objectif)
// ---------------------------------------------------------------------------

class _CartePas extends StatelessWidget {
  const _CartePas({required this.vm});
  final StatistiquesViewModel vm;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final jours = vm.jours;
    final objectif = vm.objectifPas;
    final maxPas = jours.fold<int>(0, (m, j) => max(m, j.pas));
    final largeur = jours.length <= 7 ? 18.0 : 6.0;

    return CarteSection(
      icone: Icons.bar_chart,
      titre: 'Pas par jour',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                maxY: _hautAxe(max(maxPas, objectif).toDouble()),
                minY: 0,
                gridData: _grille(context),
                borderData: FlBorderData(show: false),
                titlesData: _titres(context, jours),
                barGroups: [
                  for (var i = 0; i < jours.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        _barre(
                          jours[i].pas.toDouble(),
                          atteint: objectif > 0 && jours[i].pas >= objectif,
                          couleur: couleurs.primary,
                          largeur: largeur,
                        ),
                      ],
                    ),
                ],
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    if (objectif > 0)
                      HorizontalLine(
                        y: objectif.toDouble(),
                        color: couleurs.tertiary,
                        strokeWidth: 2,
                        dashArray: [6, 4],
                      ),
                  ],
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => couleurs.inverseSurface,
                    getTooltipItem: (groupe, _, barre, _) => BarTooltipItem(
                      '${formaterDate(jours[groupe.x].jour)}\n'
                      '${formaterEntier(barre.toY)} pas',
                      TextStyle(color: couleurs.onInverseSurface),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Legende(
            elements: [
              ElementLegende(
                'Objectif atteint',
                couleurs.primary,
                FormeLegende.plein,
              ),
              ElementLegende(
                'Non atteint',
                couleurs.primary,
                FormeLegende.creux,
              ),
              ElementLegende(
                'Objectif (${formaterEntier(objectif)})',
                couleurs.tertiary,
                FormeLegende.tirets,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Barre pleine si l'objectif est atteint, CREUSE sinon : la forme porte
/// l'information, pas seulement la couleur.
BarChartRodData _barre(
  double valeur, {
  required bool atteint,
  required Color couleur,
  required double largeur,
}) {
  return BarChartRodData(
    toY: valeur,
    width: largeur,
    color: atteint ? couleur : couleur.withValues(alpha: 0.15),
    borderSide: BorderSide(color: couleur, width: atteint ? 0 : 1.2),
    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
  );
}

// ---------------------------------------------------------------------------
// Objectif atteint : nombre, pourcentage, meilleure série
// ---------------------------------------------------------------------------

class _CarteObjectif extends StatelessWidget {
  const _CarteObjectif({required this.vm});
  final StatistiquesViewModel vm;

  @override
  Widget build(BuildContext context) {
    final r = vm.resumeObjectif;
    final texte = Theme.of(context).textTheme;
    return CarteSection(
      icone: Icons.emoji_events_outlined,
      titre: 'Objectif de pas atteint',
      child: Row(
        children: [
          Expanded(
            child: _GrandChiffre(
              valeur: '${r.joursAtteints} / ${r.nombreDeJours}',
              libelle: 'jours',
            ),
          ),
          Expanded(
            child: _GrandChiffre(
              valeur: '${r.pourcentage} %',
              libelle: 'des jours',
            ),
          ),
          Expanded(
            child: _GrandChiffre(
              valeur: '${r.meilleureSerie}',
              libelle: r.meilleureSerie > 1
                  ? 'jours de suite (record)'
                  : 'jour de suite (record)',
              style: texte.headlineSmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _GrandChiffre extends StatelessWidget {
  const _GrandChiffre({
    required this.valeur,
    required this.libelle,
    this.style,
  });
  final String valeur;
  final String libelle;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return Column(
      children: [
        FittedBox(
          child: Text(
            valeur,
            style: (style ?? texte.headlineSmall)?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Text(libelle, style: texte.bodySmall, textAlign: TextAlign.center),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Étages par jour
// ---------------------------------------------------------------------------

class _CarteEtages extends StatelessWidget {
  const _CarteEtages({required this.vm});
  final StatistiquesViewModel vm;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final jours = vm.jours;

    Widget contenu;
    if (!vm.aDesEtages) {
      final message = switch (vm.barometre) {
        EtatBarometre.desactive =>
          'Baromètre désactivé dans les Réglages : aucun étage compté.',
        EtatBarometre.absent =>
          'Baromètre non disponible sur ce téléphone : les étages ne sont '
              'comptés que s’ils sont saisis dans une activité.',
        _ => 'Aucun étage sur la période.',
      };
      contenu = Row(
        children: [
          Icon(Icons.info_outline, color: couleurs.outline),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
        ],
      );
    } else {
      final maxEtages = jours.fold<int>(0, (m, j) => max(m, j.etages));
      contenu = SizedBox(
        height: 160,
        child: BarChart(
          BarChartData(
            maxY: _hautAxe(maxEtages.toDouble()),
            minY: 0,
            gridData: _grille(context),
            borderData: FlBorderData(show: false),
            titlesData: _titres(context, jours, reserveGauche: 32),
            barGroups: [
              for (var i = 0; i < jours.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: jours[i].etages.toDouble(),
                      width: jours.length <= 7 ? 18 : 6,
                      color: couleurs.secondary,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(3),
                      ),
                    ),
                  ],
                ),
            ],
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => couleurs.inverseSurface,
                getTooltipItem: (groupe, _, barre, _) => BarTooltipItem(
                  '${formaterDate(jours[groupe.x].jour)}\n'
                  '${barre.toY.round()} étages',
                  TextStyle(color: couleurs.onInverseSurface),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return CarteSection(
      icone: Icons.stairs_outlined,
      titre: 'Étages par jour',
      child: contenu,
    );
  }
}

// ---------------------------------------------------------------------------
// Bilan énergétique : dépensées, consommées, écart
// ---------------------------------------------------------------------------

class _CarteBilan extends StatelessWidget {
  const _CarteBilan({required this.vm});
  final StatistiquesViewModel vm;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final jours = vm.jours;

    if (!vm.aDesBilans) {
      return const CarteSection(
        icone: Icons.show_chart,
        titre: 'Bilan énergétique',
        child: Text(
          'Aucun bilan sur la période. Générez un bilan dans l’onglet '
          'Bilans pour voir cette courbe.',
        ),
      );
    }

    // Un point par jour ; un jour sans bilan coupe la courbe (nullSpot).
    List<FlSpot> points(double? Function(JourStat) valeur) => [
      for (var i = 0; i < jours.length; i++)
        if (valeur(jours[i]) case final v?)
          FlSpot(i.toDouble(), v)
        else
          FlSpot.nullSpot,
    ];

    final couleurDepensees = couleurs.primary;
    final couleurConsommees = couleurs.tertiary;
    final couleurEcart = couleurs.error;
    final valeurs = [
      for (final j in jours)
        if (j.bilan != null) ...[j.depensees!, j.consommees!, j.ecart!],
    ];
    final haut = _hautAxe(valeurs.fold(0.0, max));
    final minimum = valeurs.fold(0.0, min);
    final bas = minimum < 0 ? -_hautAxe(-minimum) : 0.0;

    LineChartBarData serie(
      List<FlSpot> spots,
      Color couleur, {
      List<int>? tirets,
    }) => LineChartBarData(
      spots: spots,
      color: couleur,
      barWidth: 2.5,
      dashArray: tirets,
      // Points visibles : un jour isolé (sans voisins) reste visible.
      dotData: FlDotData(
        show: true,
        getDotPainter: (_, _, _, _) =>
            FlDotCirclePainter(radius: 2.5, color: couleur, strokeWidth: 0),
      ),
    );

    return CarteSection(
      icone: Icons.show_chart,
      titre: 'Bilan énergétique',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 220,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: max(1, jours.length - 1).toDouble(),
                minY: bas,
                maxY: haut,
                gridData: _grille(context),
                borderData: FlBorderData(show: false),
                titlesData: _titres(context, jours, reserveGauche: 44),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    if (bas < 0)
                      HorizontalLine(
                        y: 0,
                        color: couleurs.outline,
                        strokeWidth: 1,
                      ),
                  ],
                ),
                lineBarsData: [
                  serie(points((j) => j.depensees), couleurDepensees),
                  serie(
                    points((j) => j.consommees),
                    couleurConsommees,
                    tirets: [8, 4],
                  ),
                  serie(points((j) => j.ecart), couleurEcart, tirets: [2, 3]),
                ],
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => couleurs.inverseSurface,
                    getTooltipItems: (touches) => [
                      for (final t in touches)
                        LineTooltipItem(
                          '${const ['Dépensées', 'Consommées', 'Écart'][t.barIndex]} '
                          '${formaterEntier(t.y)}',
                          TextStyle(color: couleurs.onInverseSurface),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Legende(
            elements: [
              ElementLegende('Dépensées', couleurDepensees, FormeLegende.trait),
              ElementLegende(
                'Consommées',
                couleurConsommees,
                FormeLegende.tirets,
              ),
              ElementLegende(
                'Écart (consommées − dépensées)',
                couleurEcart,
                FormeLegende.pointilles,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'En kcal. Les jours sans bilan ne sont pas tracés.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Répartition par catégorie (camembert)
// ---------------------------------------------------------------------------

class _CarteRepartition extends StatelessWidget {
  const _CarteRepartition({required this.vm});
  final StatistiquesViewModel vm;

  String _valeur(PartCategorie part) => vm.mesure == MesureRepartition.temps
      ? formaterDuree(Duration(minutes: part.valeur.round()))
      : '${formaterEntier(part.valeur)} kcal';

  @override
  Widget build(BuildContext context) {
    final parts = vm.repartition;
    final texte = Theme.of(context).textTheme;

    return CarteSection(
      icone: Icons.pie_chart_outline,
      titre: 'Activités par catégorie',
      action: SegmentedButton<MesureRepartition>(
        segments: [
          for (final m in MesureRepartition.values)
            ButtonSegment(value: m, label: Text(m.libelle)),
        ],
        selected: {vm.mesure},
        onSelectionChanged: (choix) => vm.choisirMesure(choix.first),
      ),
      child: parts.isEmpty
          ? const Text('Aucune activité sur la période.')
          : Column(
              children: [
                SizedBox(
                  height: 180,
                  child: PieChart(
                    PieChartData(
                      sectionsSpace: 2,
                      centerSpaceRadius: 36,
                      sections: [
                        for (final part in parts)
                          PieChartSectionData(
                            value: part.valeur,
                            color: couleurCategorie(context, part.categorie),
                            radius: 52,
                            // Pourcentage écrit sur les grandes parts.
                            title: part.pourcentage >= 8
                                ? '${part.pourcentage.round()} %'
                                : '',
                            titleStyle: texte.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Légende écrite : catégorie, valeur et pourcentage.
                for (final part in parts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Icon(
                          part.categorie.icone,
                          size: 20,
                          color: couleurCategorie(context, part.categorie),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(part.categorie.libelle)),
                        Text(
                          '${_valeur(part)} · ${part.pourcentage.round()} %',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Chiffres clés
// ---------------------------------------------------------------------------

class _CarteChiffresCles extends StatelessWidget {
  const _CarteChiffresCles({required this.vm});
  final StatistiquesViewModel vm;

  @override
  Widget build(BuildContext context) {
    final c = vm.chiffresCles;
    final distance = c.distanceKm.toStringAsFixed(1).replaceAll('.', ',');
    return CarteSection(
      icone: Icons.insights,
      titre: 'Chiffres clés (${c.nombreDeJours} jours)',
      child: Column(
        children: [
          LigneValeur(
            libelle: 'Total de pas',
            valeur: formaterEntier(c.totalPas),
          ),
          LigneValeur(
            libelle: 'Moyenne par jour',
            valeur: '${formaterEntier(c.pasParJour)} pas',
          ),
          LigneValeur(libelle: 'Distance', valeur: '$distance km'),
          LigneValeur(
            libelle: 'Calories d’activité',
            valeur: '${formaterEntier(c.caloriesActivites)} kcal',
          ),
          LigneValeur(
            libelle: 'Temps actif',
            valeur: c.tempsActif == Duration.zero
                ? '0 min'
                : formaterDuree(c.tempsActif),
          ),
          LigneValeur(
            libelle: 'Temps actif moyen par jour',
            valeur: c.tempsActifParJour.inMinutes == 0
                ? '0 min'
                : formaterDuree(c.tempsActifParJour),
          ),
          LigneValeur(
            libelle: 'Nombre d’activités',
            valeur: '${c.nombreActivites}',
          ),
        ],
      ),
    );
  }
}
