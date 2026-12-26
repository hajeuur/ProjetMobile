import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../features/magasin/screens/store_list_screen.dart';
import '../../features/magasin/view_models/geofence_settings_view_model.dart';
import '../../features/magasin/view_models/store_list_view_model.dart';
import '../../features/recipes/models/meal_plan.dart';
import '../../features/recipes/services/recipe_service.dart';
import '../../features/recipes/ui/chef_screen.dart';
import '../../features/recipes/ui/recipes_home_screen.dart';
import '../../features/shopping/logic/budget_forecast.dart';
import '../../features/shopping/models/dates.dart' show formatDt;
import '../../features/shopping/services/shopping_service.dart';
import '../../features/shopping/ui/shopping_home_screen.dart';
import '../../features/shopping/ui/widgets.dart' show budgetColor;
import '../../features/users/ui/household_screen.dart';
import '../../features/users/viewmodels/auth_view_model.dart';
import '../../features/users/viewmodels/household_view_model.dart';
import '../integration/user_data.dart';
import 'app_widgets.dart';
import 'dashboard_view_model.dart';

/// Tableau de bord de PanierMalin, après la connexion : le résumé du jour
/// (budget, liste de courses, repas, produits à consommer vite) puis une
/// entrée par gestion. Chaque gestion s'ouvre avec ses propres onglets.
class AppHomeScreen extends StatelessWidget {
  const AppHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    ShoppingService? shopping;
    try {
      shopping = context.read<ShoppingService>();
    } catch (_) {}
    return ChangeNotifierProvider(
      create: (c) => DashboardViewModel(recipes: c.read<RecipeService>(), shopping: shopping)..load(),
      child: const _StoreAlertsBinder(child: _HouseholdWatcher(child: _DashboardView())),
    );
  }
}

/// Alertes de proximité (gestion 4) : actives pour le compte connecté, arrêtées
/// à la déconnexion (cet écran n'existe que pendant une session).
class _StoreAlertsBinder extends StatefulWidget {
  const _StoreAlertsBinder({required this.child});
  final Widget child;

  @override
  State<_StoreAlertsBinder> createState() => _StoreAlertsBinderState();
}

class _StoreAlertsBinderState extends State<_StoreAlertsBinder> {
  GeofenceSettingsViewModel? _alerts;

  @override
  void initState() {
    super.initState();
    _alerts = _maybeRead<GeofenceSettingsViewModel>(context);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await _alerts?.syncUser();
      } catch (e) {
        debugPrint('Alertes magasins indisponibles : $e');
      }
    });
  }

  @override
  void dispose() {
    _alerts?.suspend().catchError((Object e) => debugPrint('Alertes magasins : $e'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Recharge le résumé quand le foyer change (gestion 1 : membres, allergies…).
class _HouseholdWatcher extends StatefulWidget {
  const _HouseholdWatcher({required this.child});
  final Widget child;

  @override
  State<_HouseholdWatcher> createState() => _HouseholdWatcherState();
}

class _HouseholdWatcherState extends State<_HouseholdWatcher> {
  int? _revision;

  @override
  Widget build(BuildContext context) {
    final household = _maybeRead<HouseholdViewModel>(context);
    if (household != null) {
      final rev = context.select<HouseholdViewModel, int>((h) => h.revision);
      if (_revision != null && rev != _revision) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) context.read<DashboardViewModel>().load();
        });
      }
      _revision = rev;
    }
    return widget.child;
  }
}

T? _maybeRead<T>(BuildContext context) {
  try {
    return context.read<T>();
  } catch (_) {
    return null;
  }
}

class _DashboardView extends StatelessWidget {
  const _DashboardView();

  /// Ouvre un écran puis rafraîchit tout : il a pu changer les données d'une
  /// autre gestion (ingrédients envoyés aux courses, foyer modifié…).
  Future<void> _open(BuildContext context, Widget screen) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    if (!context.mounted) return;
    reloadAllGestions(context);
    await context.read<DashboardViewModel>().load();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<DashboardViewModel>();
    final theme = Theme.of(context);
    final hasShopping = vm.shopping != null;
    final hasUsers = _maybeRead<HouseholdViewModel>(context) != null;
    final hasStores = _maybeRead<StoreListViewModel>(context) != null;
    final name = _maybeRead<AuthViewModel>(context)?.currentUser?.name.trim();
    final today = DateFormat('EEEE d MMMM', 'fr_FR').format(vm.now);

    return Scaffold(
      appBar: AppBar(title: const Text('PanierMalin')),
      body: RefreshIndicator(
        onRefresh: vm.load,
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              name == null || name.isEmpty ? 'Bonjour 👋' : 'Bonjour $name 👋',
              style: theme.textTheme.headlineSmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text('${today[0].toUpperCase()}${today.substring(1)}', style: theme.textTheme.bodyMedium),
          ),
          if (vm.error != null)
            Padding(padding: const EdgeInsets.all(8), child: Text(vm.error!, style: TextStyle(color: theme.colorScheme.error))),
          const SectionTitle('Aujourd\'hui'),
          if (vm.loading && vm.household == null)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (hasShopping) ...[
              _BudgetCard(vm: vm, onTap: () => _open(context, const ShoppingHomeScreen(initialTab: 2))),
              _InfoCard(
                icon: Icons.checklist,
                title: 'Liste de courses',
                value: vm.pendingItems == 0
                    ? 'Rien à acheter'
                    : '${vm.pendingItems} article${vm.pendingItems > 1 ? 's' : ''} à acheter',
                onTap: () => _open(context, const ShoppingHomeScreen()),
              ),
            ],
            _MealsCard(vm: vm, onTap: () => _open(context, const RecipesHomeScreen(initialTab: 1))),
            _ExpiringCard(vm: vm, onChef: () => _open(context, const ChefScreen())),
          ],
          const SectionTitle('Mes gestions'),
          if (hasShopping)
            _GestionTile(
              icon: Icons.shopping_cart,
              title: 'Courses et Budget',
              subtitle: 'Listes, tickets de caisse, budget du mois, alertes de prix',
              onTap: () => _open(context, const ShoppingHomeScreen()),
            ),
          _GestionTile(
            icon: Icons.menu_book,
            title: 'Recettes',
            subtitle: 'Recettes, planning de la semaine, mode cuisine, Chef IA',
            onTap: () => _open(context, const RecipesHomeScreen()),
          ),
          if (hasStores)
            _GestionTile(
              icon: Icons.storefront,
              title: 'Magasins',
              subtitle: 'Carte, comparateur de panier, boussole, alertes de proximité',
              onTap: () => _open(context, const StoreListScreen()),
            ),
          if (hasUsers)
            _GestionTile(
              icon: Icons.groups,
              title: 'Mon foyer',
              subtitle: _householdSummary(vm),
              onTap: () => _open(context, const HouseholdScreen()),
            ),
          const _GestionTile(icon: Icons.inventory_2_outlined, title: 'Produits et Stock', subtitle: 'Gestion 2 — bientôt'),
          const _GestionTile(icon: Icons.directions_walk, title: 'Activité et Santé', subtitle: 'Gestion 6 — bientôt'),
        ]),
      ),
    );
  }

  static String _householdSummary(DashboardViewModel vm) {
    final h = vm.household;
    if (h == null) return 'Membres, allergies, régimes, objectif calorique';
    return [
      '${h.memberCount} membre${h.memberCount > 1 ? 's' : ''}',
      if (h.allergies.isNotEmpty) 'allergies : ${h.allergies.join(', ')}',
      if (h.diets.isNotEmpty) h.diets.join(', '),
      '${h.dailyCaloriesPerPerson.round()} kcal/j',
    ].join(' · ');
  }
}

/// Carte cliquable du résumé du jour.
class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.title, required this.value, this.color, this.child, this.onTap});
  final IconData icon;
  final String title;
  final String value;
  final Color? color;
  final Widget? child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, size: 20, color: color ?? theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: theme.textTheme.labelLarge)),
              if (onTap != null) Icon(Icons.chevron_right, color: theme.colorScheme.outline),
            ]),
            const SizedBox(height: 6),
            Text(value, style: theme.textTheme.titleMedium?.copyWith(color: color)),
            if (child != null) ...[const SizedBox(height: 8), child!],
          ]),
        ),
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({required this.vm, required this.onTap});
  final DashboardViewModel vm;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = vm.budget;
    if (s == null) return const SizedBox.shrink();
    final color = budgetColor(context, s.level);
    final amount = s.amount;
    return _InfoCard(
      icon: Icons.account_balance_wallet,
      title: 'Budget du mois',
      value: amount == null ? 'Dépensé : ${formatDt(s.spent)}' : '${formatDt(s.spent)} sur ${formatDt(amount)}',
      color: s.level == BudgetLevel.none ? null : color,
      onTap: onTap,
      child: amount == null
          ? const Text('Aucun budget défini pour ce mois.')
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: s.ratio.clamp(0, 1).toDouble(), minHeight: 8, color: color),
              ),
              const SizedBox(height: 6),
              Text(s.forecastOverrun
                  ? '${s.level.label} · dépassement prévu en fin de mois'
                  : '${s.level.label} · ${s.daysLeft} jour${s.daysLeft > 1 ? 's' : ''} restant${s.daysLeft > 1 ? 's' : ''}'),
            ]),
    );
  }
}

class _MealsCard extends StatelessWidget {
  const _MealsCard({required this.vm, required this.onTap});
  final DashboardViewModel vm;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final meals = vm.todayMeals;
    return _InfoCard(
      icon: Icons.restaurant_menu,
      title: 'Repas du jour',
      value: meals.isEmpty ? 'Rien de prévu aujourd\'hui' : '${meals.length} repas prévu${meals.length > 1 ? 's' : ''}',
      onTap: onTap,
      child: meals.isEmpty
          ? const Text('Planifiez vos repas ou générez le menu de la semaine.')
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final m in meals)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(children: [
                    Icon(m.status == MealStatus.cooked ? Icons.check_circle : Icons.schedule, size: 16),
                    const SizedBox(width: 6),
                    Expanded(child: Text('${m.meal.label} · ${m.recipe?.title ?? 'Recette'} (${m.servings} p.)')),
                  ]),
                ),
            ]),
    );
  }
}

class _ExpiringCard extends StatelessWidget {
  const _ExpiringCard({required this.vm, required this.onChef});
  final DashboardViewModel vm;
  final VoidCallback onChef;

  @override
  Widget build(BuildContext context) {
    final items = vm.expiring;
    final today = DateTime(vm.now.year, vm.now.month, vm.now.day);
    String when(DateTime d) {
      final days = d.difference(today).inDays;
      return days <= 0 ? 'aujourd\'hui' : (days == 1 ? 'demain' : 'dans $days j');
    }

    return _InfoCard(
      icon: Icons.eco,
      title: 'À consommer vite (anti-gaspi)',
      value: items.isEmpty
          ? 'Aucun produit ne périme bientôt'
          : '${items.length} produit${items.length > 1 ? 's' : ''} périme${items.length > 1 ? 'nt' : ''} bientôt',
      color: items.isEmpty ? null : Colors.orange.shade800,
      child: items.isEmpty
          ? null
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, runSpacing: 4, children: [
                for (final s in items.take(6)) Chip(label: Text('⏱ ${s.name} · ${when(s.expiryDate!)}')),
              ]),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: onChef,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Idée de recette avec le Chef IA'),
              ),
            ]),
    );
  }
}

class _GestionTile extends StatelessWidget {
  const _GestionTile({required this.icon, required this.title, required this.subtitle, this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          enabled: onTap != null,
          leading: Icon(icon, size: 32),
          title: Text(title, style: Theme.of(context).textTheme.titleMedium),
          subtitle: Text(subtitle),
          trailing: onTap == null ? null : const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
}
