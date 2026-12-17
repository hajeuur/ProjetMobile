import '../../recipes/integration/gateways.dart';
import '../../recipes/logic/text_matching.dart';
import '../models/household_member.dart';

/// Option prédéfinie d'allergie ou de régime alimentaire.
class DietaryOption {
  const DietaryOption(this.key, this.label);

  /// Valeur attendue par `DietaryChecker`.
  final String key;

  /// Libellé affiché à l'utilisateur en français.
  final String label;
}

/// Allergies prédéfinies alignées sur `allergenKeywords` de `DietaryChecker`.
const List<DietaryOption> presetAllergies = [
  DietaryOption('arachide', 'Arachide'),
  DietaryOption('gluten', 'Gluten'),
  DietaryOption('lait', 'Lait'),
  DietaryOption('lactose', 'Lactose'),
  DietaryOption('oeuf', 'Œuf'),
  DietaryOption('poisson', 'Poisson'),
  DietaryOption('fruits a coque', 'Fruits à coque'),
  DietaryOption('noix', 'Noix'),
  DietaryOption('soja', 'Soja'),
  DietaryOption('crustace', 'Crustacés'),
  DietaryOption('sesame', 'Sésame'),
  DietaryOption('moutarde', 'Moutarde'),
  DietaryOption('celeri', 'Céleri'),
];

/// Régimes prédéfinis alignés sur `dietForbidden` de `DietaryChecker`.
const List<DietaryOption> presetDiets = [
  DietaryOption('halal', 'Halal'),
  DietaryOption('vegetarien', 'Végétarien'),
  DietaryOption('vegan', 'Végan'),
  DietaryOption('sans gluten', 'Sans gluten'),
  DietaryOption('sans lactose', 'Sans lactose'),
  DietaryOption('pescetarien', 'Pescétarien'),
];

final Map<String, String> _allergyLabels = {
  for (final o in presetAllergies) normalize(o.key): o.label,
};

final Map<String, String> _dietLabels = {
  for (final o in presetDiets) normalize(o.key): o.label,
};

final Map<String, String> _allergyCanonical = {
  for (final o in presetAllergies) normalize(o.key): o.key,
};

final Map<String, String> _dietCanonical = {
  for (final o in presetDiets) normalize(o.key): o.key,
};

/// Libellé lisible d'une allergie (prédéfinie ou personnalisée).
String allergyLabel(String value) => _allergyLabels[normalize(value)] ?? value.trim();

/// Libellé lisible d'un régime (prédéfini ou personnalisé).
String dietLabel(String value) => _dietLabels[normalize(value)] ?? value.trim();

/// Nettoie et dédoublonne une liste d'allergies en conservant les clés attendues par `DietaryChecker`.
List<String> sanitizeAllergies(Iterable<String> values) =>
    _sanitizeList(values, _allergyCanonical);

/// Nettoie et dédoublonne une liste de régimes en conservant les clés attendues par `DietaryChecker`.
List<String> sanitizeDiets(Iterable<String> values) =>
    _sanitizeList(values, _dietCanonical);

List<String> _sanitizeList(Iterable<String> values, Map<String, String> canonicalMap) {
  final seen = <String, String>{};
  for (final raw in values) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final norm = normalize(trimmed);
    if (norm.isEmpty) continue;
    seen.putIfAbsent(norm, () => canonicalMap[norm] ?? trimmed);
  }
  return seen.values.toList();
}

/// Calcule le profil commun du foyer :
/// - allergies = union de tous les membres ;
/// - régimes = intersection de tous les membres (vide si le foyer est vide) ;
/// - objectif calorique = moyenne des membres (2000 kcal par défaut si vide).
HouseholdProfile computeHouseholdProfile(List<HouseholdMember> members) {
  if (members.isEmpty) {
    return const HouseholdProfile(
      allergies: {},
      diets: {},
      dailyCaloriesPerPerson: HouseholdMember.defaultCalorieTarget,
      memberCount: 0,
    );
  }

  final allergies = <String>{};
  for (final member in members) {
    allergies.addAll(sanitizeAllergies(member.allergies));
  }

  Map<String, String> dietIntersection = {
    for (final d in sanitizeDiets(members.first.diets)) normalize(d): d,
  };
  for (var i = 1; i < members.length && dietIntersection.isNotEmpty; i++) {
    final memberDiets = {
      for (final d in sanitizeDiets(members[i].diets)) normalize(d),
    };
    dietIntersection.removeWhere((k, _) => !memberDiets.contains(k));
  }

  final totalCalories = members.fold<double>(0, (sum, m) => sum + m.calorieTarget);
  return HouseholdProfile(
    allergies: Set.unmodifiable(allergies),
    diets: Set.unmodifiable(dietIntersection.values.toSet()),
    dailyCaloriesPerPerson: totalCalories / members.length,
    memberCount: members.length,
  );
}
