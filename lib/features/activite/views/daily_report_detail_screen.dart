import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/daily_report.dart';
import '../services/energy_calculator.dart';
import '../viewmodels/daily_report_viewmodel.dart';
import 'report_generation_dialog.dart';

/// Couleur de l'écart (mêmes seuils que les règles de recommandation) :
///   - vert   : entre −400 et +400 kcal (équilibré)
///   - orange : au-dessus de +400 kcal (surplus)
///   - bleu   : en dessous de −400 kcal (déficit)
/// Des teintes plus claires sont utilisées en thème sombre pour rester lisibles.
Color couleurEcart(BuildContext context, double ecart) {
  final sombre = Theme.of(context).brightness == Brightness.dark;
  if (ecart > seuilEcart) {
    return sombre ? Colors.orange.shade300 : Colors.orange.shade900;
  }
  if (ecart < -seuilEcart) {
    return sombre ? Colors.blue.shade300 : Colors.blue.shade800;
  }
  return sombre ? Colors.green.shade300 : Colors.green.shade800;
}

/// Libellé de l'écart : « Surplus », « Déficit » ou « Équilibré ».
String libelleEcart(double ecart) {
  if (ecart > seuilEcart) return 'Surplus';
  if (ecart < -seuilEcart) return 'Déficit';
  return 'Équilibré';
}

/// Écart avec son signe : « +535 kcal » ou « −120 kcal ».
String formaterEcart(double ecart) {
  final arrondi = ecart.round();
  return '${arrondi > 0 ? '+' : (arrondi < 0 ? '−' : '')}${arrondi.abs()} kcal';
}

/// Détail d'un bilan, avec la recommandation bien visible.
class DailyReportDetailScreen extends StatelessWidget {
  const DailyReportDetailScreen({super.key, required this.bilanInitial});

  final DailyReport bilanInitial;

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<DailyReportViewModel>();
    // Après une régénération, on affiche la nouvelle version du bilan.
    final bilan =
        vm.bilanDu(bilanInitial.memberId, bilanInitial.date) ?? bilanInitial;
    final bmr = vm.bmr(bilan.memberId, bilan.date);
    final couleurs = Theme.of(context).colorScheme;
    final texte = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('Bilan du ${formaterDate(bilan.date)}'),
        actions: [
          IconButton(
            tooltip: 'Régénérer',
            icon: const Icon(Icons.refresh),
            onPressed: () => genererBilanAvecDialogue(
              context,
              memberId: bilan.memberId,
              date: bilan.date,
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(vm.nomMembre(bilan.memberId), style: texte.headlineSmall),
          const SizedBox(height: 16),

          // ----- Recommandation (bien visible) -----
          Card(
            color: couleurs.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lightbulb, color: couleurs.onPrimaryContainer),
                      const SizedBox(width: 8),
                      Text(
                        'Recommandation',
                        style: texte.titleLarge?.copyWith(
                          color: couleurs.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final reco in bilan.recommandations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        '• $reco',
                        style: texte.titleMedium?.copyWith(
                          color: couleurs.onPrimaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // ----- Écart -----
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    'Écart (consommées − dépensées)',
                    style: texte.bodyMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formaterEcart(bilan.ecart),
                    style: texte.displaySmall?.copyWith(
                      color: couleurEcart(context, bilan.ecart),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    libelleEcart(bilan.ecart),
                    style: TextStyle(color: couleurEcart(context, bilan.ecart)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),

          // ----- Détail des chiffres -----
          Card(
            child: Column(
              children: [
                _Ligne(
                  icone: Icons.restaurant,
                  titre: 'Calories consommées',
                  valeur: '${bilan.caloriesConsommees.round()} kcal',
                ),
                _Ligne(
                  icone: Icons.local_fire_department,
                  titre: 'Calories dépensées',
                  valeur: '${bilan.caloriesDepensees.round()} kcal',
                ),
                if (bmr != null) ...[
                  _Ligne(
                    titre: 'dont métabolisme de base (BMR)',
                    valeur: '${bmr.round()} kcal',
                  ),
                  _Ligne(
                    titre: 'dont activités',
                    valeur: '${(bilan.caloriesDepensees - bmr).round()} kcal',
                  ),
                ],
                _Ligne(
                  icone: Icons.flag,
                  titre: 'Objectif du jour',
                  valeur: '${bilan.objectifDuJour.round()} kcal',
                ),
                _Ligne(
                  icone: Icons.directions_walk,
                  titre: 'Pas',
                  valeur: '${bilan.pas}',
                ),
                _Ligne(
                  icone: Icons.stairs,
                  titre: 'Étages',
                  valeur: '${bilan.etages}',
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Régénérer (↻) recalcule le bilan avec les activités actuelles '
            'de cette journée.',
            style: texte.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _Ligne extends StatelessWidget {
  const _Ligne({this.icone, required this.titre, required this.valeur});

  final IconData? icone;
  final String titre;
  final String valeur;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: icone == null, // les lignes « dont … » sont plus petites
      leading: icone == null ? const SizedBox(width: 24) : Icon(icone),
      title: Text(titre),
      trailing: Text(valeur, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}
