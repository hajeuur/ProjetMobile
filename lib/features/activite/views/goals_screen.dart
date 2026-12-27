import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/activity_goal.dart';
import '../models/member.dart';
import '../viewmodels/goal_viewmodel.dart';

/// Écran Objectifs : pas et étages visés par membre, avec la progression
/// du jour calculée à partir des activités d'aujourd'hui.
class GoalsScreen extends StatelessWidget {
  const GoalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<GoalViewModel>();

    Widget contenu;
    if (vm.isLoading) {
      contenu = const Center(child: CircularProgressIndicator());
    } else if (vm.errorMessage != null) {
      contenu = Center(child: Text(vm.errorMessage!));
    } else if (vm.membres.isEmpty) {
      contenu = const Center(child: Text('Aucun membre dans le foyer.'));
    } else {
      contenu = RefreshIndicator(
        onRefresh: vm.charger,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final membre in vm.membres) _CarteObjectif(membre: membre),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Objectifs')),
      body: contenu,
    );
  }
}

class _CarteObjectif extends StatelessWidget {
  const _CarteObjectif({required this.membre});

  final Member membre;

  Future<void> _modifier(BuildContext context, ActivityGoal objectif) async {
    final vm = context.read<GoalViewModel>();
    final messenger = ScaffoldMessenger.of(context);
    final valeurs = await showDialog<(int, int)>(
      context: context,
      builder: (_) =>
          _DialogueObjectif(objectif: objectif, prenom: membre.prenom),
    );
    if (valeurs == null) return;
    final ok = await vm.enregistrer(
      memberId: membre.id,
      pasVises: valeurs.$1,
      etagesVises: valeurs.$2,
    );
    messenger.showSnackBar(
      SnackBar(
        content: Text(ok ? 'Objectif enregistré' : vm.errorMessage ?? 'Erreur'),
      ),
    );
  }

  Future<void> _reinitialiser(BuildContext context) async {
    final vm = context.read<GoalViewModel>();
    final messenger = ScaffoldMessenger.of(context);
    final confirme = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Réinitialiser l’objectif ?'),
        content: Text(
          'Revenir aux valeurs par défaut : '
          '${ActivityGoal.pasParDefaut} pas et '
          '${ActivityGoal.etagesParDefaut} étages.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Non'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Réinitialiser'),
          ),
        ],
      ),
    );
    if (confirme != true) return;
    if (await vm.reinitialiser(membre.id)) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Objectif réinitialisé')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<GoalViewModel>();
    final objectif = vm.objectif(membre.id);
    final progression = vm.progression(membre.id);
    final texte = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(membre.prenom, style: texte.titleLarge)),
                Chip(
                  label: Text(
                    objectif.estParDefaut ? 'Par défaut' : 'Personnalisé',
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text('Progression d’aujourd’hui', style: texte.bodySmall),
            const SizedBox(height: 12),
            _BarreProgression(
              icone: Icons.directions_walk,
              titre: 'Pas',
              valeur: progression.pas,
              cible: objectif.pasVises,
            ),
            const SizedBox(height: 12),
            _BarreProgression(
              icone: Icons.stairs,
              titre: 'Étages',
              valeur: progression.etages,
              cible: objectif.etagesVises,
            ),
            const SizedBox(height: 8),
            // Wrap (et non Row) : si la place manque, le 2e bouton passe à la
            // ligne au lieu de déborder.
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  // Rien à réinitialiser si l'objectif est déjà par défaut.
                  onPressed: objectif.estParDefaut
                      ? null
                      : () => _reinitialiser(context),
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Réinitialiser'),
                ),

                FilledButton.tonalIcon(
                  onPressed: () => _modifier(context, objectif),
                  icon: Icon(objectif.estParDefaut ? Icons.add : Icons.edit),
                  label: Text(objectif.estParDefaut ? 'Définir' : 'Modifier'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Une barre « 3 200 / 8 000 pas » avec pourcentage.
class _BarreProgression extends StatelessWidget {
  const _BarreProgression({
    required this.icone,
    required this.titre,
    required this.valeur,
    required this.cible,
  });

  final IconData icone;
  final String titre;
  final int valeur;
  final int cible;

  @override
  Widget build(BuildContext context) {
    // Pourcentage limité à 100 % pour la barre (le texte peut dépasser).
    final ratio = cible <= 0 ? 0.0 : valeur / cible;
    final atteint = ratio >= 1;
    final couleurs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icone, size: 18),
            const SizedBox(width: 6),
            Text(titre),
            const Spacer(),
            Text('$valeur / $cible  (${(ratio * 100).round()} %)'),
            if (atteint) ...[
              const SizedBox(width: 4),
              Icon(Icons.check_circle, size: 18, color: couleurs.primary),
            ],
          ],
        ),
        const SizedBox(height: 6),
        LinearProgressIndicator(
          value: ratio.clamp(0.0, 1.0),
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    );
  }
}

/// Dialogue de saisie des pas et étages visés.
class _DialogueObjectif extends StatefulWidget {
  const _DialogueObjectif({required this.objectif, required this.prenom});

  final ActivityGoal objectif;
  final String prenom;

  @override
  State<_DialogueObjectif> createState() => _DialogueObjectifState();
}

class _DialogueObjectifState extends State<_DialogueObjectif> {
  final _formKey = GlobalKey<FormState>();
  late final _pasCtrl = TextEditingController(
    text: '${widget.objectif.pasVises}',
  );
  late final _etagesCtrl = TextEditingController(
    text: '${widget.objectif.etagesVises}',
  );

  @override
  void dispose() {
    _pasCtrl.dispose();
    _etagesCtrl.dispose();
    super.dispose();
  }

  /// Entier strictement positif obligatoire.
  String? _valider(String? texte) {
    final valeur = int.tryParse(texte ?? '');
    if (valeur == null) return 'Obligatoire';
    if (valeur <= 0) return 'Doit être > 0';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Objectif de ${widget.prenom}'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _pasCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Pas visés par jour',
                prefixIcon: Icon(Icons.directions_walk),
                border: OutlineInputBorder(),
              ),
              validator: _valider,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _etagesCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Étages visés par jour',
                prefixIcon: Icon(Icons.stairs),
                border: OutlineInputBorder(),
              ),
              validator: _valider,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.of(context)
                .pop((int.parse(_pasCtrl.text), int.parse(_etagesCtrl.text)));
          },
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
