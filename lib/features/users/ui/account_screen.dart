import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/user.dart';
import '../services/biometric_authenticator.dart';
import '../services/profile_photo_picker.dart';
import '../services/user_sensors.dart';
import '../viewmodels/auth_view_model.dart';
import '../viewmodels/household_view_model.dart';
import '../viewmodels/user_sensor_view_model.dart';
import 'auth_widgets.dart';
import 'household_screen.dart';
import 'profile_edit_screen.dart';

/// Écran de consultation du profil, gestion du foyer et déconnexion.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        context.read<AuthViewModel>().refreshBiometricState();
      } catch (_) {}
      try {
        context.read<AuthViewModel>().refreshLinkedProviders();
      } catch (_) {}
      try {
        context.read<HouseholdViewModel>().loadIfNeeded();
      } catch (_) {}
    });
  }

  Future<void> _changePhoto() async {
    final vm = context.read<AuthViewModel>();
    final user = vm.currentUser;
    if (user == null) return;
    final picker = context.read<ProfilePhotoPicker>();
    final result = await pickProfilePhotoSheet(
      context,
      picker,
      hasPhoto: user.photoPath != null && user.photoPath!.isNotEmpty,
    );
    if (result == null || !mounted) return;
    final path = result.photoPath;
    if (path != null && result.source == ProfilePhotoSource.frontCamera) {
      await _checkFace(context.read<UserSensorViewModel>(), path);
      if (!mounted) return;
    }
    final ok = await vm.updateProfile(
      name: user.name,
      email: user.email,
      photoPath: result.photoPath,
      clearPhoto: result.cleared,
    );
    if (ok && mounted) {
      showUserSnack(
        context,
        result.cleared ? 'Photo retirée.' : 'Photo de profil mise à jour.',
      );
    }
  }

  /// Contrôle optionnel (caméra avant) : avertit si aucun visage n'est visible,
  /// sans bloquer l'enregistrement de la photo.
  Future<void> _checkFace(UserSensorViewModel sensors, String path) async {
    final result = await sensors.checkFace(path);
    if (result == FaceCheckResult.notVisible && mounted) {
      showUserSnack(context, 'Aucun visage détecté dans la photo.');
    }
  }

  Future<void> _openEditProfile() async {
    context.read<AuthViewModel>().clearError();
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const ProfileEditScreen()),
    );
  }

  Future<void> _openHousehold() async {
    int? revBefore;
    try {
      revBefore = context.read<HouseholdViewModel>().revision;
    } catch (_) {}
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const HouseholdScreen()),
    );
    if (!mounted) return;
    int? revAfter;
    try {
      revAfter = context.read<HouseholdViewModel>().revision;
    } catch (_) {}
    if (revBefore != revAfter) {
      refreshRecipesContext(context);
    }
  }

  Future<void> _toggleBiometrics(bool enabled) async {
    final vm = context.read<AuthViewModel>();
    if (enabled) {
      final ok = await vm.enableBiometricUnlock();
      if (!mounted) return;
      if (ok) {
        showUserSnack(
          context,
          'Déverrouillage par empreinte / reconnaissance faciale activé.',
        );
      } else if (vm.error != null) {
        final message = vm.error!;
        vm.clearError();
        showUserSnack(context, message);
      }
      return;
    }

    await vm.disableBiometricUnlock();
    if (mounted) {
      showUserSnack(context, 'Déverrouillage biométrique désactivé.');
    }
  }

  Future<void> _linkSocial(AuthProvider provider) async {
    final vm = context.read<AuthViewModel>();
    final ok = await vm.linkSocialAccount(provider);
    if (!mounted) return;
    if (ok) {
      showUserSnack(context, 'Compte ${provider.label} lié.');
    } else if (vm.error != null) {
      final message = vm.error!;
      vm.clearError();
      showUserSnack(context, message);
    }
  }

  String _biometricSubtitle(AuthViewModel vm) {
    if (vm.biometricEnabled) {
      return 'Activé pour ce compte au prochain lancement';
    }
    switch (vm.biometricAvailability) {
      case BiometricAvailability.noSensor:
        return 'Aucun capteur biométrique détecté sur cet appareil';
      case BiometricAvailability.nothingEnrolled:
        return 'Aucune biométrie enregistrée sur cet appareil';
      case BiometricAvailability.unavailable:
        return 'Biométrie temporairement indisponible';
      case BiometricAvailability.available:
        return 'Déverrouiller ce compte au prochain lancement';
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
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    final user = vm.currentUser;
    final sensors = context.watch<UserSensorViewModel>();
    final concealed = sensors.concealPersonalInfo;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (user == null) {
      return const Scaffold(body: SizedBox.shrink());
    }

    HouseholdViewModel? householdVm;
    try {
      householdVm = context.watch<HouseholdViewModel>();
    } catch (_) {}

    final profile = householdVm?.profile;

    return Scaffold(
      appBar: AppBar(title: const Text('Mon compte')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              if (concealed)
                CircleAvatar(
                  radius: 32,
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(
                    Icons.person_outline,
                    size: 36,
                    color: scheme.onPrimaryContainer,
                  ),
                )
              else
                UserAvatar(
                  name: user.name,
                  photoPath: user.photoPath,
                  radius: 32,
                ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SecretText(
                      user.name,
                      hidden: concealed,
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SecretText(
                      user.email,
                      hidden: concealed,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: vm.loading ? null : _changePhoto,
                      icon: const Icon(Icons.photo_camera_outlined, size: 16),
                      label: const Text('Changer la photo'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Modifier le profil'),
                  subtitle: const Text('Nom, e-mail et photo'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openEditProfile,
                ),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.lock_outline),
                  title: Text(
                    user.passwordHash != null
                        ? 'Changer le mot de passe'
                        : 'Définir un mot de passe',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showChangePasswordDialog(
                    context,
                    hasLocalPassword: user.passwordHash != null,
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  dense: true,
                  secondary: const Icon(Icons.fingerprint),
                  title: const Text(LocalBiometricAuthenticator.label),
                  subtitle: Text(_biometricSubtitle(vm)),
                  value: vm.biometricEnabled,
                  onChanged: vm.loading ? null : _toggleBiometrics,
                ),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.groups_outlined),
                  title: const Text('Gérer le foyer'),
                  subtitle: Text(
                    profile == null
                        ? 'Membres, allergies, régimes et calories'
                        : '${profile.memberCount} membre${profile.memberCount > 1 ? 's' : ''} · ${profile.dailyCaloriesPerPerson.round()} kcal/jour',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openHousehold,
                ),
                const Divider(height: 1),
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('Compte'),
                  trailing: Text('${user.role.label} · ${user.provider.label}'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Comptes liés',
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                _LinkedSocialTile(
                  provider: AuthProvider.google,
                  icon: Icons.g_mobiledata,
                  linked: vm.linkedProviders.contains(AuthProvider.google),
                  configured: vm.isSocialConfigured(AuthProvider.google),
                  missingMessage: vm.missingSocialConfigMessage(
                    AuthProvider.google,
                  ),
                  loading: vm.loading,
                  onLink: () => _linkSocial(AuthProvider.google),
                ),
                const Divider(height: 1),
                _LinkedSocialTile(
                  provider: AuthProvider.facebook,
                  icon: Icons.facebook,
                  linked: vm.linkedProviders.contains(AuthProvider.facebook),
                  configured: vm.isSocialConfigured(AuthProvider.facebook),
                  missingMessage: vm.missingSocialConfigMessage(
                    AuthProvider.facebook,
                  ),
                  loading: vm.loading,
                  onLink: () => _linkSocial(AuthProvider.facebook),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Capteurs',
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const _SensorsCard(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: OutlinedButton.icon(
            onPressed: vm.loading ? null : _logout,
            icon: const Icon(Icons.logout),
            label: const Text('Se déconnecter'),
          ),
        ),
      ),
    );
  }
}

/// Réglages des capteurs de la gestion 1 (accéléromètre, gyroscope, caméra
/// avant), comme le panneau « Capteurs » du mode cuisine.
class _SensorsCard extends StatelessWidget {
  const _SensorsCard();

  @override
  Widget build(BuildContext context) {
    final sensors = context.watch<UserSensorViewModel>();
    final s = sensors.settings;
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            dense: true,
            secondary: const Icon(Icons.vibration),
            title: const Text('Secouer pour verrouiller'),
            subtitle: Text(
              sensors.accelerometerAvailable
                  ? 'Accéléromètre : secouez le téléphone pour verrouiller la session'
                  : 'Accéléromètre absent sur cet appareil',
            ),
            value: s.accelerometerEnabled && sensors.accelerometerAvailable,
            onChanged: sensors.accelerometerAvailable
                ? (v) =>
                    sensors.updateSettings(s.copyWith(accelerometerEnabled: v))
                : null,
          ),
          const Divider(height: 1),
          SwitchListTile(
            dense: true,
            secondary: const Icon(Icons.screen_rotation_alt_outlined),
            title: const Text('Masquer les informations (poignet)'),
            subtitle: Text(
              sensors.gyroscopeAvailable
                  ? 'Gyroscope : rotation rapide du poignet pour masquer ou afficher'
                  : 'Gyroscope absent sur cet appareil',
            ),
            value: s.gyroscopeEnabled && sensors.gyroscopeAvailable,
            onChanged: sensors.gyroscopeAvailable
                ? (v) =>
                    sensors.updateSettings(s.copyWith(gyroscopeEnabled: v))
                : null,
          ),
          const Divider(height: 1),
          SwitchListTile(
            dense: true,
            secondary: const Icon(Icons.face_retouching_natural),
            title: const Text('Vérifier le visage (caméra avant)'),
            subtitle: const Text('Contrôle optionnel : la photo est toujours acceptée'),
            value: s.faceCheckEnabled,
            onChanged: (v) =>
                sensors.updateSettings(s.copyWith(faceCheckEnabled: v)),
          ),
        ],
      ),
    );
  }
}

class _LinkedSocialTile extends StatelessWidget {
  const _LinkedSocialTile({
    required this.provider,
    required this.icon,
    required this.linked,
    required this.configured,
    required this.missingMessage,
    required this.loading,
    required this.onLink,
  });

  final AuthProvider provider;
  final IconData icon;
  final bool linked;
  final bool configured;
  final String? missingMessage;
  final bool loading;
  final VoidCallback onLink;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final String subtitle;
    if (linked) {
      subtitle = 'Compte lié';
    } else if (!configured && missingMessage != null) {
      subtitle = missingMessage!;
    } else {
      subtitle = 'Non lié';
    }

    return ListTile(
      dense: true,
      leading: Icon(icon),
      title: Text(provider.label),
      subtitle: Text(subtitle),
      trailing: linked
          ? Icon(Icons.check_circle_outline, color: scheme.primary)
          : OutlinedButton(
              onPressed: (configured && !loading) ? onLink : null,
              child: const Text('Lier'),
            ),
    );
  }
}
