import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../recipes/integration/gateways.dart';
import '../logic/dietary_options.dart';
import '../models/household_member.dart';
import '../viewmodels/household_view_model.dart';
import '../viewmodels/user_sensor_view_model.dart';
import 'auth_widgets.dart';
import 'household_member_form_screen.dart';

/// Écran de gestion des membres du foyer et aperçu du profil commun.
class HouseholdScreen extends StatefulWidget {
  const HouseholdScreen({super.key});

  @override
  State<HouseholdScreen> createState() => _HouseholdScreenState();
}

class _HouseholdScreenState extends State<HouseholdScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<HouseholdViewModel>().loadIfNeeded();
    });
  }

  Future<void> _openForm([HouseholdMember? member]) async {
    context.read<HouseholdViewModel>().clearError();
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => HouseholdMemberFormScreen(member: member),
      ),
    );
  }

  Future<void> _confirmDelete(HouseholdMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer ce membre ?'),
        content: Text('Retirer ${member.name} du foyer ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || member.id == null) return;
    final ok = await context.read<HouseholdViewModel>().deleteMember(member.id!);
    if (ok && mounted) {
      showUserSnack(context, '${member.name} retiré du foyer.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HouseholdViewModel>();
    final concealed = context.watch<UserSensorViewModel>().concealPersonalInfo;
    final profile = vm.profile;

    return Scaffold(
      appBar: AppBar(title: const Text('Mon foyer')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Ajouter un membre'),
      ),
      body: vm.loading && vm.members.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                _CommonProfileCard(profile: profile, concealed: concealed),
                if (vm.error != null) ...[
                  const SizedBox(height: 12),
                  AuthErrorBanner(message: vm.error!),
                ],
                const SizedBox(height: 16),
                Text(
                  'Membres (${vm.members.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (vm.members.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Icon(Icons.groups_outlined, size: 48),
                          SizedBox(height: 8),
                          Text(
                            'Aucun membre dans le foyer.',
                            textAlign: TextAlign.center,
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Ajoutez les membres pour adapter les recettes à leurs allergies, régimes et besoins caloriques.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final member in vm.members)
                    _MemberCard(
                      member: member,
                      concealed: concealed,
                      onEdit: () => _openForm(member),
                      onDelete: () => _confirmDelete(member),
                    ),
              ],
            ),
    );
  }
}

class _CommonProfileCard extends StatelessWidget {
  const _CommonProfileCard({required this.profile, required this.concealed});

  final HouseholdProfile profile;
  final bool concealed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Profil commun du foyer',
              style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              '${profile.memberCount} membre${profile.memberCount > 1 ? 's' : ''} · ${profile.dailyCaloriesPerPerson.round()} kcal/jour par pers.',
              style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Text('Allergies (union)', style: textTheme.labelLarge),
            const SizedBox(height: 4),
            if (concealed)
              const SecretText('', hidden: true)
            else if (profile.allergies.isEmpty)
              const Text('Aucune allergie déclarée')
            else
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final a in profile.allergies)
                    Chip(
                      label: Text(allergyLabel(a)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            const SizedBox(height: 10),
            Text('Régimes communs (intersection)', style: textTheme.labelLarge),
            const SizedBox(height: 4),
            if (concealed)
              const SecretText('', hidden: true)
            else if (profile.diets.isEmpty)
              const Text('Aucun régime commun')
            else
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final d in profile.diets)
                    Chip(
                      label: Text(dietLabel(d)),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _MemberCard extends StatelessWidget {
  const _MemberCard({
    required this.member,
    required this.concealed,
    required this.onEdit,
    required this.onDelete,
  });

  final HouseholdMember member;
  final bool concealed;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final allergiesText = member.allergies.isEmpty
        ? 'Aucune allergie'
        : member.allergies.map(allergyLabel).join(', ');
    final dietsText = member.diets.isEmpty
        ? 'Aucun régime'
        : member.diets.map(dietLabel).join(', ');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: concealed
            ? const CircleAvatar(child: Icon(Icons.person_outline))
            : CircleAvatar(
                child: Text(
                  member.name.trim().isNotEmpty
                      ? member.name.trim().characters.first.toUpperCase()
                      : '?',
                ),
              ),
        title: SecretText(member.name, hidden: concealed),
        subtitle: concealed
            ? const SecretText('', hidden: true)
            : Text(
                '${member.calorieTarget.round()} kcal/jour\n'
                'Allergies : $allergiesText\n'
                'Régimes : $dietsText',
              ),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: concealed ? 'Modifier le membre' : 'Modifier ${member.name}',
              icon: const Icon(Icons.edit_outlined),
              onPressed: onEdit,
            ),
            IconButton(
              tooltip: concealed ? 'Supprimer le membre' : 'Supprimer ${member.name}',
              icon: const Icon(Icons.delete_outline),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
