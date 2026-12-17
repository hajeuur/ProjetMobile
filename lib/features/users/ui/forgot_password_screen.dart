import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../logic/auth_validators.dart';
import '../services/auth_service.dart';
import '../viewmodels/auth_view_model.dart';
import 'auth_widgets.dart';

/// Écran de réinitialisation de mot de passe par code EmailJS (6 chiffres, 10 min).
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail});

  final String? initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailFormKey = GlobalKey<FormState>();
  final _resetFormKey = GlobalKey<FormState>();
  late final TextEditingController _email;
  final _code = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirm = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  PasswordResetRequestInfo? _requestInfo;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(text: widget.initialEmail ?? '');
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _newPassword.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    if (!_emailFormKey.currentState!.validate()) return;
    final vm = context.read<AuthViewModel>();
    final info = await vm.requestPasswordReset(_email.text);
    if (!mounted || info == null) return;
    setState(() => _requestInfo = info);
    showUserSnack(context, 'Code envoyé à ${info.email}.');
  }

  Future<void> _confirmReset() async {
    if (!_resetFormKey.currentState!.validate()) return;
    final vm = context.read<AuthViewModel>();
    final ok = await vm.confirmPasswordReset(
      email: _email.text,
      code: _code.text,
      newPassword: _newPassword.text,
    );
    if (!mounted || !ok) return;
    showUserSnack(
      context,
      'Mot de passe réinitialisé. Vous pouvez maintenant vous connecter.',
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final configured = vm.isPasswordResetEmailConfigured;

    return Scaffold(
      appBar: AppBar(title: const Text('Mot de passe oublié')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Recevez un code à 6 chiffres par e-mail (valable 10 minutes) pour définir un nouveau mot de passe.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (!configured &&
                      vm.missingPasswordResetEmailConfigMessage != null) ...[
                    const SizedBox(height: 12),
                    AuthErrorBanner(
                      message: vm.missingPasswordResetEmailConfigMessage!,
                    ),
                  ],
                  const SizedBox(height: 16),
                  Form(
                    key: _emailFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextFormField(
                          controller: _email,
                          enabled: !vm.loading,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.done,
                          decoration: const InputDecoration(
                            labelText: 'Adresse e-mail du compte',
                            prefixIcon: Icon(Icons.email_outlined),
                            border: OutlineInputBorder(),
                          ),
                          validator: AuthValidators.email,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed:
                              (vm.loading || !configured) ? null : _sendCode,
                          icon: const Icon(Icons.send_outlined),
                          label: Text(
                            _requestInfo == null
                                ? 'Envoyer le code'
                                : 'Renvoyer un code',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_requestInfo != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Code envoyé à ${_requestInfo!.email}. '
                        'Renvois restants : ${_requestInfo!.remainingSendsInWindow}.',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Form(
                      key: _resetFormKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            controller: _code,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'Code à 6 chiffres',
                              prefixIcon: Icon(Icons.pin_outlined),
                              border: OutlineInputBorder(),
                              counterText: '',
                            ),
                            validator: (v) {
                              final clean = v?.trim() ?? '';
                              if (!RegExp(r'^\d{6}$').hasMatch(clean)) {
                                return 'Le code doit contenir 6 chiffres.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _newPassword,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: 'Nouveau mot de passe',
                              helperText: '8 caractères minimum',
                              prefixIcon: const Icon(Icons.lock_outline),
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip: _obscurePassword
                                    ? 'Afficher'
                                    : 'Masquer',
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                              ),
                            ),
                            validator: AuthValidators.newPassword,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _confirm,
                            obscureText: _obscureConfirm,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) =>
                                vm.loading ? null : _confirmReset(),
                            decoration: InputDecoration(
                              labelText: 'Confirmer le nouveau mot de passe',
                              prefixIcon: const Icon(Icons.lock_outline),
                              border: const OutlineInputBorder(),
                              suffixIcon: IconButton(
                                tooltip:
                                    _obscureConfirm ? 'Afficher' : 'Masquer',
                                icon: Icon(
                                  _obscureConfirm
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () => setState(
                                  () => _obscureConfirm = !_obscureConfirm,
                                ),
                              ),
                            ),
                            validator: (v) => AuthValidators.confirmPassword(
                              v,
                              _newPassword.text,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: vm.loading ? null : _confirmReset,
                            child: vm.loading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Réinitialiser le mot de passe'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (vm.error != null) ...[
                    const SizedBox(height: 16),
                    AuthErrorBanner(message: vm.error!),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
