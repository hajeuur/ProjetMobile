import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/integration/user_data.dart';
import '../../users/ui/household_member_form_screen.dart';
import '../../users/viewmodels/household_view_model.dart';

/// Ouvre la fiche d'un membre dans la Gestion 1 (Utilisateurs et Foyer) pour
/// compléter son profil santé.
///
/// La Gestion 6 ne modifie jamais `household_members` elle-même : c'est
/// l'écran de la Gestion 1 qui enregistre. Au retour, toutes les gestions
/// sont rechargées (le BMR peut maintenant être calculé).
Future<void> ouvrirFicheMembre(BuildContext context, int memberId) async {
  final messenger = ScaffoldMessenger.of(context);
  HouseholdViewModel foyer;
  try {
    foyer = context.read<HouseholdViewModel>();
  } catch (_) {
    // Gestion 1 absente (tests, intégration partielle).
    messenger.showSnackBar(
      const SnackBar(content: Text('La fiche du foyer n\'est pas disponible.')),
    );
    return;
  }
  await foyer.load();
  final membre = foyer.members.where((m) => m.id == memberId).firstOrNull;
  if (!context.mounted) return;
  if (membre == null) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Membre introuvable dans votre foyer.')),
    );
    return;
  }
  foyer.clearError();
  await Navigator.of(context).push<bool>(
    MaterialPageRoute<bool>(
      builder: (_) => HouseholdMemberFormScreen(member: membre),
    ),
  );
  if (context.mounted) reloadAllGestions(context);
}

/// Message « Complétez le profil » avec le bouton vers la fiche du membre.
class CompleterProfil extends StatelessWidget {
  const CompleterProfil({
    super.key,
    required this.message,
    required this.memberId,
  });

  final String message;
  final int memberId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icône + texte : l'information ne repose pas sur la couleur.
              Icon(Icons.info_outline, size: 18, color: theme.colorScheme.error),
              const SizedBox(width: 6),
              Expanded(child: Text(message, style: theme.textTheme.bodySmall)),
            ],
          ),
          const SizedBox(height: 4),
          OutlinedButton.icon(
            onPressed: () => ouvrirFicheMembre(context, memberId),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Compléter le profil'),
          ),
        ],
      ),
    );
  }
}
