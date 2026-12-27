import '../../recipes/integration/gateways.dart';
import '../data/household_repository.dart';
import '../logic/auth_validators.dart';
import '../logic/dietary_options.dart';
import '../models/household_member.dart';
import 'user_session.dart';

/// Erreur métier du foyer destinée à l'affichage utilisateur.
class HouseholdException implements Exception {
  const HouseholdException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Service métier de gestion des membres du foyer.
class HouseholdService {
  HouseholdService({
    required this.repository,
    required this.userSession,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final HouseholdRepository repository;
  final UserSession userSession;
  final DateTime Function() _clock;

  int get currentUserId => userSession.currentUserId;

  Future<List<HouseholdMember>> listMembers() =>
      repository.listMembers(currentUserId);

  Future<HouseholdProfile> commonProfile() async {
    final members = await listMembers();
    return computeHouseholdProfile(members);
  }

  Future<HouseholdMember> addMember({
    required String name,
    List<String> allergies = const [],
    List<String> diets = const [],
    double calorieTarget = HouseholdMember.defaultCalorieTarget,
    // Ajouté pour la Gestion 6 : profil santé facultatif.
    DateTime? birthDate,
    String? sex,
    double? weightKg,
    double? heightCm,
    double? activityLevel,
  }) async {
    _validateMember(name: name, calorieTarget: calorieTarget);
    _validateHealth(birthDate: birthDate, sex: sex, weightKg: weightKg, heightCm: heightCm);
    final member = HouseholdMember(
      userId: currentUserId,
      name: name.trim(),
      allergies: sanitizeAllergies(allergies),
      diets: sanitizeDiets(diets),
      calorieTarget: calorieTarget,
      createdAt: _clock(),
      birthDate: birthDate,
      sex: sex,
      weightKg: weightKg,
      heightCm: heightCm,
      activityLevel: activityLevel,
    );
    final id = await repository.insertMember(member);
    return member.copyWith(id: id);
  }

  Future<HouseholdMember> updateMember(HouseholdMember member) async {
    if (member.id == null) {
      throw const HouseholdException('Membre introuvable.');
    }
    _validateMember(name: member.name, calorieTarget: member.calorieTarget);
    _validateHealth(
      birthDate: member.birthDate,
      sex: member.sex,
      weightKg: member.weightKg,
      heightCm: member.heightCm,
    );
    final updated = member.copyWith(
      name: member.name.trim(),
      allergies: sanitizeAllergies(member.allergies),
      diets: sanitizeDiets(member.diets),
    );
    await repository.updateMember(updated);
    return updated;
  }

  Future<void> deleteMember(int id) => repository.deleteMember(id);

  /// Ajouté pour la Gestion 6 : contrôle du profil santé (chaque valeur est
  /// facultative, mais si elle est donnée elle doit être plausible).
  void _validateHealth({
    DateTime? birthDate,
    String? sex,
    double? weightKg,
    double? heightCm,
  }) {
    if (birthDate != null && birthDate.isAfter(_clock())) {
      throw const HouseholdException('La date de naissance ne peut pas être dans le futur.');
    }
    if (sex != null && !HouseholdMember.sexes.containsKey(sex)) {
      throw const HouseholdException('Sexe invalide.');
    }
    if (weightKg != null && (weightKg.isNaN || weightKg < 2 || weightKg > 400)) {
      throw const HouseholdException('Poids invalide (2 à 400 kg).');
    }
    if (heightCm != null && (heightCm.isNaN || heightCm < 40 || heightCm > 250)) {
      throw const HouseholdException('Taille invalide (40 à 250 cm).');
    }
  }

  void _validateMember({
    required String name,
    required double calorieTarget,
  }) {
    final nameError = AuthValidators.name(name);
    if (nameError != null) throw HouseholdException(nameError);
    if (calorieTarget.isNaN || calorieTarget < 500 || calorieTarget > 10000) {
      throw const HouseholdException(
        'Objectif calorique invalide (500 à 10000 kcal).',
      );
    }
  }
}

/// Implémentation réelle de [HouseholdGateway] pour la gestion 3 (Recettes).
class LocalHouseholdGateway implements HouseholdGateway {
  LocalHouseholdGateway(this.householdService);

  final HouseholdService householdService;

  @override
  int get currentUserId => householdService.currentUserId;

  @override
  Future<HouseholdProfile> commonProfile() =>
      householdService.commonProfile();
}
