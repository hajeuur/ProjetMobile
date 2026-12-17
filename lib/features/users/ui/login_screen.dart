import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../logic/auth_validators.dart';
import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/biometric_authenticator.dart';
import '../viewmodels/auth_view_model.dart';
import 'auth_widgets.dart';
import 'forgot_password_screen.dart';
import 'panier_captcha_widget.dart';
import 'sign_up_screen.dart';

/// Écran de connexion par e-mail et mot de passe.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  int? _prefilledBiometricUserId;
  String? _captchaToken;
  String? _captchaError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final vm = context.read<AuthViewModel>();
    final token = _captchaToken;
    if (vm.loginCaptchaRequired && (token == null || token.isEmpty)) {
      setState(() => _captchaError = 'Veuillez valider le contrôle anti-robot.');
      return;
    }
    setState(() {
      _captchaError = null;
      _captchaToken = null;
    });
    await vm.login(
      email: _email.text,
      password: _password.text,
      captchaToken: token,
    );
  }

  Future<void> _unlockBiometrics() async {
    await context.read<AuthViewModel>().unlockWithBiometrics();
  }

  void _openForgotPassword() {
    context.read<AuthViewModel>().clearError();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ForgotPasswordScreen(initialEmail: _email.text.trim()),
      ),
    );
  }

  void _openSignUp() {
    context.read<AuthViewModel>().clearError();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SignUpScreen()),
    );
  }

  Future<void> _signInWithSocial(AuthProvider provider) async {
    final vm = context.read<AuthViewModel>();
    final outcome = await vm.signInWithSocial(provider);
    if (!mounted || outcome == null) return;
    await _handleSocialOutcome(outcome);
  }

  Future<void> _handleSocialOutcome(SocialLoginOutcome outcome) async {
    switch (outcome.status) {
      case SocialLoginStatus.authenticated:
        return;
      case SocialLoginStatus.needsEmail:
        final nextOutcome = await showDialog<SocialLoginOutcome>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const _MissingSocialEmailDialog(),
        );
        if (!mounted || nextOutcome == null) return;
        await _handleSocialOutcome(nextOutcome);
      case SocialLoginStatus.emailConflict:
        final conflict = outcome.conflict;
        if (conflict == null) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => _SocialEmailConflictDialog(conflict: conflict),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    final pendingUser = vm.biometricPendingUser;
    if (pendingUser != null &&
        pendingUser.id != _prefilledBiometricUserId &&
        _email.text.isEmpty) {
      _prefilledBiometricUserId = pendingUser.id;
      _email.text = pendingUser.email;
    }
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.eco, size: 48, color: scheme.primary),
                    const SizedBox(height: 8),
                    Text(
                      'PanierMalin',
                      textAlign: TextAlign.center,
                      style: textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Connectez-vous pour accéder à votre foyer et vos recettes.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (pendingUser != null) ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  UserAvatar(
                                    name: pendingUser.name,
                                    photoPath: pendingUser.photoPath,
                                    radius: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          pendingUser.name,
                                          style: textTheme.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          pendingUser.email,
                                          style: textTheme.bodySmall?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              FilledButton.tonalIcon(
                                onPressed: vm.loading ? null : _unlockBiometrics,
                                icon: const Icon(Icons.fingerprint),
                                label: const Text(LocalBiometricAuthenticator.label),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Adresse e-mail',
                        prefixIcon: Icon(Icons.email_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: AuthValidators.email,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onFieldSubmitted: (_) => vm.loading ? null : _submit(),
                      decoration: InputDecoration(
                        labelText: 'Mot de passe',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _obscure
                              ? 'Afficher le mot de passe'
                              : 'Masquer le mot de passe',
                          icon: Icon(
                            _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: AuthValidators.passwordRequired,
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: vm.loading ? null : _openForgotPassword,
                        child: const Text('Mot de passe oublié ?'),
                      ),
                    ),
                    if (vm.loginCaptchaRequired) ...[
                      const SizedBox(height: 8),
                      PanierCaptchaField(
                        verifier: vm.captchaVerifier,
                        token: _captchaToken,
                        enabled: !vm.loading,
                        onTokenChanged: (token) => setState(() {
                          _captchaToken = token;
                          _captchaError = null;
                        }),
                      ),
                    ],
                    if (_captchaError != null || vm.error != null) ...[
                      const SizedBox(height: 12),
                      AuthErrorBanner(message: _captchaError ?? vm.error!),
                    ],
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: vm.loading ? null : _submit,
                      child: vm.loading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Se connecter'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: vm.loading ? null : _openSignUp,
                      child: const Text('Créer un compte'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            'ou',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const Expanded(child: Divider()),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _SocialLoginButton(
                      icon: Icons.g_mobiledata,
                      label: 'Continuer avec Google',
                      configured: vm.isSocialConfigured(AuthProvider.google),
                      missingMessage: vm.missingSocialConfigMessage(
                        AuthProvider.google,
                      ),
                      loading: vm.loading,
                      onPressed: () => _signInWithSocial(AuthProvider.google),
                    ),
                    const SizedBox(height: 10),
                    _SocialLoginButton(
                      icon: Icons.facebook,
                      label: 'Continuer avec Facebook',
                      configured: vm.isSocialConfigured(AuthProvider.facebook),
                      missingMessage: vm.missingSocialConfigMessage(
                        AuthProvider.facebook,
                      ),
                      loading: vm.loading,
                      onPressed: () => _signInWithSocial(AuthProvider.facebook),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SocialLoginButton extends StatelessWidget {
  const _SocialLoginButton({
    required this.icon,
    required this.label,
    required this.configured,
    required this.missingMessage,
    required this.loading,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final bool configured;
  final String? missingMessage;
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final enabled = configured && !loading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: enabled ? onPressed : null,
          icon: Icon(icon),
          label: Text(label),
        ),
        if (!configured && missingMessage != null) ...[
          const SizedBox(height: 4),
          Text(
            missingMessage!,
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _MissingSocialEmailDialog extends StatefulWidget {
  const _MissingSocialEmailDialog();

  @override
  State<_MissingSocialEmailDialog> createState() =>
      _MissingSocialEmailDialogState();
}

class _MissingSocialEmailDialogState extends State<_MissingSocialEmailDialog> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final outcome = await context
        .read<AuthViewModel>()
        .submitMissingSocialEmail(_email.text);
    if (!mounted || outcome == null) return;
    Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    return AlertDialog(
      title: const Text('Adresse e-mail requise'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                "Facebook n'a pas transmis votre adresse e-mail. Saisissez votre e-mail pour finaliser la connexion.",
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => vm.loading ? null : _submit(),
                decoration: const InputDecoration(
                  labelText: 'Adresse e-mail',
                  prefixIcon: Icon(Icons.email_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: AuthValidators.email,
              ),
              if (vm.error != null) ...[
                const SizedBox(height: 12),
                AuthErrorBanner(message: vm.error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: vm.loading
              ? null
              : () {
                  vm.clearError();
                  vm.clearPendingSocialState();
                  Navigator.of(context).pop();
                },
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: vm.loading ? null : _submit,
          child: const Text('Continuer'),
        ),
      ],
    );
  }
}

class _SocialEmailConflictDialog extends StatefulWidget {
  const _SocialEmailConflictDialog({required this.conflict});

  final SocialEmailConflict conflict;

  @override
  State<_SocialEmailConflictDialog> createState() =>
      _SocialEmailConflictDialogState();
}

class _SocialEmailConflictDialogState
    extends State<_SocialEmailConflictDialog> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submitPassword() async {
    if (!_formKey.currentState!.validate()) return;
    final ok = await context
        .read<AuthViewModel>()
        .confirmSocialLinkWithPassword(_password.text);
    if (ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _submitExistingProvider(AuthProvider provider) async {
    final ok = await context
        .read<AuthViewModel>()
        .confirmSocialLinkWithExistingProvider(provider);
    if (ok && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    final conflict = widget.conflict;
    final pendingLabel = conflict.pendingAccount.provider.label;

    return AlertDialog(
      title: const Text('Compte existant détecté'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Un compte existe déjà avec l'adresse ${conflict.email}. "
                'Connectez-vous d\'abord à ce compte pour y lier $pendingLabel.',
              ),
              if (conflict.hasPassword) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => vm.loading ? null : _submitPassword(),
                  decoration: InputDecoration(
                    labelText: 'Mot de passe du compte existant',
                    prefixIcon: const Icon(Icons.lock_outline),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Afficher' : 'Masquer',
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  validator: AuthValidators.passwordRequired,
                ),
              ],
              if (conflict.existingProviders.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final provider in conflict.existingProviders) ...[
                  OutlinedButton.icon(
                    onPressed: (vm.loading || !vm.isSocialConfigured(provider))
                        ? null
                        : () => _submitExistingProvider(provider),
                    icon: Icon(
                      provider == AuthProvider.google
                          ? Icons.g_mobiledata
                          : Icons.facebook,
                    ),
                    label: Text('Confirmer avec ${provider.label}'),
                  ),
                  const SizedBox(height: 6),
                ],
              ],
              if (vm.error != null) ...[
                const SizedBox(height: 12),
                AuthErrorBanner(message: vm.error!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: vm.loading
              ? null
              : () {
                  vm.clearError();
                  vm.clearPendingSocialState();
                  Navigator.of(context).pop();
                },
          child: const Text('Annuler'),
        ),
        if (conflict.hasPassword)
          FilledButton(
            onPressed: vm.loading ? null : _submitPassword,
            child: const Text('Confirmer et lier'),
          ),
      ],
    );
  }
}
