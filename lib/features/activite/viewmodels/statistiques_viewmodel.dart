import 'package:flutter/foundation.dart';

import '../models/activity_goal.dart';
import '../models/member.dart';
import '../repositories/member_reader.dart';
import '../services/preferences_activite.dart';
import '../services/sensor_service.dart';
import '../services/statistiques.dart';
import '../services/statistiques_service.dart';

/// Pourquoi il n'y a pas d'étages à afficher.
enum EtatBarometre { inconnu, disponible, absent, desactive }

/// ViewModel de l'onglet « Statistiques ».
class StatistiquesViewModel extends ChangeNotifier {
  StatistiquesViewModel({
    StatistiquesService? statistiques,
    MemberReader? memberReader,
    PreferencesActivite? preferences,
    Future<bool> Function()? detecterBarometre,
    DateTime Function()? horloge,
  }) : _statistiques = statistiques ?? StatistiquesService(),
       _memberReader = memberReader ?? MemberReader(),
       _prefs = preferences ?? PreferencesActivite(),
       _detecterBarometre =
           detecterBarometre ?? SensorService.detecterBarometre,
       _horloge = horloge ?? DateTime.now;

  /// Les deux périodes proposées.
  static const List<int> periodes = [7, 30];

  final StatistiquesService _statistiques;
  final MemberReader _memberReader;
  final PreferencesActivite _prefs;
  final Future<bool> Function() _detecterBarometre;
  final DateTime Function() _horloge;

  List<Member> _membres = [];
  int? _membreId;
  int _periode = 7;
  MesureRepartition _mesure = MesureRepartition.temps;
  bool _isLoading = false;
  String? _erreur;
  DonneesPeriode? _donnees;
  EtatBarometre _barometre = EtatBarometre.inconnu;

  // ----- Getters -----

  List<Member> get membres => List.unmodifiable(_membres);
  int? get membreId => _membreId;
  int get periode => _periode;
  MesureRepartition get mesure => _mesure;
  bool get isLoading => _isLoading;
  String? get erreur => _erreur;
  EtatBarometre get barometre => _barometre;

  List<JourStat> get jours => _donnees?.jours ?? [];
  int get objectifPas =>
      _donnees?.objectif.pasVises ?? ActivityGoal.pasParDefaut;

  ResumeObjectif get resumeObjectif =>
      resumerObjectif([for (final j in jours) j.pas], objectifPas);

  List<PartCategorie> get repartition =>
      repartitionParCategorie(_donnees?.activites ?? [], _mesure);

  ChiffresCles get chiffresCles =>
      calculerChiffresCles(jours, _donnees?.activites ?? []);

  bool get aDesEtages => jours.any((j) => j.etages > 0);

  /// true si au moins un jour a un bilan énergétique.
  bool get aDesBilans => jours.any((j) => j.bilan != null);

  // ----- Actions -----

  Future<void> charger() async {
    _isLoading = true;
    _erreur = null;
    notifyListeners();
    try {
      _membres = await _memberReader.getMembers();
      _membreId = await _membreParDefaut();
      final id = _membreId;
      _donnees = id == null
          ? null
          : await _statistiques.charger(
              memberId: id,
              dernierJour: _horloge(),
              nombreDeJours: _periode,
            );
      if (!aDesEtages) await _verifierBarometre();
    } catch (e) {
      _erreur = 'Impossible de charger les statistiques : $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> choisirMembre(int memberId) async {
    _membreId = memberId;
    await charger();
  }

  Future<void> choisirPeriode(int jours) async {
    if (jours == _periode) return;
    _periode = jours;
    await charger();
  }

  void choisirMesure(MesureRepartition mesure) {
    _mesure = mesure;
    notifyListeners();
  }

  Future<int?> _membreParDefaut() async {
    bool existe(int? id) => _membres.any((m) => m.id == id);
    if (existe(_membreId)) return _membreId;
    try {
      final suivi = (await _prefs.lireMembreSuivi())?.id;
      if (existe(suivi)) return suivi;
    } catch (_) {}
    return _membres.firstOrNull?.id;
  }

  /// Explique l'absence d'étages : baromètre désactivé ou absent.
  /// La détection n'est faite qu'une fois (elle prend jusqu'à 3 s).
  Future<void> _verifierBarometre() async {
    try {
      if (!(await _prefs.lireReglages()).barometre) {
        _barometre = EtatBarometre.desactive;
        return;
      }
    } catch (_) {}
    if (_barometre == EtatBarometre.inconnu ||
        _barometre == EtatBarometre.desactive) {
      _barometre = await _detecterBarometre()
          ? EtatBarometre.disponible
          : EtatBarometre.absent;
    }
  }
}
