import 'package:flutter/foundation.dart';

import '../models/daily_report.dart';
import '../models/member.dart';
import '../repositories/daily_report_repository.dart';
import '../repositories/member_reader.dart';
import '../services/consumed_calories_source.dart';
import '../services/daily_report_service.dart';

/// ViewModel des écrans Bilans (liste + détail).
class DailyReportViewModel extends ChangeNotifier {
  DailyReportViewModel({
    DailyReportRepository? reportRepository,
    MemberReader? memberReader,
    DailyReportService? service,
  }) : _repo = reportRepository ?? DailyReportRepository(),
       _memberReader = memberReader ?? MemberReader(),
       _service = service ?? DailyReportService();

  final DailyReportRepository _repo;
  final MemberReader _memberReader;
  final DailyReportService _service;

  List<DailyReport> _bilans = [];
  List<Member> _membres = [];
  bool _isLoading = false;
  String? _errorMessage;
  bool _croissant = false; // par défaut : le plus récent en premier

  bool get isLoading => _isLoading;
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
      _bilans = await _repo.getAll();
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
    try {
      final bilan = await _service.genererBilan(
        memberId: memberId,
        date: date,
        // Saisie manuelle pour l'instant (la Gestion 3 la remplacera).
        sourceCalories: SaisieManuelleCalories(caloriesConsommees),
      );
      _bilans = await _repo.getAll();
      notifyListeners();
      return bilan;
    } on ProfilIncompletException catch (erreur) {
      _errorMessage = erreur.message;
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
