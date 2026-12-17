import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/biometric_authenticator.dart';
import '../viewmodels/auth_view_model.dart';
import 'auth_widgets.dart';

/// Voile de verrouillage affiché quand une secousse (accéléromètre) est
/// détectée. La session reste ouverte : l'utilisateur se ré-authentifie
/// (biométrie ou mot de passe) pour reprendre, sans se reconnecter.
class SessionLockOverlay extends StatefulWidget {
  const SessionLockOverlay({super.key, required this.onUnlocked});

  /// Appelé après une ré-authentification réussie.
  final VoidCallback onUnlocked;

  @override
  State<SessionLockOverlay> createState() => _SessionLockOverlayState();
}

class _SessionLockOverlayState extends State<SessionLockOverlay> {
  final TextEditingController _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final vm = context.read<AuthViewModel>();
      vm.clearError();
      vm.refreshBiometricState();
    });
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _unlockWithPassword() async {
    final vm = context.read<AuthViewModel>();
    final user = vm.currentUser;
    if (user == null || _password.text.isEmpty) return;
    final ok = await vm.login(email: user.email, password: _password.text);
    if (ok && mounted) widget.onUnlocked();
  }

  Future<void> _unlockWithBiometrics() async {
    final vm = context.read<AuthViewModel>();
    final ok = await vm.unlockWithBiometrics();
    if (ok && mounted) widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    final scheme = Theme.of(context).colorScheme;
    final canBiometrics = vm.biometricEnabled &&
        vm.biometricAvailability == BiometricAvailability.available;

    return Material(
      color: scheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline, size: 56, color: scheme.primary),
                  const SizedBox(height: 12),
                  Text(
                    'Session verrouillée',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Une secousse a été détectée. Déverrouillez pour reprendre '
                    'là où vous en étiez.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 20),
                  if (canBiometrics) ...[
                    FilledButton.icon(
                      onPressed: vm.loading ? null : _unlockWithBiometrics,
                      icon: const Icon(Icons.fingerprint),
                      label: const Text(LocalBiometricAuthenticator.label),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: _password,
                    obscureText: true,
                    enabled: !vm.loading,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _unlockWithPassword(),
                    decoration: const InputDecoration(
                      labelText: 'Mot de passe',
                      prefixIcon: Icon(Icons.password_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (vm.error != null) ...[
                    const SizedBox(height: 12),
                    AuthErrorBanner(message: vm.error!),
                  ],
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: vm.loading ? null : _unlockWithPassword,
                      child: vm.loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Déverrouiller'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
