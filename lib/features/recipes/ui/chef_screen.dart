import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/meal_plan.dart';
import '../services/chef_ai.dart';
import '../services/chef_assistant.dart';
import '../viewmodels/chef_view_model.dart';
import '../viewmodels/cooking_view_model.dart' show formatDuration;
import 'recipe_edit_screen.dart';
import 'widgets.dart';

/// « Chef IA » : une IA locale (Ollama) invente une recette avec les produits
/// qui vont bientôt périmer ; l'application la vérifie puis l'utilisateur la
/// corrige et l'enregistre dans le formulaire habituel.
class ChefScreen extends StatelessWidget {
  const ChefScreen({super.key});

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
        create: (c) => ChefViewModel(c.read<ChefAssistant>(), clock: () => c.read<ChefAssistant>().service.now)..load(),
        child: const _ChefView(),
      );
}

class _ChefView extends StatelessWidget {
  const _ChefView();

  Future<void> _openInForm(BuildContext context, ChefSuggestion s) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => RecipeEditScreen(recipe: s.recipe)),
    );
    if (saved == true && context.mounted) {
      showSnack(context, '« ${s.recipe.title} » ajoutée à vos recettes.');
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ChefViewModel>();
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('✨ Chef IA'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Réglages du Chef IA',
            onPressed: () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              builder: (_) => ChangeNotifierProvider.value(value: vm, child: const ChefSettingsSheet()),
            ),
          ),
        ],
      ),
      body: vm.loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Le Chef IA invente une recette avec les produits qui vont bientôt périmer. '
                    'Il tourne en local sur le PC (Ollama) : rien ne part sur internet. '
                    'Sa proposition est vérifiée par l\'application (allergies, régime, calories) '
                    'et vous la validez avant de l\'enregistrer.',
                    style: TextStyle(color: theme.colorScheme.onPrimaryContainer),
                  ),
                ),
              ),
              if (vm.settings?.enabled == false)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Le Chef IA est désactivé (⚙ en haut à droite).', style: TextStyle(color: theme.colorScheme.error)),
                ),
              const SizedBox(height: 16),
              Text('Produits à utiliser', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('⏱ = périme dans 3 jours ou moins (cochés par défaut)', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              if (vm.products.isEmpty)
                const Text('Stock vide : le Chef proposera une recette avec des produits courants.')
              else
                Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final p in vm.products)
                    FilterChip(
                      label: Text(vm.isExpiring(p) ? '⏱ ${p.name}' : p.name),
                      selected: vm.selected.contains(p.name),
                      onSelected: vm.generating ? null : (_) => vm.toggle(p),
                    ),
                ]),
              const SizedBox(height: 16),
              Text('Repas', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<MealType>(
                segments: [for (final m in MealType.values) ButtonSegment(value: m, label: Text(m.label))],
                selected: {vm.meal},
                onSelectionChanged: vm.generating ? null : (s) => vm.setMeal(s.first),
              ),
              const SizedBox(height: 12),
              Row(children: [
                const Text('Portions'),
                const Spacer(),
                Stepper1(value: vm.servings, onChanged: vm.generating ? (_) {} : vm.setServings),
              ]),
              const SizedBox(height: 8),
              TextField(
                enabled: !vm.generating,
                decoration: const InputDecoration(
                  labelText: 'Une envie ? (facultatif)',
                  hintText: 'rapide, une soupe, sans four…',
                  border: OutlineInputBorder(),
                ),
                onChanged: vm.setWish,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: vm.generating ? null : vm.generate,
                icon: const Icon(Icons.auto_awesome),
                label: Text(vm.suggestion == null ? 'Proposer une recette' : 'Autre proposition'),
              ),
              if (vm.generating) _Progress(vm: vm),
              if (vm.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Card(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(vm.error!, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                    ),
                  ),
                ),
              if (vm.suggestion != null) ...[
                const SizedBox(height: 16),
                _SuggestionCard(suggestion: vm.suggestion!, onOpen: () => _openInForm(context, vm.suggestion!)),
              ],
            ]),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.vm});
  final ChefViewModel vm;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(children: [
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          Text(
            vm.chars == 0
                ? 'Le Chef réfléchit… ${formatDuration(vm.elapsed)}'
                : 'Le Chef écrit la recette… ${formatDuration(vm.elapsed)} · ${vm.chars} caractères',
          ),
          if (vm.attempt > 1)
            const Text('1ʳᵉ proposition refusée (interdit du foyer) : nouvelle demande.', textAlign: TextAlign.center),
          if (vm.elapsed.inSeconds > 20)
            Text(
              'La 1ʳᵉ demande est plus longue (chargement du modèle). Un modèle plus léger, '
              'comme qwen2.5:3b, est plus rapide.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ]),
      );
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({required this.suggestion, required this.onOpen});
  final ChefSuggestion suggestion;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final s = suggestion;
    final r = s.recipe;
    final theme = Theme.of(context);
    final ok = s.verdict.allowed;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (r.photo != null) ...[
            SizedBox(width: double.infinity, height: 190, child: RecipeImage(r.photo, height: 190)),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text(
                'Photo d\'illustration : plat ressemblant sur TheMealDB (« ${s.photoOf} »). '
                'Vous pourrez la remplacer par la vôtre.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(r.title, style: theme.textTheme.titleLarge)),
            GaspiBadge(s.gaspi.score, expiring: s.gaspi.expiringSoon),
          ]),
          const SizedBox(height: 4),
          Text('${recipeSubtitle(r)} · ${r.baseServings} portions'),
          if (s.caloriesEstimated && s.aiCalories != null && (s.aiCalories! - r.caloriesPerServing!).abs() >= 1)
            Text(
              'Calories recalculées par l\'application (l\'IA annonçait ${s.aiCalories!.round()} kcal).',
              style: theme.textTheme.bodySmall,
            ),
          const SizedBox(height: 8),
          // Contrôle par les règles de l'application.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (ok ? Colors.green : theme.colorScheme.error).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(children: [
              Icon(ok ? Icons.verified : Icons.block, color: ok ? Colors.green.shade700 : theme.colorScheme.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(ok
                    ? 'Vérifiée : compatible avec les allergies et le régime du foyer'
                        '${s.attempts > 1 ? ' (après une 2ᵉ demande)' : ''}.'
                    : 'Refusée par l\'application : ${s.verdict.reasons.join(' · ')}'),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Text('Ingrédients', style: theme.textTheme.titleMedium),
          for (final i in r.ingredients) Text('• ${i.display}'),
          const SizedBox(height: 8),
          Text('Étapes', style: theme.textTheme.titleMedium),
          for (final st in r.steps)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('${st.number}. ${st.text}${st.durationMin != null ? ' (${st.durationMin} min)' : ''}'),
            ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: ok ? onOpen : null,
            icon: const Icon(Icons.edit_note),
            label: const Text('Vérifier et enregistrer dans le formulaire'),
          ),
        ]),
      ),
    );
  }
}

/// Réglages du Chef IA : activation, adresse d'Ollama, modèle, test.
class ChefSettingsSheet extends StatefulWidget {
  const ChefSettingsSheet({super.key});

  @override
  State<ChefSettingsSheet> createState() => _ChefSettingsSheetState();
}

class _ChefSettingsSheetState extends State<ChefSettingsSheet> {
  late final TextEditingController _url;
  late final TextEditingController _model;

  @override
  void initState() {
    super.initState();
    final s = context.read<ChefViewModel>().settings ?? ChefAiSettings();
    _url = TextEditingController(text: s.baseUrl);
    _model = TextEditingController(text: s.model);
  }

  @override
  void dispose() {
    _url.dispose();
    _model.dispose();
    super.dispose();
  }

  Future<void> _save(ChefViewModel vm, {bool? enabled}) => vm.saveSettings((vm.settings ?? ChefAiSettings()).copyWith(
        enabled: enabled,
        baseUrl: _url.text.trim().isEmpty ? ChefAiSettings.defaultBaseUrl : _url.text.trim(),
        model: _model.text.trim().isEmpty ? ChefAiSettings.defaultModel : _model.text.trim(),
      ));

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ChefViewModel>();
    final s = vm.settings ?? ChefAiSettings();
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Réglages du Chef IA', style: theme.textTheme.titleLarge),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Chef IA activé'),
              subtitle: const Text('Recettes proposées et questions « Chef, … » en mode cuisine'),
              value: s.enabled,
              onChanged: (v) => _save(vm, enabled: v),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(labelText: 'Adresse d\'Ollama', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final (label, url) in const [
                ('Émulateur', 'http://10.0.2.2:11434'),
                ('Téléphone par câble USB', 'http://localhost:11434'),
              ])
                ActionChip(
                  avatar: Icon(url.contains('10.0.2.2') ? Icons.phone_android : Icons.usb, size: 18),
                  label: Text(label),
                  onPressed: () async {
                    _url.text = url;
                    await _save(vm);
                    await vm.testConnection();
                  },
                ),
            ]),
            const SizedBox(height: 4),
            Text(
              'Câble USB : lancer d\'abord sur le PC « adb reverse tcp:11434 tcp:11434 ». '
              'Wi-Fi : http://<IP du PC>:11434 (voir la doc, section 13).',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _model,
              decoration: const InputDecoration(labelText: 'Modèle', hintText: 'qwen2.5', border: OutlineInputBorder()),
            ),
            if (vm.models != null && vm.models!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final m in vm.models!)
                  ActionChip(
                    label: Text(m),
                    onPressed: () {
                      _model.text = m.endsWith(':latest') ? m.substring(0, m.length - 7) : m;
                      _save(vm).then((_) => vm.testConnection());
                    },
                  ),
              ]),
            ],
            const SizedBox(height: 12),
            Row(children: [
              FilledButton.icon(
                onPressed: vm.testing
                    ? null
                    : () async {
                        await _save(vm);
                        await vm.testConnection();
                      },
                icon: vm.testing
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.wifi_tethering),
                label: const Text('Enregistrer et tester'),
              ),
            ]),
            if (vm.connectionMessage != null)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(vm.connectionMessage!)),
          ]),
        ),
      ),
    );
  }
}

