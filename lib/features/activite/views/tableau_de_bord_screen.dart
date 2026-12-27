import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/activity.dart';
import '../models/activity_type.dart';
import '../services/statistiques.dart';
import '../viewmodels/goal_viewmodel.dart';
import '../viewmodels/tableau_de_bord_viewmodel.dart';
import 'daily_report_detail_screen.dart';
import 'goals_screen.dart';
import 'reglages_screen.dart';
import 'fiche_membre.dart';
import 'widgets_statistiques.dart';

/// Onglet « Aujourd'hui » : le tableau de bord du jour d'un membre.
class TableauDeBordScreen extends StatelessWidget {
  const TableauDeBordScreen({super.key, this.onDemarrerSeance});

  /// Bouton « Démarrer une séance » : ouvre l'onglet Exercice.
  final VoidCallback? onDemarrerSeance;

  Future<void> _ouvrir(BuildContext context, Widget ecran) async {
    final vm = context.read<TableauDeBordViewModel>();
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ecran));
    // Objectif ou réglages modifiés : on recharge.
    await vm.charger(afficherChargement: false);
  }

  Future<void> _ouvrirObjectifs(BuildContext context) {
    // Objectifs à jour (pas du jour) avant d'ouvrir l'écran.
    context.read<GoalViewModel>().charger();
    return _ouvrir(context, const GoalsScreen());
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<TableauDeBordViewModel>();

    Widget contenu;
    if (vm.isLoading) {
      contenu = const Center(child: CircularProgressIndicator());
    } else if (vm.erreur != null) {
      contenu = MessageCentre(icone: Icons.error_outline, texte: vm.erreur!);
    } else if (vm.membre == null) {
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
            _CartePas(vm: vm, onObjectifs: () => _ouvrirObjectifs(context)),
            _CarteCalories(vm: vm),
            _CarteActivite(vm: vm),
            _CarteRecommandation(vm: vm),
            _CarteDernieresActivites(
              vm: vm,
              onDemarrerSeance: onDemarrerSeance,
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Aujourd’hui'),
        actions: [
          IconButton(
            tooltip: 'Objectifs',
            icon: const Icon(Icons.flag_outlined),
            onPressed: () => _ouvrirObjectifs(context),
          ),
          IconButton(
            tooltip: 'Réglages',
            icon: const Icon(Icons.settings),
            onPressed: () => _ouvrir(context, const ReglagesScreen()),
          ),
        ],
      ),
      body: contenu,
    );
  }
}

// ---------------------------------------------------------------------------
// Pas et étages
// ---------------------------------------------------------------------------

class _CartePas extends StatelessWidget {
  const _CartePas({required this.vm, required this.onObjectifs});

  final TableauDeBordViewModel vm;
  final VoidCallback onObjectifs;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final couleurs = Theme.of(context).colorScheme;
    final p = progression(vm.pas, vm.objectifPas);
    final atteint = vm.objectifPas > 0 && vm.pas >= vm.objectifPas;

    return CarteSection(
      icone: Icons.directions_walk,
      titre: 'Pas du jour',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AnneauProgression(
                valeur: p,
                taille: 112,
                // Le pourcentage est écrit : la couleur ne suffit pas.
                centre: Text(
                  '${(p * 100).round()} %',
                  style: texte.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formaterEntier(vm.pas),
                      style: texte.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text('sur ${formaterEntier(vm.objectifPas)} pas'),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          atteint ? Icons.check_circle : Icons.flag_outlined,
                          size: 18,
                          color: atteint ? couleurs.primary : couleurs.outline,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            atteint
                                ? 'Objectif atteint'
                                : 'Encore ${formaterEntier(vm.objectifPas - vm.pas)} pas',
                            style: texte.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Étages : barre de progression + texte.
          Row(
            children: [
              const Icon(Icons.stairs_outlined, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Étages : ${vm.etages} / ${vm.objectifEtages}',
                  style: texte.bodyMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progression(vm.etages, vm.objectifEtages),
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onObjectifs,
              icon: const Icon(Icons.flag_outlined),
              label: const Text('Objectifs'),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Calories
// ---------------------------------------------------------------------------

class _CarteCalories extends StatelessWidget {
  const _CarteCalories({required this.vm});

  final TableauDeBordViewModel vm;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final depensees = vm.depensees;
    final consommees = vm.consommees;
    final ecart = vm.ecart;

    return CarteSection(
      icone: Icons.local_fire_department_outlined,
      titre: 'Calories',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LigneValeur(
            libelle: 'Dépensées (BMR + activités)',
            valeur: depensees == null
                ? '—'
                : '${formaterEntier(depensees)} kcal',
          ),
          LigneValeur(
            libelle: 'dont activités',
            valeur: '${formaterEntier(vm.caloriesActivites)} kcal',
          ),
          if (vm.profilIncomplet != null && vm.membreId != null)
            CompleterProfil(
              message: vm.profilIncomplet!,
              memberId: vm.membreId!,
            ),
          const Divider(height: 20),
          LigneValeur(
            libelle: 'Consommées',
            valeur: consommees == null
                ? '—'
                : '${formaterEntier(consommees)} kcal',
          ),
          if (consommees == null)
            Text(
              'Pas encore de bilan aujourd’hui (onglet Bilans).',
              style: texte.bodySmall,
            ),
          if (ecart != null) ...[
            const SizedBox(height: 8),
            _Ecart(ecart: ecart),
          ],
        ],
      ),
    );
  }
}

/// Écart avec sa couleur, une icône ET un texte (Surplus, Déficit…).
class _Ecart extends StatelessWidget {
  const _Ecart({required this.ecart});
  final double ecart;

  @override
  Widget build(BuildContext context) {
    final couleur = couleurEcart(context, ecart);
    final icone = ecart > 0
        ? Icons.trending_up
        : (ecart < 0 ? Icons.trending_down : Icons.trending_flat);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: couleur.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icone, color: couleur),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Écart ${formaterEcart(ecart)} · ${libelleEcart(ecart)}',
              style: TextStyle(color: couleur, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Temps actif et intensité
// ---------------------------------------------------------------------------

class _CarteActivite extends StatelessWidget {
  const _CarteActivite({required this.vm});
  final TableauDeBordViewModel vm;

  @override
  Widget build(BuildContext context) {
    return CarteSection(
      icone: Icons.timer_outlined,
      titre: 'Activité',
      child: Column(
        children: [
          LigneValeur(
            libelle: 'Temps actif',
            valeur: vm.nombreActivitesDuJour == 0
                ? '0 min'
                : formaterDuree(vm.tempsActifDuJour),
          ),
          LigneValeur(
            libelle: 'Intensité dominante',
            valeur: vm.intensite?.libelle ?? '—',
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recommandation
// ---------------------------------------------------------------------------

class _CarteRecommandation extends StatelessWidget {
  const _CarteRecommandation({required this.vm});
  final TableauDeBordViewModel vm;

  @override
  Widget build(BuildContext context) {
    return CarteSection(
      icone: Icons.lightbulb_outline,
      titre: 'Recommandation du jour',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final reco in vm.recommandations)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.chevron_right, size: 20),
                  const SizedBox(width: 4),
                  Expanded(child: Text(reco)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Dernières activités + bouton « Démarrer une séance »
// ---------------------------------------------------------------------------

class _CarteDernieresActivites extends StatelessWidget {
  const _CarteDernieresActivites({
    required this.vm,
    required this.onDemarrerSeance,
  });

  final TableauDeBordViewModel vm;
  final VoidCallback? onDemarrerSeance;

  @override
  Widget build(BuildContext context) {
    final activites = vm.dernieresActivites;
    return CarteSection(
      icone: Icons.history,
      titre: 'Dernières activités du jour',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (activites.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Aucune activité aujourd’hui.'),
            ),
          for (final activite in activites) _LigneActivite(activite: activite),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: onDemarrerSeance,
            icon: const Icon(Icons.play_arrow),
            label: const Text('Démarrer une séance'),
          ),
        ],
      ),
    );
  }
}

class _LigneActivite extends StatelessWidget {
  const _LigneActivite({required this.activite});
  final Activity activite;

  @override
  Widget build(BuildContext context) {
    final type = ActivityType.depuisCle(activite.type);
    String deux(int n) => n.toString().padLeft(2, '0');
    final heure = '${deux(activite.debut.hour)}:${deux(activite.debut.minute)}';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(type.icone),
      title: Text(type.libelle),
      subtitle: Text(
        '$heure · ${formaterDuree(activite.dureeEffective)} · '
        '${activite.calories.round()} kcal',
      ),
    );
  }
}
