import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../recipes/logic/text_matching.dart';
import '../logic/auth_validators.dart';
import '../logic/dietary_options.dart';
import '../models/household_member.dart';
import '../viewmodels/household_view_model.dart';
import 'auth_widgets.dart';

/// Formulaire d'ajout ou de modification d'un membre du foyer.
class HouseholdMemberFormScreen extends StatefulWidget {
  const HouseholdMemberFormScreen({super.key, this.member});

  final HouseholdMember? member;

  @override
  State<HouseholdMemberFormScreen> createState() =>
      _HouseholdMemberFormScreenState();
}

class _HouseholdMemberFormScreenState extends State<HouseholdMemberFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _calories;
  final _customAllergy = TextEditingController();
  final _customDiet = TextEditingController();

  late final List<String> _allergies;
  late final List<String> _diets;

  bool get _isEditing => widget.member != null;

  @override
  void initState() {
    super.initState();
    final m = widget.member;
    _name = TextEditingController(text: m?.name ?? '');
    _calories = TextEditingController(
      text: (m?.calorieTarget ?? HouseholdMember.defaultCalorieTarget)
          .round()
          .toString(),
    );
    _allergies = List<String>.from(m?.allergies ?? const []);
    _diets = List<String>.from(m?.diets ?? const []);
  }

  @override
  void dispose() {
    _name.dispose();
    _calories.dispose();
    _customAllergy.dispose();
    _customDiet.dispose();
    super.dispose();
  }

  bool _containsKey(List<String> list, String key) {
    final norm = normalize(key);
    return list.any((item) => normalize(item) == norm);
  }

  void _toggleOption(List<String> list, String key, bool selected) {
    final norm = normalize(key);
    setState(() {
      list.removeWhere((item) => normalize(item) == norm);
      if (selected) list.add(key);
    });
  }

  void _addCustomValue(TextEditingController controller, List<String> list) {
    final value = controller.text.trim();
    if (value.isEmpty) return;
    if (!_containsKey(list, value)) {
      setState(() => list.add(value));
    }
    controller.clear();
  }

  List<String> _customValues(
    List<String> selected,
    List<DietaryOption> presets,
  ) {
    final presetNorms = {for (final p in presets) normalize(p.key)};
    return [
      for (final item in selected)
        if (!presetNorms.contains(normalize(item))) item,
    ];
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final calories = AuthValidators.parseCalories(_calories.text) ??
        HouseholdMember.defaultCalorieTarget;

    final vm = context.read<HouseholdViewModel>();
    final ok = await vm.saveMember(
      id: widget.member?.id,
      name: _name.text,
      allergies: _allergies,
      diets: _diets,
      calorieTarget: calories,
      createdAt: widget.member?.createdAt,
    );
    if (ok && mounted) {
      showUserSnack(
        context,
        _isEditing ? 'Membre mis à jour.' : 'Membre ajouté au foyer.',
      );
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<HouseholdViewModel>();
    final textTheme = Theme.of(context).textTheme;
    final customAllergies = _customValues(_allergies, presetAllergies);
    final customDiets = _customValues(_diets, presetDiets);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Modifier le membre' : 'Ajouter un membre'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Nom du membre',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
                validator: AuthValidators.name,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _calories,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Objectif calorique (kcal/jour)',
                  prefixIcon: Icon(Icons.local_fire_department_outlined),
                  suffixText: 'kcal',
                  border: OutlineInputBorder(),
                ),
                validator: AuthValidators.calorieTarget,
              ),
              const SizedBox(height: 24),
              Text('Allergies', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final option in presetAllergies)
                    FilterChip(
                      label: Text(option.label),
                      selected: _containsKey(_allergies, option.key),
                      onSelected: (s) => _toggleOption(_allergies, option.key, s),
                    ),
                  for (final custom in customAllergies)
                    FilterChip(
                      label: Text(custom),
                      selected: true,
                      onSelected: (s) => _toggleOption(_allergies, custom, s),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customAllergy,
                      decoration: const InputDecoration(
                        labelText: 'Autre allergie (optionnel)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) =>
                          _addCustomValue(_customAllergy, _allergies),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () =>
                        _addCustomValue(_customAllergy, _allergies),
                    child: const Text('Ajouter'),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text('Régimes alimentaires', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final option in presetDiets)
                    FilterChip(
                      label: Text(option.label),
                      selected: _containsKey(_diets, option.key),
                      onSelected: (s) => _toggleOption(_diets, option.key, s),
                    ),
                  for (final custom in customDiets)
                    FilterChip(
                      label: Text(custom),
                      selected: true,
                      onSelected: (s) => _toggleOption(_diets, custom, s),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customDiet,
                      decoration: const InputDecoration(
                        labelText: 'Autre régime (optionnel)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _addCustomValue(_customDiet, _diets),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _addCustomValue(_customDiet, _diets),
                    child: const Text('Ajouter'),
                  ),
                ],
              ),
              if (vm.error != null) ...[
                const SizedBox(height: 16),
                AuthErrorBanner(message: vm.error!),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: vm.loading ? null : _save,
                child: Text(_isEditing ? 'Enregistrer' : 'Ajouter'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
