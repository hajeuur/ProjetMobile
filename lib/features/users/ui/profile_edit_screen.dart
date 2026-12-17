import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../logic/auth_validators.dart';
import '../services/profile_photo_picker.dart';
import '../services/user_sensors.dart';
import '../viewmodels/auth_view_model.dart';
import '../viewmodels/user_sensor_view_model.dart';
import 'auth_widgets.dart';

/// Écran de modification du profil utilisateur (nom, e-mail, photo).
class ProfileEditScreen extends StatefulWidget {
  const ProfileEditScreen({super.key});

  @override
  State<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _email;
  String? _photoPath;
  bool _clearPhoto = false;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthViewModel>().currentUser;
    _name = TextEditingController(text: user?.name ?? '');
    _email = TextEditingController(text: user?.email ?? '');
    _photoPath = user?.photoPath;
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final picker = context.read<ProfilePhotoPicker>();
    final result = await pickProfilePhotoSheet(
      context,
      picker,
      hasPhoto: !_clearPhoto && _photoPath != null && _photoPath!.isNotEmpty,
    );
    if (result == null || !mounted) return;
    final path = result.photoPath;
    if (path != null && result.source == ProfilePhotoSource.frontCamera) {
      await _checkFace(path);
      if (!mounted) return;
    }
    setState(() {
      if (result.cleared) {
        _photoPath = null;
        _clearPhoto = true;
      } else {
        _photoPath = result.photoPath;
        _clearPhoto = false;
      }
    });
  }

  /// Contrôle optionnel (caméra avant) : avertit si aucun visage n'est visible,
  /// sans bloquer la sélection de la photo.
  Future<void> _checkFace(String path) async {
    final result = await context.read<UserSensorViewModel>().checkFace(path);
    if (result == FaceCheckResult.notVisible && mounted) {
      showUserSnack(context, 'Aucun visage détecté dans la photo.');
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final vm = context.read<AuthViewModel>();
    final ok = await vm.updateProfile(
      name: _name.text,
      email: _email.text,
      photoPath: _photoPath,
      clearPhoto: _clearPhoto,
    );
    if (ok && mounted) {
      showUserSnack(context, 'Profil mis à jour.');
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    return Scaffold(
      appBar: AppBar(title: const Text('Modifier le profil')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Column(
                  children: [
                    UserAvatar(
                      name: _name.text.trim().isEmpty
                          ? (vm.currentUser?.name ?? '')
                          : _name.text,
                      photoPath: _clearPhoto ? null : _photoPath,
                      radius: 44,
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: vm.loading ? null : _pickPhoto,
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Changer la photo'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Nom complet',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
                validator: AuthValidators.name,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Adresse e-mail',
                  prefixIcon: Icon(Icons.email_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: AuthValidators.email,
              ),
              if (vm.error != null) ...[
                const SizedBox(height: 16),
                AuthErrorBanner(message: vm.error!),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: vm.loading ? null : _save,
                child: vm.loading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Enregistrer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Boîte de dialogue de changement de mot de passe.
Future<void> showChangePasswordDialog(
  BuildContext context, {
  required bool hasLocalPassword,
}) async {
  context.read<AuthViewModel>().clearError();
  await showDialog<void>(
    context: context,
    builder: (_) => _ChangePasswordDialog(hasLocalPassword: hasLocalPassword),
  );
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.hasLocalPassword});

  final bool hasLocalPassword;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final ok = await context.read<AuthViewModel>().changePassword(
          currentPassword: widget.hasLocalPassword ? _current.text : null,
          newPassword: _next.text,
        );
    if (ok && mounted) {
      Navigator.of(context).pop();
      showUserSnack(context, 'Mot de passe modifié.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    return AlertDialog(
      title: Text(
        widget.hasLocalPassword
            ? 'Changer le mot de passe'
            : 'Définir un mot de passe',
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.hasLocalPassword) ...[
                TextFormField(
                  controller: _current,
                  obscureText: _obscure,
                  decoration: const InputDecoration(
                    labelText: 'Mot de passe actuel',
                    border: OutlineInputBorder(),
                  ),
                  validator: AuthValidators.passwordRequired,
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _next,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: 'Nouveau mot de passe',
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
                validator: AuthValidators.newPassword,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirm,
                obscureText: _obscure,
                decoration: const InputDecoration(
                  labelText: 'Confirmer le nouveau mot de passe',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => AuthValidators.confirmPassword(v, _next.text),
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
                  Navigator.of(context).pop();
                },
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: vm.loading ? null : _submit,
          child: const Text('Valider'),
        ),
      ],
    );
  }
}
