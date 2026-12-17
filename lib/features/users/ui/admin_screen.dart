import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/user.dart';
import '../viewmodels/admin_view_model.dart';
import '../viewmodels/auth_view_model.dart';
import '../viewmodels/household_view_model.dart';
import 'account_screen.dart';
import 'auth_widgets.dart';

/// Espace d'administration des comptes locaux et des sessions.
class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AdminViewModel>().load();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    final confirmed = await confirmLogoutDialog(context);
    if (!confirmed || !mounted) return;
    await context.read<AuthViewModel>().logout();
    if (!mounted) return;
    _resetFeatureViewModels();
  }

  void _resetFeatureViewModels() {
    try {
      context.read<AdminViewModel>().reset();
    } catch (_) {}
    try {
      context.read<HouseholdViewModel>().reset();
    } catch (_) {}
  }

  Future<void> _openAccount() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const AccountScreen()),
    );
    if (!mounted) return;
    final authVm = context.read<AuthViewModel>();
    if (authVm.isAuthenticated && authVm.currentUser!.isAdmin) {
      context.read<AdminViewModel>().load();
    }
  }

  Future<bool> _confirmAction({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = true,
  }) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            onPressed: () => Navigator.pop(c, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _toggleUserActive(AppUser user) async {
    final userId = user.id;
    if (userId == null) return;
    final targetActive = !user.active;

    if (!targetActive) {
      final confirmed = await _confirmAction(
        title: 'Désactiver ce compte ?',
        message:
            '${user.name} (${user.email}) ne pourra plus se connecter tant que son accès ne sera pas réactivé.',
        confirmLabel: 'Désactiver',
      );
      if (!confirmed || !mounted) return;
    }

    final adminVm = context.read<AdminViewModel>();
    final ok = await adminVm.setUserActive(
      userId: userId,
      active: targetActive,
    );
    if (!mounted) return;
    if (ok) {
      if (adminVm.service.userSession.currentUser == null) {
        _resetFeatureViewModels();
        await context.read<AuthViewModel>().syncSessionCleared();
        if (!mounted) return;
      }
      showUserSnack(
        context,
        targetActive
            ? 'Accès réactivé pour ${user.name}.'
            : 'Compte de ${user.name} désactivé.',
      );
    }
  }

  Future<void> _deleteUser(AppUser user) async {
    final userId = user.id;
    if (userId == null) return;

    final confirmed = await _confirmAction(
      title: 'Supprimer cet utilisateur ?',
      message:
          'Supprimer définitivement ${user.name} (${user.email}) ainsi que toutes les données de son foyer ? Cette action est irréversible.',
      confirmLabel: 'Supprimer',
    );
    if (!confirmed || !mounted) return;

    final adminVm = context.read<AdminViewModel>();
    final ok = await adminVm.deleteUser(userId);
    if (!mounted) return;
    if (ok) {
      if (adminVm.service.userSession.currentUser == null) {
        _resetFeatureViewModels();
        await context.read<AuthViewModel>().syncSessionCleared();
        if (!mounted) return;
      }
      showUserSnack(
        context,
        'Utilisateur ${user.name} et données du foyer supprimés.',
      );
    }
  }

  Future<void> _revokeAllSessions() async {
    final confirmed = await _confirmAction(
      title: 'Révoquer toutes les sessions ?',
      message:
          'Toutes les sessions actives et le déverrouillage biométrique seront révoqués sur cet appareil, y compris votre session actuelle. Vous devrez vous reconnecter.',
      confirmLabel: 'Révoquer',
    );
    if (!confirmed || !mounted) return;

    final adminVm = context.read<AdminViewModel>();
    final ok = await adminVm.revokeAllSessions();
    if (!mounted) return;
    if (ok) {
      _resetFeatureViewModels();
      await context.read<AuthViewModel>().syncSessionCleared();
      if (!mounted) return;
      showUserSnack(context, 'Toutes les sessions ont été révoquées.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final authVm = context.watch<AuthViewModel>();
    final adminVm = context.watch<AdminViewModel>();
    final currentUser = authVm.currentUser;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Administration'),
        actions: [
          IconButton(
            tooltip: 'Mon compte',
            icon: const Icon(Icons.person_outline),
            onPressed: _openAccount,
          ),
          IconButton(
            tooltip: 'Se déconnecter',
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => adminVm.load(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        UserAvatar(
                          name: currentUser?.name ?? '',
                          photoPath: currentUser?.photoPath,
                          radius: 22,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                currentUser?.name ?? 'Administrateur',
                                style: textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                currentUser?.email ?? '',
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
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _StatChip(
                          icon: Icons.people_outline,
                          label: '${adminVm.totalUsersCount} compte(s)',
                        ),
                        _StatChip(
                          icon: Icons.verified_user_outlined,
                          label: '${adminVm.activeUsersCount} actif(s)',
                        ),
                        _StatChip(
                          icon: Icons.admin_panel_settings_outlined,
                          label: '${adminVm.totalAdminsCount} admin(s)',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: adminVm.loading ? null : _revokeAllSessions,
                      icon: Icon(
                        Icons.phonelink_erase_outlined,
                        color: scheme.error,
                      ),
                      label: Text(
                        'Révoquer toutes les sessions',
                        style: TextStyle(color: scheme.error),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                labelText: 'Rechercher un utilisateur',
                hintText: 'Nom ou adresse e-mail',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Effacer la recherche',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                          adminVm.search('');
                        },
                      ),
              ),
              onChanged: (value) {
                setState(() {});
                adminVm.search(value);
              },
            ),
            if (adminVm.error != null) ...[
              const SizedBox(height: 12),
              AuthErrorBanner(message: adminVm.error!),
            ],
            const SizedBox(height: 12),
            if (adminVm.loading && adminVm.users.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (adminVm.users.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('Aucun utilisateur trouvé.'),
                  ),
                ),
              )
            else
              for (final user in adminVm.users)
                _AdminUserCard(
                  user: user,
                  isCurrentUser: user.id != null && user.id == currentUser?.id,
                  loading: adminVm.loading,
                  canDisable: adminVm.canDisable(user),
                  canDelete: adminVm.canDelete(user),
                  onToggleActive: () => _toggleUserActive(user),
                  onDelete: () => _deleteUser(user),
                ),
          ],
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _AdminUserCard extends StatelessWidget {
  const _AdminUserCard({
    required this.user,
    required this.isCurrentUser,
    required this.loading,
    required this.canDisable,
    required this.canDelete,
    required this.onToggleActive,
    required this.onDelete,
  });

  final AppUser user;
  final bool isCurrentUser;
  final bool loading;
  final bool canDisable;
  final bool canDelete;
  final VoidCallback onToggleActive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isLastAdminProtected = user.isAdmin && (!canDisable || !canDelete);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                UserAvatar(
                  name: user.name,
                  photoPath: user.photoPath,
                  radius: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isCurrentUser ? '${user.name} (vous)' : user.name,
                        style: textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        user.email,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _Badge(
                  label: user.role.label,
                  backgroundColor: user.isAdmin
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest,
                  foregroundColor: user.isAdmin
                      ? scheme.onPrimaryContainer
                      : scheme.onSurfaceVariant,
                ),
                _Badge(
                  label: user.active ? 'Actif' : 'Désactivé',
                  backgroundColor: user.active
                      ? scheme.secondaryContainer
                      : scheme.errorContainer,
                  foregroundColor: user.active
                      ? scheme.onSecondaryContainer
                      : scheme.onErrorContainer,
                ),
                _Badge(
                  label: user.provider.label,
                  backgroundColor: scheme.surfaceContainerHighest,
                  foregroundColor: scheme.onSurfaceVariant,
                ),
              ],
            ),
            if (isLastAdminProtected) ...[
              const SizedBox(height: 8),
              Text(
                'Dernier administrateur : désactivation et suppression impossibles.',
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: (!loading && canDisable) ? onToggleActive : null,
                  icon: Icon(
                    user.active
                        ? Icons.block_outlined
                        : Icons.check_circle_outline,
                    size: 18,
                  ),
                  label: Text(user.active ? 'Désactiver' : 'Réactiver'),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: (!loading && canDelete) ? onDelete : null,
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: (!loading && canDelete) ? scheme.error : null,
                  ),
                  label: Text(
                    'Supprimer',
                    style: (!loading && canDelete)
                        ? TextStyle(color: scheme.error)
                        : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: foregroundColor,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}
