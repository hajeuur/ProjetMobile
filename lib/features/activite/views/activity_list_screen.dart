import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/activity.dart';
import '../models/activity_type.dart';
import '../viewmodels/activity_viewmodel.dart';
import 'activity_form_screen.dart';
import 'exercise_screen.dart';

/// Écran principal de la Gestion 6 : liste des activités.
class ActivityListScreen extends StatelessWidget {
  const ActivityListScreen({super.key});

  /// Ouvre le formulaire (ajout si [activite] est null, sinon modification).
  Future<void> _ouvrirFormulaire(
    BuildContext context, {
    Activity? activite,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final enregistre = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ActivityFormScreen(activite: activite)),
    );
    if (enregistre == true) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            activite == null ? 'Activité ajoutée' : 'Activité modifiée',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // context.watch : l'écran se reconstruit à chaque notifyListeners().
    final vm = context.watch<ActivityViewModel>();

    return Scaffold(
      appBar: AppBar(
        title: Text('Activités (${vm.nombreTotal})'),
        actions: [
          IconButton(
            tooltip: 'Exercice (séance en direct)',
            icon: const Icon(Icons.timer_outlined),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const ExerciseScreen())),
          ),
          _MenuTri(vm: vm),
        ],
      ),
      body: Column(
        children: [
          _BarreRechercheEtFiltre(vm: vm),
          _FiltreCategorie(vm: vm),
          if (vm.errorMessage != null) _BandeauErreur(vm: vm),
          Expanded(child: _contenu(context, vm)),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _ouvrirFormulaire(context),
        tooltip: 'Ajouter une activité',
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _contenu(BuildContext context, ActivityViewModel vm) {
    if (vm.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final activites = vm.activities;

    if (activites.isEmpty) {
      // Deux cas : aucune activité du tout, ou aucune ne correspond au filtre.
      final message = vm.nombreTotal == 0
          ? 'Appuyez sur + pour en ajouter une.'
          : 'Aucune activité ne correspond à la recherche ou au filtre.';
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.directions_walk,
                size: 64,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                'Aucune activité',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(message, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    // Tirer vers le bas pour recharger depuis la base.
    return RefreshIndicator(
      onRefresh: vm.charger,
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 88), // place pour le bouton +
        itemCount: activites.length,
        itemBuilder: (context, index) {
          final activite = activites[index];
          return _CarteActiviteSupprimable(
            activite: activite,
            nomMembre: vm.nomMembre(activite.memberId),
            onTap: () => _ouvrirFormulaire(context, activite: activite),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Menu de tri (en haut à droite)
// ---------------------------------------------------------------------------

class _MenuTri extends StatelessWidget {
  const _MenuTri({required this.vm});

  final ActivityViewModel vm;

  static const _libelles = {
    CritereTri.date: 'Date',
    CritereTri.duree: 'Durée',
    CritereTri.calories: 'Calories',
  };

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<(CritereTri, bool)>(
      tooltip: 'Trier',
      icon: const Icon(Icons.sort),
      onSelected: (choix) => vm.changerTri(choix.$1, croissant: choix.$2),
      itemBuilder: (context) => [
        // Pour chaque critère : une entrée croissante et une décroissante.
        for (final critere in CritereTri.values)
          for (final croissant in [false, true])
            CheckedPopupMenuItem(
              value: (critere, croissant),
              checked: vm.critereTri == critere && vm.croissant == croissant,
              child: Text(
                '${_libelles[critere]} '
                '${croissant ? '(croissant)' : '(décroissant)'}',
              ),
            ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Barre de recherche + filtre par membre
// ---------------------------------------------------------------------------

class _BarreRechercheEtFiltre extends StatelessWidget {
  const _BarreRechercheEtFiltre({required this.vm});

  final ActivityViewModel vm;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Rechercher une activité…',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: vm.changerRecherche,
            ),
          ),
          const SizedBox(width: 8),
          DropdownButton<int?>(
            value: vm.membreFiltre,
            hint: const Text('Membre'),
            underline: const SizedBox.shrink(),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('Tous')),
              for (final membre in vm.membres)
                DropdownMenuItem<int?>(
                  value: membre.id,
                  child: Text(membre.prenom),
                ),
            ],
            onChanged: vm.changerMembreFiltre,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Filtre par catégorie (puces qui défilent horizontalement)
// ---------------------------------------------------------------------------

class _FiltreCategorie extends StatelessWidget {
  const _FiltreCategorie({required this.vm});

  final ActivityViewModel vm;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              label: const Text('Toutes'),
              selected: vm.categorieFiltre == null,
              onSelected: (_) => vm.changerCategorieFiltre(null),
            ),
          ),
          for (final categorie in CategorieActivite.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                avatar: Icon(categorie.icone, size: 18),
                label: Text(categorie.libelle),
                selected: vm.categorieFiltre == categorie,
                // Un 2e appui sur la puce choisie enlève le filtre.
                onSelected: (choisie) =>
                    vm.changerCategorieFiltre(choisie ? categorie : null),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bandeau d'erreur (avec bouton pour réessayer et pour fermer)
// ---------------------------------------------------------------------------

class _BandeauErreur extends StatelessWidget {
  const _BandeauErreur({required this.vm});

  final ActivityViewModel vm;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: couleurs.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              vm.errorMessage!,
              style: TextStyle(color: couleurs.onErrorContainer),
            ),
          ),
          IconButton(
            tooltip: 'Réessayer',
            icon: const Icon(Icons.refresh),
            color: couleurs.onErrorContainer,
            onPressed: vm.charger,
          ),
          IconButton(
            tooltip: 'Fermer',
            icon: const Icon(Icons.close),
            color: couleurs.onErrorContainer,
            onPressed: vm.effacerErreur,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Carte d'une activité, que l'on peut glisser pour supprimer
// ---------------------------------------------------------------------------

class _CarteActiviteSupprimable extends StatelessWidget {
  const _CarteActiviteSupprimable({
    required this.activite,
    required this.nomMembre,
    required this.onTap,
  });

  final Activity activite;
  final String nomMembre;
  final VoidCallback onTap;

  /// Demande confirmation avant la suppression.
  Future<bool> _confirmer(BuildContext context) async {
    final reponse = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Supprimer l’activité ?'),
        content: const Text('Cette activité sera supprimée.'),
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
    return reponse ?? false; // fermé sans choisir = on ne supprime pas
  }

  Future<void> _supprimer(BuildContext context) async {
    // On récupère ces objets AVANT les await (le contexte peut disparaître).
    final vm = context.read<ActivityViewModel>();
    final messenger = ScaffoldMessenger.of(context);

    final ok = await vm.supprimer(activite);
    if (!ok) return;

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Activité supprimée'),
        action: SnackBarAction(
          label: 'Annuler',
          onPressed: () => vm.annulerSuppression(activite),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Dismissible(
      key: ValueKey(activite.id),
      direction: DismissDirection.endToStart, // glisser vers la gauche
      confirmDismiss: (_) => _confirmer(context),
      onDismissed: (_) => _supprimer(context),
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
      child: _CarteActivite(
        activite: activite,
        nomMembre: nomMembre,
        onTap: onTap,
      ),
    );
  }
}

class _CarteActivite extends StatelessWidget {
  const _CarteActivite({
    required this.activite,
    required this.nomMembre,
    required this.onTap,
  });

  final Activity activite;
  final String nomMembre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final type = ActivityType.depuisCle(activite.type);
    final couleurs = Theme.of(context).colorScheme;
    final texte = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: couleurs.primaryContainer,
                foregroundColor: couleurs.onPrimaryContainer,
                child: Icon(type.icone),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Ligne 1 : type + badge capteur/manuel
                    Row(
                      children: [
                        Expanded(
                          child: Text(type.libelle, style: texte.titleMedium),
                        ),
                        _BadgeSource(source: activite.source),
                      ],
                    ),
                    const SizedBox(height: 2),
                    // Ligne 2 : membre + date
                    Text(
                      '$nomMembre · ${formaterDateHeure(activite.debut)}',
                      style: texte.bodySmall,
                    ),
                    if (activite.description != null)
                      Text(
                        activite.description!,
                        style: texte.bodySmall?.copyWith(
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    const SizedBox(height: 8),
                    // Ligne 3 : les chiffres utiles pour CE type d'activité
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: _infos(activite, type),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Choisit les informations à afficher selon le type (catalogue).
/// Une valeur non nulle est toujours affichée (ex. pas d'une ancienne saisie).
List<Widget> _infos(Activity activite, ActivityType type) {
  final infos = <Widget>[
    _Info(icone: Icons.timer_outlined, texte: formaterDuree(activite.duree)),
  ];
  if (type.aLeChamp(ChampActivite.pas) || activite.pas > 0) {
    infos.add(
      _Info(icone: Icons.directions_walk, texte: '${activite.pas} pas'),
    );
  }
  if (type.aLeChamp(ChampActivite.etages) || activite.etages > 0) {
    infos.add(
      _Info(icone: Icons.stairs_outlined, texte: '${activite.etages} étages'),
    );
  }
  final km = activite.distanceKm;
  if (km != null) {
    // Natation en mètres, le reste en km.
    final texteDistance = type.aLeChamp(ChampActivite.distanceM)
        ? '${(km * 1000).round()} m'
        : '${km.toStringAsFixed(km < 10 ? 2 : 1)} km';
    infos.add(_Info(icone: Icons.straighten, texte: texteDistance));
  }
  final intensite = activite.intensite;
  if (intensite != null) {
    infos.add(_Info(icone: Icons.speed, texte: intensite.libelle));
  }
  infos.add(
    _Info(
      icone: Icons.local_fire_department_outlined,
      texte: '${activite.calories.toStringAsFixed(0)} kcal',
    ),
  );
  return infos;
}

/// Petit badge « Capteur » ou « Manuel ».
class _BadgeSource extends StatelessWidget {
  const _BadgeSource({required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final estCapteur = source == 'capteur';
    final fond = estCapteur
        ? couleurs.tertiaryContainer
        : couleurs.secondaryContainer;
    final encre = estCapteur
        ? couleurs.onTertiaryContainer
        : couleurs.onSecondaryContainer;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: fond,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(estCapteur ? Icons.sensors : Icons.edit, size: 14, color: encre),
          const SizedBox(width: 4),
          Text(
            estCapteur ? 'Capteur' : 'Manuel',
            style: TextStyle(fontSize: 12, color: encre),
          ),
        ],
      ),
    );
  }
}

/// Une icône + un petit texte (durée, pas, étages, calories).
class _Info extends StatelessWidget {
  const _Info({required this.icone, required this.texte});

  final IconData icone;
  final String texte;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, size: 16),
        const SizedBox(width: 4),
        Text(texte, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}
