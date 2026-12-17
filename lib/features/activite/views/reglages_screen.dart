import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../services/notifications_activite.dart';
import '../services/preferences_activite.dart';
import '../services/sensor_service.dart';
import '../services/suivi_arriere_plan.dart';
import '../viewmodels/activity_viewmodel.dart';
import '../viewmodels/daily_report_viewmodel.dart';
import '../viewmodels/goal_viewmodel.dart';
import '../viewmodels/reglages_viewmodel.dart';
import '../viewmodels/statistiques_viewmodel.dart';
import '../viewmodels/tableau_de_bord_viewmodel.dart';
import 'api_settings_screen.dart';

/// Écran Réglages de la Gestion 6 : suivi en arrière-plan, capteurs,
/// notifications et clé de l'API Ninjas.
class ReglagesScreen extends StatefulWidget {
  const ReglagesScreen({super.key});

  @override
  State<ReglagesScreen> createState() => _ReglagesScreenState();
}

class _ReglagesScreenState extends State<ReglagesScreen>
    with WidgetsBindingObserver {
  bool? _notificationsAutorisees;
  bool? _batterieLibre; // true = exclue de l'optimisation de batterie

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lirePermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Retour depuis les paramètres d'Android : on relit les permissions.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _lirePermissions();
  }

  Future<void> _lirePermissions() async {
    bool? batterie;
    try {
      batterie = await Permission.ignoreBatteryOptimizations.isGranted;
    } catch (_) {
      batterie = null; // plateforme sans cette notion
    }
    final notifications = await NotificationsActivite.autorisees();
    if (!mounted) return;
    setState(() {
      _batterieLibre = batterie;
      _notificationsAutorisees = notifications;
    });
  }

  // ---------------------------------------------------------------------------
  // Explications puis demandes de permission
  // ---------------------------------------------------------------------------

  Future<bool> _expliquer(
    String titre,
    String texte,
    String bouton, {
    String annuler = 'Plus tard',
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(titre),
        content: SingleChildScrollView(child: Text(texte)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(annuler),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(bouton),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _demanderNotifications() async {
    final ok = await _expliquer(
      'Autoriser les notifications',
      'PanierMalin affiche une notification discrète pendant le comptage '
          'des pas, et vous prévient quand votre objectif est atteint, le '
          'soir si vous êtes loin de votre objectif, et après 2 h sans '
          'bouger. Android va vous demander l’autorisation.',
      'Continuer',
    );
    if (!ok) return;
    await NotificationsActivite.demanderPermission();
    await _lirePermissions();
  }

  Future<void> _demanderBatterie() async {
    final ok = await _expliquer(
      'Optimisation de la batterie',
      'Sur les téléphones Samsung, l’optimisation de la batterie peut '
          'arrêter le comptage des pas quand l’application est fermée. '
          'Autorisez PanierMalin à fonctionner sans restriction : le '
          'service consomme peu (l’accéléromètre n’est lu que 10 s par '
          'minute).',
      'Continuer',
    );
    if (!ok) return;
    try {
      await Permission.ignoreBatteryOptimizations.request();
    } catch (_) {}
    await _lirePermissions();
  }

  Future<void> _basculerSuivi(ReglagesViewModel vm, bool actif) async {
    if (!actif) {
      await vm.activerSuivi(false);
      return;
    }
    // 1. Activité physique (podomètre).
    if (vm.reglages.podometre &&
        !(await SensorService.statutPermissionActivite()).isGranted) {
      final ok = await _expliquer(
        'Compter vos pas',
        'Pour compter vos pas toute la journée, même application fermée, '
            'PanierMalin a besoin de l’autorisation « Activité physique ».',
        'Continuer',
      );
      if (!ok) return;
      await SensorService.demanderPermissionActivite();
    }
    // 2. Notifications (la notification permanente en a besoin).
    if (_notificationsAutorisees == false && mounted) {
      await _demanderNotifications();
    }
    // 3. Batterie (sinon Android peut arrêter le service).
    if (_batterieLibre == false && mounted) await _demanderBatterie();

    final demarre = await vm.activerSuivi(true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          demarre
              ? 'Suivi activé : regardez la notification « PanierMalin '
                    'compte vos pas ».'
              : 'Le suivi n’a pas pu démarrer.',
        ),
      ),
    );
  }

  /// Active une notification (demande la permission si besoin).
  Future<void> _activerNotification(
    ReglagesViewModel vm,
    ReglagesActivite nouveaux,
  ) async {
    if (_notificationsAutorisees == false) await _demanderNotifications();
    await vm.modifier(nouveaux);
  }

  /// Bouton « Tester les notifications » : un exemple de chaque.
  Future<void> _testerNotifications() async {
    if (_notificationsAutorisees == false) await _demanderNotifications();
    final probleme = await NotificationsActivite.verifier();
    if (probleme == null) await NotificationsActivite.envoyerExemples();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          probleme ??
              '3 notifications d’exemple envoyées : ouvrez le volet des '
                  'notifications.',
        ),
        action: probleme == null
            ? null
            : SnackBarAction(label: 'Paramètres', onPressed: openAppSettings),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Données de démonstration
  // ---------------------------------------------------------------------------

  Future<void> _genererDemo(ReglagesViewModel vm) async {
    final ok = await _expliquer(
      'Générer 30 jours de démo',
      'Des activités et des bilans réalistes sont créés pour les 30 jours '
          'précédant aujourd’hui, pour tous les membres. Ils sont marqués '
          '« [démo] » et peuvent être supprimés à tout moment.\n\n'
          'Vos vraies données ne sont jamais modifiées : aujourd’hui n’est '
          'pas touché, et un jour qui a déjà un bilan le garde.',
      'Générer',
      annuler: 'Annuler',
    );
    if (!ok) return;
    final resultat = await vm.genererDemo();
    await _apresDemo(
      resultat == null
          ? null
          : '${resultat.activites} activités et ${resultat.bilans} bilans '
                'de démo créés.',
    );
  }

  Future<void> _supprimerDemo(ReglagesViewModel vm) async {
    final ok = await _expliquer(
      'Supprimer les données de démo',
      'Seules les activités et les bilans marqués « [démo] » sont '
          'supprimés. Vos vraies données sont conservées.',
      'Supprimer',
      annuler: 'Annuler',
    );
    if (!ok) return;
    final resultat = await vm.supprimerDemo();
    await _apresDemo(
      resultat == null
          ? null
          : '${resultat.activites} activités et ${resultat.bilans} bilans '
                'de démo supprimés.',
    );
  }

  /// Recharge les autres écrans puis affiche le résultat.
  Future<void> _apresDemo(String? message) async {
    if (!mounted) return;
    final erreur = context.read<ReglagesViewModel>().erreur;
    // Chaque écran ouvert relit la base (try : absent dans les tests).
    void recharger<T>(Future<void> Function(T vm) action) {
      try {
        action(context.read<T>());
      } catch (_) {}
    }

    recharger<ActivityViewModel>((vm) => vm.charger());
    recharger<DailyReportViewModel>((vm) => vm.charger());
    recharger<GoalViewModel>((vm) => vm.charger());
    recharger<TableauDeBordViewModel>((vm) => vm.charger());
    recharger<StatistiquesViewModel>((vm) => vm.charger());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message ?? erreur ?? 'Erreur inconnue.')),
    );
  }

  Future<void> _choisirHeure(ReglagesViewModel vm) async {
    final minutes = vm.reglages.minutesRappelSoir;
    final heure = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      helpText: 'Heure du rappel du soir',
    );
    if (heure == null) return;
    await vm.modifier(
      vm.reglages.copyWith(minutesRappelSoir: heure.hour * 60 + heure.minute),
    );
  }

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ReglagesViewModel>();
    final r = vm.reglages;
    final texte = Theme.of(context).textTheme;
    final heure = TimeOfDay(
      hour: r.minutesRappelSoir ~/ 60,
      minute: r.minutesRappelSoir % 60,
    ).format(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (vm.erreur != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                vm.erreur!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),

          // ----- Suivi en arrière-plan -----
          const _Titre('Suivi en arrière-plan'),
          SwitchListTile(
            secondary: const Icon(Icons.directions_walk),
            title: const Text('Compter les pas en arrière-plan'),
            subtitle: Text(
              SuiviArrierePlan.disponible
                  ? 'Continue quand l’application est fermée, avec une '
                        'notification discrète. Détecte aussi les marches et '
                        'courses de plus de 3 min.'
                  : 'Disponible seulement sur Android.',
            ),
            value: r.suiviArrierePlan,
            onChanged: SuiviArrierePlan.disponible
                ? (v) => _basculerSuivi(vm, v)
                : null,
          ),
          if (vm.membres.length > 1)
            ListTile(
              leading: const Icon(Icons.person),
              title: const Text('Qui porte le téléphone ?'),
              subtitle: const Text(
                'Les pas et activités détectés lui sont attribués.',
              ),
              trailing: DropdownButton<int>(
                value: vm.membreSuiviId,
                onChanged: (id) {
                  if (id != null) vm.choisirMembreSuivi(id);
                },
                items: [
                  for (final m in vm.membres)
                    DropdownMenuItem(value: m.id, child: Text(m.prenom)),
                ],
              ),
            ),
          if (_batterieLibre != null)
            ListTile(
              leading: Icon(
                _batterieLibre! ? Icons.battery_full : Icons.battery_alert,
              ),
              title: const Text('Optimisation de la batterie'),
              subtitle: Text(
                _batterieLibre!
                    ? 'PanierMalin n’est pas limitée : le suivi ne sera pas '
                          'arrêté.'
                    : 'Active : Android peut arrêter le suivi. Appuyez pour '
                          'corriger.',
              ),
              onTap: _batterieLibre! ? null : _demanderBatterie,
            ),

          // ----- Capteurs -----
          const _Titre('Capteurs'),
          SwitchListTile(
            secondary: const Icon(Icons.directions_walk_outlined),
            title: const Text('Podomètre'),
            subtitle: const Text(
              'Pas du jour et détection automatique. Sans lui, les pas '
              'viennent seulement des activités.',
            ),
            value: r.podometre,
            onChanged: (v) => vm.modifier(r.copyWith(podometre: v)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.vibration),
            title: const Text('Accéléromètre'),
            subtitle: const Text(
              'Intensité de l’effort (et pas, s’il n’y a pas de podomètre).',
            ),
            value: r.accelerometre,
            onChanged: (v) => vm.modifier(r.copyWith(accelerometre: v)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.stairs),
            title: const Text('Baromètre'),
            subtitle: const Text('Étages montés pendant les séances.'),
            value: r.barometre,
            onChanged: (v) => vm.modifier(r.copyWith(barometre: v)),
          ),

          // ----- Notifications -----
          const _Titre('Notifications'),
          if (_notificationsAutorisees == false)
            ListTile(
              leading: const Icon(Icons.notifications_off),
              title: const Text('Notifications non autorisées'),
              subtitle: const Text('Appuyez pour les autoriser.'),
              onTap: _demanderNotifications,
            ),
          SwitchListTile(
            secondary: const Icon(Icons.emoji_events_outlined),
            title: const Text('Objectif de pas atteint'),
            subtitle: const Text('Une fois par jour.'),
            value: r.notifObjectif,
            onChanged: (v) => v
                ? _activerNotification(vm, r.copyWith(notifObjectif: true))
                : vm.modifier(r.copyWith(notifObjectif: false)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.nightlight_outlined),
            title: const Text('Rappel du soir'),
            subtitle: const Text('Si moins de 50 % de l’objectif est fait.'),
            value: r.notifRappelSoir,
            onChanged: (v) => v
                ? _activerNotification(vm, r.copyWith(notifRappelSoir: true))
                : vm.modifier(r.copyWith(notifRappelSoir: false)),
          ),
          ListTile(
            enabled: r.notifRappelSoir,
            leading: const Icon(Icons.schedule),
            title: const Text('Heure du rappel'),
            trailing: Text(heure, style: texte.titleMedium),
            onTap: () => _choisirHeure(vm),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.accessibility_new),
            title: const Text('« Bougez un peu »'),
            subtitle: const Text(
              'Après 2 h sans mouvement, entre 8 h et 21 h.',
            ),
            value: r.notifBougez,
            onChanged: (v) => v
                ? _activerNotification(vm, r.copyWith(notifBougez: true))
                : vm.modifier(r.copyWith(notifBougez: false)),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('Tester les notifications'),
            subtitle: const Text(
              'Envoie tout de suite un exemple de chaque notification.',
            ),
            onTap: _testerNotifications,
          ),
          if (!r.suiviArrierePlan)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Ces notifications ont besoin du suivi en arrière-plan.',
                style: texte.bodySmall,
              ),
            ),

          // ----- Démonstration -----
          const _Titre('Démonstration'),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Générer 30 jours de démo'),
            subtitle: const Text(
              'Activités et bilans marqués « [démo] », pour la soutenance.',
            ),
            trailing: vm.demoEnCours
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            enabled: !vm.demoEnCours,
            onTap: () => _genererDemo(vm),
          ),
          ListTile(
            leading: const Icon(Icons.delete_sweep_outlined),
            title: const Text('Supprimer les données de démo'),
            subtitle: const Text('Vos vraies données sont conservées.'),
            enabled: !vm.demoEnCours,
            onTap: () => _supprimerDemo(vm),
          ),

          // ----- API -----
          const _Titre('Calories'),
          ListTile(
            leading: const Icon(Icons.key),
            title: const Text('Clé API Ninjas et cache'),
            subtitle: const Text(
              'Calories plus précises quand il y a du réseau.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ApiSettingsScreen()),
            ),
          ),
        ],
      ),
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);
  final String texte;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        texte,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}
