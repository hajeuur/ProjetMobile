import 'package:flutter/foundation.dart';

import '../models/activity.dart';
import '../models/activity_goal.dart';
import '../models/activity_type.dart';
import '../models/member.dart';
import '../repositories/member_reader.dart';
import '../services/daily_report_service.dart';
import '../services/energy_calculator.dart';
import '../services/preferences_activite.dart';
import '../services/statistiques.dart';
import '../services/statistiques_service.dart';

/// ViewModel de l'onglet « Aujourd'hui » (tableau de bord du jour).
class TableauDeBordViewModel extends ChangeNotifier {
  TableauDeBordViewModel({
    StatistiquesService? statistiques,
    MemberReader? memberReader,
    PreferencesActivite? preferences,
    DateTime Function()? horloge,
  }) : _statistiques = statistiques ?? StatistiquesService(),
       _memberReader = memberReader ?? MemberReader(),
       _prefs = preferences ?? PreferencesActivite(),
       _horloge = horloge ?? DateTime.now;

  final StatistiquesService _statistiques;
  final MemberReader _memberReader;
  final PreferencesActivite _prefs;

  /// Date et heure actuelles (remplaçable dans les tests).
  final DateTime Function() _horloge;

  List<Member> _membres = [];
  int? _membreId;
  bool _isLoading = false;
  String? _erreur;

  JourStat? _aujourdhui;
  List<int?> _pasTroisJours = [];
  List<Activity> _activitesDuJour = [];
  ActivityGoal? _objectif;
  double? _bmr;
  String? _profilIncomplet;

  // ----- Getters lus par l'écran -----

  List<Member> get membres => List.unmodifiable(_membres);
  int? get membreId => _membreId;
  Member? get membre => _membres.where((m) => m.id == _membreId).firstOrNull;
  bool get isLoading => _isLoading;
  String? get erreur => _erreur;

  int get pas => _aujourdhui?.pas ?? 0;
  int get etages => _aujourdhui?.etages ?? 0;
  int get objectifPas => _objectif?.pasVises ?? ActivityGoal.pasParDefaut;
  int get objectifEtages =>
      _objectif?.etagesVises ?? ActivityGoal.etagesParDefaut;

  /// Message si le profil ne permet pas de calculer le BMR.
  String? get profilIncomplet => _profilIncomplet;

  double get caloriesActivites =>
      _activitesDuJour.fold(0.0, (t, a) => t + a.calories);

  /// BMR + activités, ou null si le profil est incomplet.
  double? get depensees {
    final bmr = _bmr;
    return bmr == null ? null : bmr + caloriesActivites;
  }

  /// Calories consommées : seulement si un bilan du jour existe.
  double? get consommees => _aujourdhui?.consommees;

  /// Écart recalculé avec les dépensées À JOUR (consommées − dépensées).
  double? get ecart {
    final c = consommees;
    final d = depensees;
    return (c == null || d == null)
        ? null
        : calculerEcart(consommees: c, depensees: d);
  }

  Duration get tempsActifDuJour => tempsActif(_activitesDuJour);
  Intensite? get intensite => intensiteDominante(_activitesDuJour);

  /// Les recommandations du jour (mêmes règles que les bilans).
  List<String> get recommandations => calculerRecommandations(
    pasTroisDerniersJours: _pasTroisJours,
    ecart: ecart ?? 0, // consommées inconnues : pas de règle sur l'écart
    pasDuJour: pas,
    pasVises: objectifPas,
  );

  /// Les 3 dernières activités du jour (la plus récente en premier).
  List<Activity> get dernieresActivites {
    final triees = List.of(_activitesDuJour)
      ..sort((a, b) => b.debut.compareTo(a.debut));
    return triees.take(3).toList();
  }

  int get nombreActivitesDuJour => _activitesDuJour.length;

  // ----- Actions -----

  /// Charge les membres (premier chargement) puis le jour du membre choisi.
  Future<void> charger({bool afficherChargement = true}) async {
    _isLoading = afficherChargement;
    _erreur = null;
    if (afficherChargement) notifyListeners();
    try {
      _membres = await _memberReader.getMembers();
      _membreId = await _membreParDefaut();
      await _chargerJour();
    } catch (e) {
      _erreur = 'Impossible de charger le tableau de bord : $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> choisirMembre(int memberId) async {
    _membreId = memberId;
    await charger();
  }

  /// Membre déjà choisi, sinon celui qui porte le téléphone, sinon le
  /// premier du foyer.
  Future<int?> _membreParDefaut() async {
    bool existe(int? id) => _membres.any((m) => m.id == id);
    if (existe(_membreId)) return _membreId;
    try {
      final suivi = (await _prefs.lireMembreSuivi())?.id;
      if (existe(suivi)) return suivi;
    } catch (_) {}
    return _membres.firstOrNull?.id;
  }

  Future<void> _chargerJour() async {
    final membre = this.membre;
    if (membre == null) {
      _aujourdhui = null;
      _activitesDuJour = [];
      return;
    }
    final maintenant = _horloge();
    // 3 jours : avant-hier, hier, aujourd'hui (règle « 3 jours sous 4 000 »).
    final donnees = await _statistiques.charger(
      memberId: membre.id,
      dernierJour: maintenant,
      nombreDeJours: 3,
    );
    _aujourdhui = donnees.jours.last;
    _objectif = donnees.objectif;
    _activitesDuJour = donnees.activites
        .where((a) => jourSansHeureEgal(a.debut, maintenant))
        .toList();
    // Ordre de calculerRecommandations : aujourd'hui, hier, avant-hier.
    // Un jour sans données vaut null (il ne compte pas).
    _pasTroisJours = [
      _aujourdhui!.pas,
      for (final jour in donnees.jours.reversed.skip(1))
        jour.aDesDonnees ? jour.pas : null,
    ];
    try {
      _bmr = DailyReportService.bmrDuMembre(membre, maintenant);
      _profilIncomplet = null;
    } on ProfilIncompletException catch (e) {
      _bmr = null;
      _profilIncomplet = e.message;
    }
  }
}

/// true si les deux dates sont le même jour.
bool jourSansHeureEgal(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
