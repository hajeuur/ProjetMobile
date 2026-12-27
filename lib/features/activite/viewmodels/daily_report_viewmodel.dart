import 'package:flutter/foundation.dart';

import '../models/daily_report.dart';
import '../models/member.dart';
import '../repositories/daily_report_repository.dart';
import '../repositories/member_reader.dart';
import '../services/consumed_calories_source.dart';
import '../services/daily_report_service.dart';
import '../services/repas_calories_source.dart';

/// ViewModel des écrans Bilans (liste + détail).
class DailyReportViewModel extends ChangeNotifier {
  DailyReportViewModel({
    DailyReportRepository? reportRepository,
    MemberReader? memberReader,
    DailyReportService? service,
    this.repas,
  }) : _repo = reportRepository ?? DailyReportRepository(),
       _memberReader = memberReader ?? MemberReader(),
       _service = service ?? DailyReportService();

  final DailyReportRepository _repo;
  final MemberReader _memberReader;
  final DailyReportService _service;

  /// Calories des repas cuisinés (Gestion 3), ou null si non branchée.
  final RepasCuisinesCalories? repas;

  List<DailyReport> _bilans = [];
  List<Member> _membres = [];
  bool _isLoading = false;
  String? _errorMessage;
  bool _croissant = false; // par défaut : le plus récent en premier

  bool get isLoading => _isLoading;

  /// Vrai si la dernière erreur vient d'un profil incomplet (bouton
  /// « Compléter » vers la fiche du membre).
  bool get profilIncomplet => _profilIncomplet;
  bool _profilIncomplet = false;
  String? get errorMessage => _errorMessage;
  bool get croissant => _croissant;
  List<Member> get membres => List.unmodifiable(_membres);

  /// Les bilans triés par date (puis par prénom pour un même jour).
  List<DailyReport> get bilans {
    final tries = List.of(_bilans);
    tries.sort((a, b) {
      final comparaison = a.date.compareTo(b.date);
      if (comparaison != 0) return _croissant ? comparaison : -comparaison;
      return nomMembre(a.memberId).compareTo(nomMembre(b.memberId));
    });
    return tries;
  }

  Member? membre(int memberId) =>
      _membres.where((m) => m.id == memberId).firstOrNull;

  String nomMembre(int memberId) =>
      membre(memberId)?.prenom ?? 'Membre n°$memberId';

  /// Le bilan du membre pour ce jour, s'il existe déjà.
  DailyReport? bilanDu(int memberId, DateTime date) {
    final cle = cleDuJour(date);
    return _bilans
        .where((b) => b.memberId == memberId && cleDuJour(b.date) == cle)
        .firstOrNull;
  }

  /// BMR du membre (pour l'écran de détail), ou null si profil incomplet.
  double? bmr(int memberId, DateTime date) {
    final m = membre(memberId);
    if (m == null) return null;
    try {
      return DailyReportService.bmrDuMembre(m, date);
    } on ProfilIncompletException {
      return null;
    }
  }

  /// Calories par personne des repas cuisinés ce jour-là (Gestion 3), pour
  /// pré-remplir le dialogue. Null : pas de repas, on saisit à la main.
  Future<double?> caloriesDesRepas(int memberId, DateTime date) async =>
      repas?.caloriesDesRepas(memberId, date);

  void inverserTri() {
    _croissant = !_croissant;
    notifyListeners();
  }

  void effacerErreur() {
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> charger() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _membres = await _memberReader.getMembers();
      _bilans = await _repo.getAll(memberIds: _membres.map((m) => m.id));
    } catch (error) {
      _errorMessage = 'Impossible de charger les bilans : $error';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Génère (ou régénère) le bilan d'un membre pour [date].
  /// Renvoie le bilan, ou null en cas d'erreur (voir [errorMessage]).
  Future<DailyReport?> generer({
    required int memberId,
    required DateTime date,
    required double caloriesConsommees,
  }) async {
    _profilIncomplet = false;
    try {
      final bilan = await _service.genererBilan(
        memberId: memberId,
        date: date,
        // Valeur du dialogue : pré-remplie avec les repas cuisinés de la
        // Gestion 3 quand il y en a, sinon tapée à la main (secours).
        sourceCalories: SaisieManuelleCalories(caloriesConsommees),
      );
      _bilans = await _repo.getAll(memberIds: _membres.map((m) => m.id));
      notifyListeners();
      return bilan;
    } on ProfilIncompletException catch (erreur) {
      _errorMessage = erreur.message;
      _profilIncomplet = true;
    } catch (error) {
      _errorMessage = 'Impossible de générer le bilan : $error';
    }
    notifyListeners();
    return null;
  }

  Future<bool> supprimer(DailyReport bilan) async {
    final id = bilan.id;
    if (id == null) return false;
    // Retrait immédiat de la liste (nécessaire pour le widget Dismissible).
    _bilans.removeWhere((b) => b.id == id);
    notifyListeners();
    try {
      await _repo.delete(id);
      return true;
    } catch (error) {
      _bilans.add(bilan);
      _errorMessage = 'Impossible de supprimer le bilan : $error';
      notifyListeners();
      return false;
    }
  }
}
