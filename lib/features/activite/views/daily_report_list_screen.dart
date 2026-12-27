import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/daily_report.dart';
import '../viewmodels/daily_report_viewmodel.dart';
import 'daily_report_detail_screen.dart';
import 'report_generation_dialog.dart';

/// Liste des bilans journaliers.
class DailyReportListScreen extends StatelessWidget {
  const DailyReportListScreen({super.key});

  Future<void> _generer(BuildContext context) async {
    final navigateur = Navigator.of(context);
    final bilan = await genererBilanAvecDialogue(context);
    if (bilan != null) {
      // On ouvre directement le détail du bilan généré.
      navigateur.push(
        MaterialPageRoute(
          builder: (_) => DailyReportDetailScreen(bilanInitial: bilan),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<DailyReportViewModel>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Bilans'),
        actions: [
          IconButton(
            tooltip: vm.croissant
                ? 'Tri : plus ancien d’abord'
                : 'Tri : plus récent d’abord',
            icon: Icon(
              vm.croissant ? Icons.arrow_upward : Icons.arrow_downward,
            ),
            onPressed: vm.inverserTri,
          ),
        ],
      ),
      body: Column(
        children: [
          if (vm.errorMessage != null)
            MaterialBanner(
              content: Text(vm.errorMessage!),
              actions: [
                TextButton(
                  onPressed: vm.effacerErreur,
                  child: const Text('Fermer'),
                ),
              ],
            ),
          Expanded(child: _contenu(context, vm)),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _generer(context),
        icon: const Icon(Icons.assessment),
        label: const Text('Générer le bilan du jour'),
      ),
    );
  }

  Widget _contenu(BuildContext context, DailyReportViewModel vm) {
    if (vm.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    final bilans = vm.bilans;
    if (bilans.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.assessment_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                'Aucun bilan',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              const Text(
                'Appuyez sur « Générer le bilan du jour ».',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: vm.charger,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 88), // place pour le bouton
        itemCount: bilans.length,
        itemBuilder: (context, index) => _CarteBilan(bilan: bilans[index]),
      ),
    );
  }
}

class _CarteBilan extends StatelessWidget {
  const _CarteBilan({required this.bilan});

  final DailyReport bilan;

  Future<bool> _confirmer(BuildContext context) async {
    final reponse = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer ce bilan ?'),
        content: const Text(
          'Vous pourrez le régénérer plus tard depuis vos activités.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Non'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    return reponse ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.read<DailyReportViewModel>();
    final couleurs = Theme.of(context).colorScheme;
    final couleur = couleurEcart(context, bilan.ecart);

    return Dismissible(
      key: ValueKey(bilan.id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _confirmer(context),
      onDismissed: (_) async {
        final messenger = ScaffoldMessenger.of(context);
        if (await vm.supprimer(bilan)) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Bilan supprimé')),
          );
        }
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(
          color: couleurs.error,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(Icons.delete, color: couleurs.onError),
      ),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          title: Text(
            '${formaterDate(bilan.date)} · ${vm.nomMembre(bilan.memberId)}',
          ),
          subtitle: Text(
            'Consommées ${bilan.caloriesConsommees.round()} · '
            'dépensées ${bilan.caloriesDepensees.round()} kcal\n'
            'Objectif ${bilan.objectifDuJour.round()} kcal · ${bilan.pas} pas',
          ),
          isThreeLine: true,
          // Écart coloré : vert = équilibré, orange = surplus, bleu = déficit
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: couleur.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formaterEcart(bilan.ecart),
                  style: TextStyle(color: couleur, fontWeight: FontWeight.bold),
                ),
                Text(
                  libelleEcart(bilan.ecart),
                  style: TextStyle(color: couleur, fontSize: 12),
                ),
              ],
            ),
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => DailyReportDetailScreen(bilanInitial: bilan),
            ),
          ),
        ),
      ),
    );
  }
}
