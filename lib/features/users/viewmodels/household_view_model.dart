import 'package:flutter/foundation.dart';

import '../../recipes/integration/gateways.dart';
import '../logic/dietary_options.dart';
import '../models/household_member.dart';
import '../services/household_service.dart';

/// État du foyer et de ses membres pour l'interface utilisateur.
class HouseholdViewModel extends ChangeNotifier {
  HouseholdViewModel(this.service);

  final HouseholdService service;

  List<HouseholdMember> members = const [];
  HouseholdProfile profile = const HouseholdProfile(
    allergies: {},
    diets: {},
    dailyCaloriesPerPerson: HouseholdMember.defaultCalorieTarget,
    memberCount: 0,
  );
  bool loading = false;
  String? error;
  int revision = 0;
  int? _loadedUserId;

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  Future<void> loadIfNeeded() async {
    if (_loadedUserId == service.currentUserId) return;
    await load();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      final userId = service.currentUserId;
      members = await service.listMembers();
      profile = computeHouseholdProfile(members);
      _loadedUserId = userId;
    } catch (e) {
      error = 'Chargement du foyer impossible : $e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> saveMember({
    int? id,
    required String name,
    required List<String> allergies,
    required List<String> diets,
    required double calorieTarget,
    DateTime? createdAt,
    // Ajouté pour la Gestion 6 : profil santé facultatif.
    DateTime? birthDate,
    String? sex,
    double? weightKg,
    double? heightCm,
    double? activityLevel,
  }) =>
      _runAction(() async {
        if (id == null) {
          await service.addMember(
            name: name,
            allergies: allergies,
            diets: diets,
            calorieTarget: calorieTarget,
            birthDate: birthDate,
            sex: sex,
            weightKg: weightKg,
            heightCm: heightCm,
            activityLevel: activityLevel,
          );
        } else {
          await service.updateMember(
            HouseholdMember(
              id: id,
              userId: service.currentUserId,
              name: name,
              allergies: allergies,
              diets: diets,
              calorieTarget: calorieTarget,
              createdAt: createdAt,
              birthDate: birthDate,
              sex: sex,
              weightKg: weightKg,
              heightCm: heightCm,
              activityLevel: activityLevel,
            ),
          );
        }
      });

  Future<bool> deleteMember(int id) =>
      _runAction(() => service.deleteMember(id));

  Future<bool> _runAction(Future<void> Function() action) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await action();
      members = await service.listMembers();
      profile = computeHouseholdProfile(members);
      revision++;
      return true;
    } on HouseholdException catch (e) {
      error = e.message;
      return false;
    } catch (e) {
      error = 'Opération impossible : $e';
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void reset() {
    members = const [];
    profile = const HouseholdProfile(
      allergies: {},
      diets: {},
      dailyCaloriesPerPerson: HouseholdMember.defaultCalorieTarget,
      memberCount: 0,
    );
    _loadedUserId = null;
    error = null;
    notifyListeners();
  }
}
