import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/activity_type.dart';
import '../models/member.dart';
import '../services/calories_service.dart';
import '../services/sensor_calculs.dart';
import '../services/sensor_service.dart';
import '../viewmodels/activity_viewmodel.dart';
import '../viewmodels/exercise_session_viewmodel.dart';
import '../viewmodels/reglages_viewmodel.dart';
import 'activity_form_screen.dart';

/// Séance en direct : compte à rebours 3-2-1, chrono + capteurs, résumé.
class ExerciseSessionScreen extends StatefulWidget {
  const ExerciseSessionScreen({
    super.key,
    required this.type,
    required this.membre,
    this.capteurs,
  });

  final ActivityType type;
  final Member membre;

  /// Pour les tests uniquement : de faux capteurs. null = vrais capteurs.
  final SensorService? capteurs;

  @override
  State<ExerciseSessionScreen> createState() => _ExerciseSessionScreenState();
}

class _ExerciseSessionScreenState extends State<ExerciseSessionScreen> {
  late final ExerciseSessionViewModel _vm = ExerciseSessionViewModel(
    type: widget.type,
    membre: widget.membre,
    // Les capteurs désactivés dans les Réglages ne sont pas écoutés.
    capteurs:
        widget.capteurs ??
        SensorService(reglages: context.read<ReglagesViewModel>().reglages),
    caloriesService: context.read<CaloriesService>(),
  );

  @override
  void initState() {
    super.initState();
    _garderEcranAllume(true);
    // Après le premier affichage : permission, puis compte à rebours.
    WidgetsBinding.instance.addPostFrameCallback((_) => _preparer());
  }

  @override
  void dispose() {
    _garderEcranAllume(false);
    _vm.dispose(); // arrête aussi les capteurs
    super.dispose();
  }

  /// Écran toujours allumé pendant la séance (wakelock_plus).
  Future<void> _garderEcranAllume(bool actif) async {
    try {
      actif ? await WakelockPlus.enable() : await WakelockPlus.disable();
    } catch (_) {
      // Sans importance si ça échoue : la séance continue.
    }
  }

  Future<void> _preparer() async {
    await _verifierPermission();
    if (mounted) _vm.lancerCompteARebours();
  }

  /// Demande l'autorisation « Activité physique » en expliquant pourquoi.
  /// Si elle est refusée, la séance continue : les pas sont alors comptés
  /// avec l'accéléromètre.
  Future<void> _verifierPermission() async {
    final statut = await SensorService.statutPermissionActivite();
    if (statut.isGranted || statut.isLimited || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    if (statut.isPermanentlyDenied || statut.isRestricted) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Autorisation « Activité physique » refusée : '
            'les pas seront estimés avec l’accéléromètre.',
          ),
        ),
      );
      return;
    }

    final accepte = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.directions_walk),
        title: const Text('Autorisation « Activité physique »'),
        content: const Text(
          'PanierMalin utilise le podomètre de votre téléphone pour compter '
          'vos pas pendant la séance. Sans cette autorisation, les pas seront '
          'estimés avec l’accéléromètre, de façon moins précise.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Plus tard'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Autoriser'),
          ),
        ],
      ),
    );
    if (accepte == true) await SensorService.demanderPermissionActivite();
  }

  // ---------------------------------------------------------------------------
  // Actions du résumé
  // ---------------------------------------------------------------------------

  Future<void> _enregistrer() async {
    final activites = context.read<ActivityViewModel>();
    final messenger = ScaffoldMessenger.of(context);
    final navigateur = Navigator.of(context);
    final ok = await activites.ajouter(_vm.construireActivite());
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok ? 'Séance enregistrée' : activites.errorMessage ?? 'Erreur',
        ),
      ),
    );
    if (ok) navigateur.popUntil((route) => route.isFirst);
  }

  Future<void> _modifier() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigateur = Navigator.of(context);
    final enregistre = await navigateur.push<bool>(
      MaterialPageRoute(
        builder: (_) => ActivityFormScreen(brouillon: _vm.construireActivite()),
      ),
    );
    if (enregistre == true) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Séance enregistrée')),
      );
      navigateur.popUntil((route) => route.isFirst);
    }
  }

  /// Supprimer (résumé) ou abandonner (pendant la séance) : avec confirmation.
  Future<void> _confirmerAbandon() async {
    final navigateur = Navigator.of(context);
    final resume = _vm.phase == PhaseSeance.resume;
    final quitter = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          resume ? 'Supprimer la séance ?' : 'Abandonner la séance ?',
        ),
        content: const Text('Cette séance ne sera pas enregistrée.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(resume ? 'Supprimer' : 'Abandonner'),
          ),
        ],
      ),
    );
    if (quitter == true) navigateur.pop();
  }

  @override
  Widget build(BuildContext context) {
    // PopScope : le bouton « retour » demande confirmation.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (dejaQuitte, _) {
        if (!dejaQuitte) _confirmerAbandon();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.type.libelle)),
        // ListenableBuilder : redessine à chaque notifyListeners() du ViewModel.
        body: ListenableBuilder(
          listenable: _vm,
          builder: (context, _) => switch (_vm.phase) {
            PhaseSeance.compteARebours => _CompteARebours(vm: _vm),
            PhaseSeance.enCours => _VueEnCours(
              vm: _vm,
              onTerminer: _vm.terminer,
            ),
            PhaseSeance.resume => _VueResume(
              vm: _vm,
              onEnregistrer: _enregistrer,
              onModifier: _modifier,
              onSupprimer: _confirmerAbandon,
            ),
          },
        ),
      ),
    );
  }
}

// =============================================================================
// Compte à rebours animé
// =============================================================================

class _CompteARebours extends StatelessWidget {
  const _CompteARebours({required this.vm});

  final ExerciseSessionViewModel vm;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Préparez-vous…', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 24),
          // AnimatedSwitcher anime le changement de chiffre (zoom + fondu).
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 400),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: Tween(begin: 2.0, end: 1.0).animate(animation),
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: Text(
              '${vm.compteARebours}',
              // La clé change à chaque chiffre : c'est ce qui déclenche l'animation.
              key: ValueKey(vm.compteARebours),
              style: TextStyle(
                fontSize: 140,
                fontWeight: FontWeight.bold,
                color: couleurs.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Séance en cours
// =============================================================================

class _VueEnCours extends StatelessWidget {
  const _VueEnCours({required this.vm, required this.onTerminer});

  final ExerciseSessionViewModel vm;
  final VoidCallback onTerminer;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final capteurs = vm.capteurs;
    final repos = vm.reposRestant;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // ----- Chrono -----
              Center(
                child: Text(
                  formaterChrono(vm.dureeActive),
                  style: texte.displayLarge?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Center(
                child: Text(
                  vm.enCours ? 'En cours' : 'En pause',
                  style: texte.titleMedium,
                ),
              ),
              const SizedBox(height: 16),

              // ----- Métriques selon l'activité -----
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _Mesure(
                    icone: Icons.local_fire_department,
                    libelle: 'Calories',
                    valeur: '${vm.calories} kcal',
                  ),
                  if (vm.afficheDistance) ...[
                    _Mesure(
                      icone: Icons.directions_walk,
                      libelle: 'Pas',
                      valeur: '${vm.pas}',
                    ),
                    _Mesure(
                      icone: Icons.straighten,
                      libelle: 'Distance',
                      valeur: '${vm.distance.toStringAsFixed(2)} km',
                    ),
                    _Mesure(
                      icone: Icons.speed,
                      libelle: 'Rythme',
                      valeur: formaterRythme(vm.rythme),
                    ),
                  ],
                  if (vm.afficheEtages) ...[
                    _Mesure(
                      icone: Icons.stairs,
                      libelle: 'Étages',
                      valeur: capteurs.etatBarometre != EtatCapteur.disponible
                          ? '—'
                          : '${vm.etages}',
                    ),
                    _Mesure(
                      icone: Icons.directions_walk,
                      libelle: 'Pas',
                      valeur: '${vm.pas}',
                    ),
                  ],
                  if (vm.estMusculation)
                    _Mesure(
                      icone: Icons.fitness_center,
                      libelle: 'Séries',
                      valeur: '${vm.series}',
                    ),
                  if (vm.afficheIntensite)
                    _Mesure(
                      icone: Icons.speed,
                      libelle: 'Intensité',
                      valeur: vm.intensiteDuMoment.libelle,
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // ----- Infos sur les capteurs -----
              if (vm.afficheDistance || vm.afficheEtages)
                Text(
                  capteurs.pasParAccelerometre
                      ? 'Pas estimés avec l’accéléromètre.'
                      : 'Pas comptés par le podomètre.',
                  textAlign: TextAlign.center,
                  style: texte.bodySmall,
                ),
              if (vm.afficheEtages &&
                  (capteurs.etatBarometre == EtatCapteur.indisponible ||
                      capteurs.etatBarometre == EtatCapteur.desactive))
                Text(
                  capteurs.etatBarometre == EtatCapteur.desactive
                      ? 'Baromètre désactivé dans les Réglages : étages non '
                            'mesurés.'
                      : 'Baromètre non disponible : étages non mesurés.',
                  textAlign: TextAlign.center,
                  style: texte.bodySmall,
                ),

              // ----- Musculation : +1 série et repos -----
              if (vm.estMusculation) ...[
                const SizedBox(height: 16),
                if (repos == null)
                  FilledButton.icon(
                    onPressed: vm.ajouterSerie,
                    icon: const Icon(Icons.add),
                    label: const Text('+1 série'),
                  )
                else
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.hourglass_bottom),
                      title: Text('Repos : ${formaterChrono(repos)}'),
                      trailing: TextButton(
                        onPressed: vm.passerRepos,
                        child: const Text('Passer'),
                      ),
                    ),
                  ),
              ],

              // ----- Segments -----
              if (vm.segments.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Segments', style: texte.titleMedium),
                for (final segment in vm.segments.reversed.take(3))
                  _LigneSegment(segment: segment),
              ],
            ],
          ),
        ),

        // ----- Boutons -----
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            // 3 boutons de même largeur (≈ 105 dp sur un petit écran) : le
            // texte est réduit automatiquement s'il ne tient pas.
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: vm.enCours ? vm.ajouterSegment : null,
                    icon: const Icon(Icons.flag),
                    label: const _LibelleBouton('Segment'),
                    style: _styleBoutonCompact,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: vm.pauseOuReprendre,
                    icon: Icon(vm.enCours ? Icons.pause : Icons.play_arrow),
                    label: _LibelleBouton(vm.enCours ? 'Pause' : 'Reprendre'),
                    style: _styleBoutonCompact,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onTerminer,
                    icon: const Icon(Icons.stop),
                    label: const _LibelleBouton('Terminer'),
                    style: _styleBoutonCompact,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Résumé
// =============================================================================

class _VueResume extends StatelessWidget {
  const _VueResume({
    required this.vm,
    required this.onEnregistrer,
    required this.onModifier,
    required this.onSupprimer,
  });

  final ExerciseSessionViewModel vm;
  final VoidCallback onEnregistrer;
  final VoidCallback onModifier;
  final VoidCallback onSupprimer;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final debut = vm.debut;
    final fin = vm.fin;
    final pauses = (debut != null && fin != null)
        ? fin.difference(debut) - vm.dureeActive
        : Duration.zero;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Résumé de la séance', style: texte.headlineSmall),
              Text(vm.membre.prenom, style: texte.bodyMedium),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Mesure(
                    icone: Icons.timer,
                    libelle: 'Durée active',
                    valeur: formaterChrono(vm.dureeActive),
                  ),
                  if (pauses.inSeconds > 0)
                    _Mesure(
                      icone: Icons.pause_circle_outline,
                      libelle: 'Pauses',
                      valeur: formaterChrono(pauses),
                    ),
                  _Mesure(
                    icone: Icons.local_fire_department,
                    libelle: 'Calories',
                    valeur: '${vm.calories} kcal',
                  ),
                  _Mesure(
                    icone: Icons.directions_walk,
                    libelle: 'Pas',
                    valeur: '${vm.pas}',
                  ),
                  if (vm.afficheDistance) ...[
                    _Mesure(
                      icone: Icons.straighten,
                      libelle: 'Distance',
                      valeur: '${vm.distance.toStringAsFixed(2)} km',
                    ),
                    _Mesure(
                      icone: Icons.speed,
                      libelle: 'Rythme moyen',
                      valeur: formaterRythme(vm.rythme),
                    ),
                  ],
                  if (vm.afficheEtages)
                    _Mesure(
                      icone: Icons.stairs,
                      libelle: 'Étages',
                      valeur: '${vm.etages}',
                    ),
                  if (vm.type.aLeChamp(ChampActivite.intensite))
                    _Mesure(
                      icone: Icons.speed,
                      libelle: 'Intensité',
                      valeur: vm.intensiteDominante.libelle,
                    ),
                  if (vm.estMusculation)
                    _Mesure(
                      icone: Icons.fitness_center,
                      libelle: 'Séries',
                      valeur: '${vm.series}',
                    ),
                ],
              ),
              // Source des calories (API Ninjas, cache ou estimation MET).
              const SizedBox(height: 8),
              Row(
                children: [
                  if (vm.rechercheCaloriesEnCours) ...[
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                  ] else ...[
                    const Icon(Icons.local_fire_department, size: 16),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      // L'icône 🔥 indique déjà qu'il s'agit des calories.
                      vm.texteSourceCalories,
                      style: texte.bodySmall,
                    ),
                  ),
                ],
              ),
              if (debut != null && fin != null) ...[
                const SizedBox(height: 12),
                Text(
                  'De ${formaterDateHeure(debut)} '
                  'à ${formaterDateHeure(fin).split(' ').last}',
                ),
              ],
              if (vm.segments.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Segments', style: texte.titleMedium),
                for (final segment in vm.segments)
                  _LigneSegment(segment: segment),
              ],
            ],
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            // Petits écrans : « Enregistrer » en grand bouton pleine largeur,
            // puis Modifier et Supprimer côte à côte en dessous (chacun prend
            // la moitié de la largeur, donc rien ne peut déborder).
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  onPressed: vm.dureeActive.inSeconds > 0
                      ? onEnregistrer
                      : null,
                  icon: const Icon(Icons.check),
                  label: const Text('Enregistrer'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onModifier,
                        icon: const Icon(Icons.edit),
                        label: const _LibelleBouton('Modifier'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: onSupprimer,
                        icon: const Icon(Icons.delete_outline),
                        label: const _LibelleBouton('Supprimer'),
                        style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// Petits widgets
// =============================================================================

/// Boutons plus serrés (marges intérieures réduites) pour les rangées de 3.
final ButtonStyle _styleBoutonCompact = ButtonStyle(
  padding: WidgetStateProperty.all(
    const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
  ),
);

/// Texte de bouton qui rétrécit au lieu de déborder sur un petit écran
/// (FittedBox réduit la taille du texte s'il manque de place).
/// Les boutons « .icon » de Flutter placent déjà le libellé dans un
/// Flexible : la largeur disponible est donc bien limitée.
class _LibelleBouton extends StatelessWidget {
  const _LibelleBouton(this.texte);

  final String texte;

  @override
  Widget build(BuildContext context) {
    return FittedBox(fit: BoxFit.scaleDown, child: Text(texte, maxLines: 1));
  }
}

/// Formate une durée en « hh:mm:ss ».
String formaterChrono(Duration d) {
  String deuxChiffres(int n) => n.toString().padLeft(2, '0');
  return '${deuxChiffres(d.inHours)}:'
      '${deuxChiffres(d.inMinutes % 60)}:'
      '${deuxChiffres(d.inSeconds % 60)}';
}

/// Une tuile « icône + libellé + valeur ».
class _Mesure extends StatelessWidget {
  const _Mesure({
    required this.icone,
    required this.libelle,
    required this.valeur,
  });

  final IconData icone;
  final String libelle;
  final String valeur;

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    return SizedBox(
      width: 150, // 2 tuiles par ligne sur un écran de 360 dp
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Icon(icone),
              const SizedBox(height: 4),
              Text(valeur, style: texte.titleLarge),
              Text(libelle, style: texte.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _LigneSegment extends StatelessWidget {
  const _LigneSegment({required this.segment});

  final Segment segment;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      leading: CircleAvatar(radius: 14, child: Text('${segment.numero}')),
      title: Text(formaterChrono(segment.duree)),
      trailing: Text('${segment.pas} pas'),
    );
  }
}
