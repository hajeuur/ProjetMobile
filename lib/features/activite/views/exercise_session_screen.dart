import 'dart:async';

import 'package:flutter/material.dart';

import '../models/activity_type.dart';
import 'activity_form_screen.dart';

/// Séance en direct : un chronomètre avec Pause / Reprendre / Terminer.
///
/// « Terminer » ouvre le formulaire pré-rempli (activité, début, durée) pour
/// vérifier puis enregistrer. Les capteurs (pas, étages) seront branchés
/// ici plus tard.
class ExerciseSessionScreen extends StatefulWidget {
  const ExerciseSessionScreen({super.key, required this.type});

  final ActivityType type;

  @override
  State<ExerciseSessionScreen> createState() => _ExerciseSessionScreenState();
}

class _ExerciseSessionScreenState extends State<ExerciseSessionScreen> {
  final Stopwatch _chrono = Stopwatch(); // ne compte pas pendant les pauses
  late final DateTime _debut;
  Timer? _minuteur; // rafraîchit l'affichage chaque seconde

  @override
  void initState() {
    super.initState();
    _debut = DateTime.now();
    _chrono.start();
    _minuteur = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _minuteur?.cancel(); // important : sinon le minuteur continue en mémoire
    super.dispose();
  }

  void _pauseOuReprendre() {
    setState(() {
      if (_chrono.isRunning) {
        _chrono.stop();
      } else {
        _chrono.start();
      }
    });
  }

  Future<void> _terminer() async {
    setState(_chrono.stop);

    // Durée arrondie à la minute, au moins 1 minute.
    final minutes = (_chrono.elapsed.inSeconds / 60).round();
    final duree = Duration(minutes: minutes < 1 ? 1 : minutes);

    final messenger = ScaffoldMessenger.of(context);
    final navigateur = Navigator.of(context);

    final enregistre = await navigateur.push<bool>(
      MaterialPageRoute(
        builder: (_) => ActivityFormScreen(
          typeInitial: widget.type,
          debutInitial: _debut,
          dureeInitiale: duree,
        ),
      ),
    );

    if (enregistre == true) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Séance enregistrée')),
      );
      // Retour à la liste des activités.
      navigateur.popUntil((route) => route.isFirst);
    }
    // Sinon (formulaire annulé) : on reste ici, chrono en pause.
  }

  /// Demande confirmation avant de quitter une séance en cours.
  Future<void> _confirmerAbandon() async {
    final navigateur = Navigator.of(context);
    final quitter = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Abandonner la séance ?'),
        content: const Text('Le temps de cette séance ne sera pas enregistré.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Continuer'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Abandonner'),
          ),
        ],
      ),
    );
    if (quitter == true) navigateur.pop();
  }

  String _formaterChrono(Duration d) {
    String deuxChiffres(int n) => n.toString().padLeft(2, '0');
    return '${deuxChiffres(d.inHours)}:'
        '${deuxChiffres(d.inMinutes % 60)}:'
        '${deuxChiffres(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final texte = Theme.of(context).textTheme;
    final couleurs = Theme.of(context).colorScheme;
    final enCours = _chrono.isRunning;

    // PopScope bloque le bouton « retour » pour demander confirmation.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (dejaQuitte, _) {
        if (!dejaQuitte) _confirmerAbandon();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.type.libelle)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 48,
                  backgroundColor: couleurs.primaryContainer,
                  foregroundColor: couleurs.onPrimaryContainer,
                  child: Icon(widget.type.icone, size: 48),
                ),
                const SizedBox(height: 24),
                Text(
                  _formaterChrono(_chrono.elapsed),
                  style: texte.displayLarge?.copyWith(
                    // chiffres de même largeur : l'affichage ne « saute » pas
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  enCours ? 'En cours' : 'En pause',
                  style: texte.titleMedium,
                ),
                Text('Début : ${formaterDateHeure(_debut)}'),
                const SizedBox(height: 40),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _pauseOuReprendre,
                      icon: Icon(enCours ? Icons.pause : Icons.play_arrow),
                      label: Text(enCours ? 'Pause' : 'Reprendre'),
                    ),
                    const SizedBox(width: 16),
                    FilledButton.icon(
                      onPressed: _terminer,
                      icon: const Icon(Icons.stop),
                      label: const Text('Terminer'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
