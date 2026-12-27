import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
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

  // Ajouté pour la Gestion 6 : profil santé (facultatif).
  late final TextEditingController _weight;
  late final TextEditingController _height;
  DateTime? _birthDate;
  String? _sex;
  double? _activityLevel;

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
    // Ajouté pour la Gestion 6.
    _weight = TextEditingController(text: _formatNumber(m?.weightKg));
    _height = TextEditingController(text: _formatNumber(m?.heightCm));
    _birthDate = m?.birthDate;
    _sex = m?.sex;
    // Valeur inconnue de la liste (ancienne saisie) : on ne la propose pas.
    _activityLevel = HouseholdMember.isKnownActivityLevel(m?.activityLevel) ? m?.activityLevel : null;
  }

  /// Ajouté pour la Gestion 6 : « 60 » plutôt que « 60.0 ».
  static String _formatNumber(double? v) {
    if (v == null) return '';
    return v == v.roundToDouble() ? v.round().toString() : v.toString();
  }

  /// Ajouté pour la Gestion 6 : nombre facultatif (virgule acceptée).
  static double? _parseOptional(String text) {
    final t = text.trim().replaceAll(',', '.');
    return t.isEmpty ? null : double.tryParse(t);
  }

  /// Ajouté pour la Gestion 6 : contrôle d'un nombre facultatif.
  static String? Function(String?) _optionalRange(double min, double max, String unit) => (text) {
        if (text == null || text.trim().isEmpty) return null;
        final v = _parseOptional(text);
        if (v == null || v < min || v > max) return 'Entre ${min.round()} et ${max.round()} $unit';
        return null;
      };

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 25),
      firstDate: DateTime(now.year - 120),
      lastDate: now,
      helpText: 'Date de naissance',
    );
    if (picked != null) setState(() => _birthDate = picked);
  }

  @override
  void dispose() {
    _name.dispose();
    _calories.dispose();
    _customAllergy.dispose();
    _customDiet.dispose();
    _weight.dispose();
    _height.dispose();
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
      // Ajouté pour la Gestion 6.
      birthDate: _birthDate,
      sex: _sex,
      weightKg: _parseOptional(_weight.text),
      heightCm: _parseOptional(_height.text),
      activityLevel: _activityLevel,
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
              // ---- Ajouté pour la Gestion 6 (Activité et Santé) ----
              const SizedBox(height: 24),
              Text('Profil santé (facultatif)', style: textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Utilisé par « Activité et Santé » pour calculer les calories dépensées.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Date de naissance',
                  prefixIcon: const Icon(Icons.cake_outlined),
                  border: const OutlineInputBorder(),
                  suffixIcon: _birthDate == null
                      ? null
                      : IconButton(
                          tooltip: 'Effacer la date',
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() => _birthDate = null),
                        ),
                ),
                child: InkWell(
                  onTap: _pickBirthDate,
                  child: Text(
                    _birthDate == null ? 'Choisir une date' : DateFormat('d MMMM y', 'fr_FR').format(_birthDate!),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: _sex,
                decoration: const InputDecoration(
                  labelText: 'Sexe',
                  prefixIcon: Icon(Icons.wc),
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Non renseigné')),
                  for (final e in HouseholdMember.sexes.entries)
                    DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _sex = v),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _weight,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Poids',
                        suffixText: 'kg',
                        border: OutlineInputBorder(),
                      ),
                      validator: _optionalRange(2, 400, 'kg'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _height,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Taille',
                        suffixText: 'cm',
                        border: OutlineInputBorder(),
                      ),
                      validator: _optionalRange(40, 250, 'cm'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<double?>(
                initialValue: _activityLevel,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Niveau d\'activité',
                  prefixIcon: Icon(Icons.directions_run),
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<double?>(value: null, child: Text('Non renseigné')),
                  for (final (level, label) in HouseholdMember.activityLevels)
                    DropdownMenuItem<double?>(
                      value: level,
                      child: Text(label, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _activityLevel = v),
              ),
              // ---- fin de l'ajout Gestion 6 ----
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
