import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/suivi_arriere_plan.dart';
import '../viewmodels/activity_viewmodel.dart';
import '../viewmodels/daily_report_viewmodel.dart';
import '../viewmodels/goal_viewmodel.dart';
import '../viewmodels/reglages_viewmodel.dart';
import 'activity_list_screen.dart';
import 'daily_report_list_screen.dart';
import 'exercise_screen.dart';
import 'goals_screen.dart';

/// Écran principal de la Gestion 6 avec la barre de navigation du bas :
/// Exercice, Activités, Bilans, Objectifs.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _onglet = 1; // on démarre sur « Activités »

  // Messages du service en arrière-plan (si l'application est ouverte).
  final List<StreamSubscription<Map<String, dynamic>?>> _abonnements = [];

  // Retour de l'application au premier plan.
  AppLifecycleListener? _cycleDeVie;

  @override
  void initState() {
    super.initState();
    // On récupère les ViewModels une fois (le contexte ne doit pas être
    // utilisé plus tard, dans les réponses du service).
    final objectifs = context.read<GoalViewModel>();
    final activites = context.read<ActivityViewModel>();
    final reglages = context.read<ReglagesViewModel>();
    // Au retour dans l'application : on relance le suivi s'il a été arrêté
    // entre-temps, et on rafraîchit les pas.
    _cycleDeVie = AppLifecycleListener(
      onResume: () {
        reglages.verifierSuivi();
        objectifs.charger(afficherChargement: false);
      },
    );
    _abonnements.addAll([
      // Nouveaux pas : mise à jour discrète des Objectifs.
      SuiviArrierePlan.ecouter(SuiviArrierePlan.messagePas).listen((_) {
        objectifs.charger(afficherChargement: false);
      }),
      // Activité détectée automatiquement : on recharge la liste.
      SuiviArrierePlan.ecouter(SuiviArrierePlan.messageActivite).listen((_) {
        activites.charger();
        objectifs.charger(afficherChargement: false);
      }),
    ]);
  }

  @override
  void dispose() {
    _cycleDeVie?.dispose();
    for (final abonnement in _abonnements) {
      abonnement.cancel();
    }
    super.dispose();
  }

  void _changerOnglet(int index) {
    setState(() => _onglet = index);
    // On recharge les données de l'onglet ouvert : elles dépendent des
    // activités, qui ont pu changer entre-temps.
    switch (index) {
      case 0:
      case 1:
        // Les écrans Exercice et Activités utilisent ActivityViewModel,
        // déjà à jour après chaque ajout / modification / suppression.
        break;
      case 2:
        context.read<DailyReportViewModel>().charger();
      case 3:
        context.read<GoalViewModel>().charger();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack garde chaque onglet en mémoire (recherche, défilement…).
      body: IndexedStack(
        index: _onglet,
        children: const [
          ExerciseScreen(),
          ActivityListScreen(),
          DailyReportListScreen(),
          GoalsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _onglet,
        onDestinationSelected: _changerOnglet,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.timer_outlined),
            selectedIcon: Icon(Icons.timer),
            label: 'Exercice',
          ),
          NavigationDestination(
            icon: Icon(Icons.directions_run_outlined),
            selectedIcon: Icon(Icons.directions_run),
            label: 'Activités',
          ),
          NavigationDestination(
            icon: Icon(Icons.assessment_outlined),
            selectedIcon: Icon(Icons.assessment),
            label: 'Bilans',
          ),
          NavigationDestination(
            icon: Icon(Icons.flag_outlined),
            selectedIcon: Icon(Icons.flag),
            label: 'Objectifs',
          ),
        ],
      ),
    );
  }
}
