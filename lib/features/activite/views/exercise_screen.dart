import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/activity_type.dart';
import '../models/member.dart';
import '../viewmodels/activity_viewmodel.dart';
import 'api_settings_screen.dart';
import 'exercise_session_screen.dart';
import 'sensor_diagnostic_screen.dart';

/// Écran Exercice : choisir l'activité d'une séance en direct.
///
/// En haut : la recherche et les 4 dernières activités utilisées.
/// En dessous : la grille des catégories du catalogue.
class ExerciseScreen extends StatefulWidget {
  const ExerciseScreen({super.key});

  @override
  State<ExerciseScreen> createState() => _ExerciseScreenState();
}

class _ExerciseScreenState extends State<ExerciseScreen> {
  String _recherche = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Exercice'),
        actions: [
          IconButton(
            tooltip: 'Réglages',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ApiSettingsScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Diagnostic des capteurs',
            icon: const Icon(Icons.sensors),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SensorDiagnosticScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Rechercher une activité…',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (texte) => setState(() => _recherche = texte),
            ),
          ),
          Expanded(
            child: _recherche.trim().isEmpty
                ? const _Accueil()
                : _ListeActivites(types: ActivityType.rechercher(_recherche)),
          ),
        ],
      ),
    );
  }
}

/// Ouvre la séance en direct pour l'activité choisie.
///
/// Il faut savoir QUI fait la séance (poids pour les calories, taille pour
/// la distance) : s'il y a plusieurs membres, on demande lequel.
Future<void> demarrerSeance(BuildContext context, ActivityType type) async {
  final navigateur = Navigator.of(context);
  final membres = context.read<ActivityViewModel>().membres;

  if (membres.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Aucun membre dans le foyer.')),
    );
    return;
  }

  final Member? membre = membres.length == 1
      ? membres.first
      : await showDialog<Member>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Qui fait la séance ?'),
            children: [
              for (final m in membres)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(m),
                  child: Text(m.prenom),
                ),
            ],
          ),
        );
  if (membre == null) return; // annulé

  navigateur.push(
    MaterialPageRoute(
      builder: (_) => ExerciseSessionScreen(type: type, membre: membre),
    ),
  );
}

/// Vue sans recherche : récentes + grille des catégories.
class _Accueil extends StatelessWidget {
  const _Accueil();

  @override
  Widget build(BuildContext context) {
    final recentes = context.watch<ActivityViewModel>().activitesRecentes;
    final texte = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        if (recentes.isNotEmpty) ...[
          Text('Récentes', style: texte.titleMedium),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final type in recentes)
                Expanded(child: _TuileRecente(type: type)),
              // Cases vides pour garder la même largeur s'il y en a moins de 4.
              for (var i = recentes.length; i < 4; i++)
                const Expanded(child: SizedBox()),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Text('Catégories', style: texte.titleMedium),
        const SizedBox(height: 8),
        GridView(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            // Hauteur des cartes : 56 dp (marges + icône) + la place du texte
            // (titre sur 2 lignes + nombre d'activités), qui grandit avec le
            // réglage « Taille de police » du téléphone.
            mainAxisExtent: 56 + MediaQuery.textScalerOf(context).scale(60),
          ),
          shrinkWrap: true, // la grille est dans une ListView
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final categorie in CategorieActivite.values)
              _CarteCategorie(categorie: categorie),
          ],
        ),
      ],
    );
  }
}

class _TuileRecente extends StatelessWidget {
  const _TuileRecente({required this.type});

  final ActivityType type;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => demarrerSeance(context, type),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Column(
            children: [
              Icon(type.icone),
              const SizedBox(height: 4),
              Text(
                type.libelle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CarteCategorie extends StatelessWidget {
  const _CarteCategorie({required this.categorie});

  final CategorieActivite categorie;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final nombre = ActivityType.rechercher('', categorie: categorie).length;

    return Card(
      color: couleurs.primaryContainer,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => _EcranCategorie(categorie: categorie),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(categorie.icone, color: couleurs.onPrimaryContainer),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    categorie.libelle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(color: couleurs.onPrimaryContainer),
                  ),
                  Text(
                    '$nombre activités',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: couleurs.onPrimaryContainer),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Les activités d'une catégorie.
class _EcranCategorie extends StatelessWidget {
  const _EcranCategorie({required this.categorie});

  final CategorieActivite categorie;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(categorie.libelle)),
      body: _ListeActivites(
        types: ActivityType.rechercher('', categorie: categorie),
      ),
    );
  }
}

/// Liste d'activités du catalogue : un appui démarre la séance.
class _ListeActivites extends StatelessWidget {
  const _ListeActivites({required this.types});

  final List<ActivityType> types;

  @override
  Widget build(BuildContext context) {
    if (types.isEmpty) {
      return const Center(child: Text('Aucune activité trouvée'));
    }
    return ListView.builder(
      itemCount: types.length,
      itemBuilder: (context, index) {
        final type = types[index];
        return ListTile(
          leading: Icon(type.icone),
          title: Text(type.libelle),
          subtitle: Text(type.categorie.libelle),
          trailing: const Icon(Icons.play_arrow),
          onTap: () => demarrerSeance(context, type),
        );
      },
    );
  }
}
