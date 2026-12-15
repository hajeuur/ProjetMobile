import 'package:flutter/foundation.dart';

import '../models/activity_goal.dart';
import '../models/member.dart';
import '../repositories/activity_goal_repository.dart';
import '../repositories/activity_repository.dart';
import '../repositories/member_reader.dart';

/// Progression du jour d'un membre (calculée à partir des activités du jour).
class ProgressionDuJour {
  const ProgressionDuJour({this.pas = 0, this.etages = 0});
  final int pas;
  final int etages;
}

/// ViewModel de l'écran Objectifs.
class GoalViewModel extends ChangeNotifier {
  GoalViewModel({
    ActivityGoalRepository? goalRepository,
    ActivityRepository? activityRepository,
    MemberReader? memberReader,
  }) : _objectifsRepo = goalRepository ?? ActivityGoalRepository(),
       _activitesRepo = activityRepository ?? ActivityRepository(),
       _memberReader = memberReader ?? MemberReader();

  final ActivityGoalRepository _objectifsRepo;
  final ActivityRepository _activitesRepo;
  final MemberReader _memberReader;

  List<Member> _membres = [];
  final Map<int, ActivityGoal> _objectifs = {};
  final Map<int, ProgressionDuJour> _progressions = {};
  bool _isLoading = false;
  String? _errorMessage;

  List<Member> get membres => List.unmodifiable(_membres);
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Objectif du membre (valeurs par défaut s'il n'en a pas).
  ActivityGoal objectif(int memberId) =>
      _objectifs[memberId] ?? ActivityGoal(memberId: memberId);

  ProgressionDuJour progression(int memberId) =>
      _progressions[memberId] ?? const ProgressionDuJour();

  /// Charge les membres, leurs objectifs et leurs activités d'aujourd'hui.
  Future<void> charger() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _membres = await _memberReader.getMembers();
      _objectifs.clear();
      _progressions.clear();
      final aujourdhui = DateTime.now();
      for (final membre in _membres) {
        _objectifs[membre.id] = await _objectifsRepo.getOuDefaut(membre.id);
        final activites = await _activitesRepo.getForDay(membre.id, aujourdhui);
        _progressions[membre.id] = ProgressionDuJour(
          pas: activites.fold(0, (total, a) => total + a.pas),
          etages: activites.fold(0, (total, a) => total + a.etages),
        );
      }
    } catch (error) {
      _errorMessage = 'Impossible de charger les objectifs : $error';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Crée ou modifie l'objectif d'un membre.
  Future<bool> enregistrer({
    required int memberId,
    required int pasVises,
    required int etagesVises,
  }) async {
    try {
      await _objectifsRepo.enregistrer(
        ActivityGoal(
          memberId: memberId,
          pasVises: pasVises,
          etagesVises: etagesVises,
        ),
      );
      _objectifs[memberId] = await _objectifsRepo.getOuDefaut(memberId);
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = 'Impossible d’enregistrer l’objectif : $error';
      notifyListeners();
      return false;
    }
  }

  /// Revient aux valeurs par défaut (8 000 pas, 10 étages).
  Future<bool> reinitialiser(int memberId) async {
    try {
      await _objectifsRepo.supprimerPourMembre(memberId);
      _objectifs[memberId] = ActivityGoal(memberId: memberId);
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = 'Impossible de réinitialiser l’objectif : $error';
      notifyListeners();
      return false;
    }
  }
}
