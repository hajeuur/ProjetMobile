import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/integration/user_data.dart';
import '../../../core/ui/app_home_screen.dart';
import '../viewmodels/auth_view_model.dart';
import '../viewmodels/household_view_model.dart';
import '../viewmodels/user_sensor_view_model.dart';
import 'account_screen.dart';
import 'auth_widgets.dart';
import 'household_screen.dart';
import 'session_lock_overlay.dart';

/// Enveloppe l'accueil connecté avec un accès permanent au compte, au foyer et à la déconnexion.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int? _lastUserId;
  late final UserSensorViewModel _sensors;
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    _sensors = context.read<UserSensorViewModel>();
    _sensors.onSessionLock = _lockSession;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sensors.start();
    });
  }

  @override
  void dispose() {
    _sensors.onSessionLock = null;
    _sensors.stop();
    super.dispose();
  }

  /// Secousse détectée : on recouvre l'écran tant que l'utilisateur ne s'est pas ré-authentifié.
  void _lockSession() {
    if (!mounted || _locked) return;
    setState(() => _locked = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.read<AuthViewModel>().currentUser?.id;
    if (userId != null && userId != _lastUserId) {
      final hadPrevious = _lastUserId != null;
      _lastUserId = userId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          context.read<HouseholdViewModel>().load();
        } catch (_) {}
        // Intégration : données de démo du compte (une fois) puis rechargement
        // des gestions Recettes et Courses pour cet utilisateur.
        if (hadPrevious || userId != 1) {
          onUserChanged(context, userId);
        }
      });
    }
  }

  Future<void> _openScreen(Widget screen) async {
    int? revBefore;
    try {
      revBefore = context.read<HouseholdViewModel>().revision;
    } catch (_) {}
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    if (!mounted) return;
    int? revAfter;
    try {
      revAfter = context.read<HouseholdViewModel>().revision;
    } catch (_) {}
    if (revBefore != revAfter) {
      // Intégration : le foyer a changé (allergies, objectif…) → toutes les gestions.
      reloadAllGestions(context);
    }
  }

  Future<void> _logout() async {
    final confirmed = await confirmLogoutDialog(context);
    if (!confirmed || !mounted) return;
    await context.read<AuthViewModel>().logout();
    if (!mounted) return;
    try {
      context.read<HouseholdViewModel>().reset();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthViewModel>().currentUser;
    final concealed = context.watch<UserSensorViewModel>().concealPersonalInfo;
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            Material(
              color: scheme.surfaceContainerLow,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      if (concealed)
                        CircleAvatar(
                          radius: 14,
                          backgroundColor: scheme.primaryContainer,
                          child: Icon(
                            Icons.person_outline,
                            size: 16,
                            color: scheme.onPrimaryContainer,
                          ),
                        )
                      else
                        UserAvatar(
                          name: user?.name ?? '',
                          photoPath: user?.photoPath,
                          radius: 14,
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SecretText(
                          user?.name ?? '',
                          hidden: concealed,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _openScreen(const HouseholdScreen()),
                        icon: const Icon(Icons.groups_outlined, size: 18),
                        label: const Text('Foyer'),
                      ),
                      TextButton.icon(
                        onPressed: () => _openScreen(const AccountScreen()),
                        icon: const Icon(Icons.person_outline, size: 18),
                        label: const Text('Mon compte'),
                      ),
                      IconButton(
                        tooltip: 'Se déconnecter',
                        icon: const Icon(Icons.logout, size: 20),
                        onPressed: _logout,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            // Intégration : tableau de bord commun (une entrée par gestion).
            const Expanded(child: AppHomeScreen()),
          ],
        ),
        if (_locked)
          Positioned.fill(
            child: SessionLockOverlay(
              onUnlocked: () => setState(() => _locked = false),
            ),
          ),
      ],
    );
  }
}
