import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../recipes/viewmodels/meal_plan_view_model.dart';
import '../../recipes/viewmodels/recipe_list_view_model.dart';
import '../../recipes/viewmodels/recipe_stats_view_model.dart';
import '../services/profile_photo_picker.dart';

/// Bannière d'erreur réutilisant les couleurs sémantiques du thème Material 3.
class AuthErrorBanner extends StatelessWidget {
  const AuthErrorBanner({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// Avatar circulaire affichant la photo locale de l'utilisateur ou son initiale.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.name,
    this.photoPath,
    this.radius = 20,
  });

  final String name;
  final String? photoPath;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initial = name.trim().isNotEmpty
        ? name.trim().characters.first.toUpperCase()
        : '?';
    final fallback = CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      child: Text(
        initial,
        style: TextStyle(fontSize: radius * 0.85, fontWeight: FontWeight.w600),
      ),
    );

    final path = photoPath;
    if (path == null || path.isEmpty) return fallback;

    return ClipOval(
      child: Image.file(
        File(path),
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

/// Texte masqué quand les informations personnelles sont cachées par le
/// capteur gyroscope (rotation rapide du poignet).
class SecretText extends StatelessWidget {
  const SecretText(this.text, {super.key, this.style, this.hidden = false});

  final String text;
  final TextStyle? style;
  final bool hidden;

  @override
  Widget build(BuildContext context) =>
      Text(hidden ? '••••••' : text, style: style);
}

/// Résultat du sélecteur de photo de profil.
class PhotoPickResult {
  const PhotoPickResult({this.photoPath, this.cleared = false, this.source});

  final String? photoPath;
  final bool cleared;

  /// Source utilisée quand une photo a été prise (caméra ou galerie).
  final ProfilePhotoSource? source;
}

/// Affiche une feuille modale pour choisir la photo via la caméra frontale,
/// la galerie, ou la retirer.
Future<PhotoPickResult?> pickProfilePhotoSheet(
  BuildContext context,
  ProfilePhotoPicker picker, {
  required bool hasPhoto,
}) async {
  final canCamera = picker.supportsCamera;
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.camera_front_outlined),
            title: const Text('Prendre une photo (caméra frontale)'),
            subtitle: canCamera
                ? null
                : const Text("Pas d'appareil photo sur cet appareil"),
            enabled: canCamera,
            onTap: () => Navigator.pop(c, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choisir dans la galerie'),
            onTap: () => Navigator.pop(c, 'gallery'),
          ),
          if (hasPhoto)
            ListTile(
              leading: Icon(Icons.delete_outline, color: Theme.of(c).colorScheme.error),
              title: Text(
                'Retirer la photo',
                style: TextStyle(color: Theme.of(c).colorScheme.error),
              ),
              onTap: () => Navigator.pop(c, 'clear'),
            ),
        ],
      ),
    ),
  );

  if (action == null) return null;
  if (action == 'clear') return const PhotoPickResult(cleared: true);

  final source = action == 'camera'
      ? ProfilePhotoSource.frontCamera
      : ProfilePhotoSource.gallery;
  try {
    final path = await picker.pickPhoto(source);
    if (path == null) return null;
    return PhotoPickResult(photoPath: path, source: source);
  } catch (e) {
    if (context.mounted) {
      showUserSnack(context, 'Impossible de récupérer la photo : $e');
    }
    return null;
  }
}

void showUserSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Boîte de dialogue de confirmation avant déconnexion.
Future<bool> confirmLogoutDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Se déconnecter ?'),
      content: const Text(
        'Vous devrez saisir vos identifiants pour accéder de nouveau à votre compte.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Se déconnecter'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Recharge les ViewModels de la gestion Recettes si présents dans l'arbre.
void refreshRecipesContext(BuildContext context) {
  try {
    context.read<RecipeListViewModel>().load();
  } catch (_) {}
  try {
    context.read<MealPlanViewModel>().load();
  } catch (_) {}
  try {
    context.read<RecipeStatsViewModel>().load();
  } catch (_) {}
}
