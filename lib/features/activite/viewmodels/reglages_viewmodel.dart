import 'package:flutter/foundation.dart';

import '../models/member.dart';
import '../repositories/member_reader.dart';
import '../services/donnees_demo.dart';
import '../services/preferences_activite.dart';
import '../services/suivi_arriere_plan.dart';

/// ViewModel des Réglages de la Gestion 6 : suivi en arrière-plan,
/// capteurs, notifications, membre qui porte le téléphone.
///
/// Partagé par toute l'application (provider) : la séance en direct et le
/// diagnostic lisent [reglages] pour savoir quels capteurs écouter.
class ReglagesViewModel extends ChangeNotifier {
  ReglagesViewModel({
    PreferencesActivite? preferences,
    MemberReader? memberReader,
    this.demarrerSuivi = SuiviArrierePlan.demarrer,
    this.arreterSuivi = SuiviArrierePlan.arreter,
    this.prevenirService = SuiviArrierePlan.prevenirReglagesModifies,
    this.demo,
  }) : _prefs = preferences ?? PreferencesActivite(),
       _memberReader = memberReader ?? MemberReader();

  final PreferencesActivite _prefs;

  // Données de démonstration (créées seulement si on s'en sert).
  /// Données de démo injectées (tests) ; sinon créées au premier usage.
  final DonneesDemo? demo;
  late final DonneesDemo _donneesDemo = demo ?? DonneesDemo();
  bool _demoEnCours = false;
  bool get demoEnCours => _demoEnCours;
  final MemberReader _memberReader;

  // Actions sur le service (remplaçables dans les tests).
  final Future<bool> Function() demarrerSuivi;
  final Future<void> Function() arreterSuivi;
  final void Function() prevenirService;

  ReglagesActivite _reglages = const ReglagesActivite();
  List<Member> _membres = [];
  int? _membreSuiviId;
  bool _charge = false;
  String? _erreur;

  ReglagesActivite get reglages => _reglages;
  List<Member> get membres => List.unmodifiable(_membres);
  int? get membreSuiviId => _membreSuiviId;
  bool get charge => _charge;
  String? get erreur => _erreur;

  Member? get membreSuivi =>
      _membres.where((m) => m.id == _membreSuiviId).firstOrNull;

  /// Charge les réglages et les membres. Recopie le profil du membre suivi
  /// (poids, taille) pour le service, et relance le suivi s'il est activé.
  Future<void> charger() async {
    try {
      _reglages = await _prefs.lireReglages();
      _membres = await _memberReader.getMembers();
      final suivi = await _prefs.lireMembreSuivi();
      // Par défaut : le premier membre porte le téléphone.
      final id = _membres.any((m) => m.id == suivi?.id)
          ? suivi!.id
          : _membres.firstOrNull?.id;
      if (id != null) {
        await _choisir(id);
      } else {
        // Changement de compte : le membre suivi appartenait à un autre
        // utilisateur, on l'oublie.
        _membreSuiviId = null;
        if (suivi != null) await _prefs.oublierMembreSuivi();
      }
      _erreur = null;
      if (_reglages.suiviArrierePlan) await demarrerSuivi();
    } catch (e) {
      _erreur = 'Impossible de charger les réglages : $e';
    } finally {
      _charge = true;
      notifyListeners();
    }
  }

  /// Relance le suivi s'il est activé mais arrêté (application réinstallée,
  /// « Forcer l'arrêt »…). Appelé quand l'application revient au premier
  /// plan. Ne fait rien si le service tourne déjà.
  Future<void> verifierSuivi() async {
    try {
      final reglages = await _prefs.lireReglages();
      if (reglages.suiviArrierePlan) await demarrerSuivi();
    } catch (_) {}
  }

  Future<void> _choisir(int memberId) async {
    final membre = _membres.firstWhere((m) => m.id == memberId);
    _membreSuiviId = memberId;
    await _prefs.enregistrerMembreSuivi(
      MembreSuivi(
        id: membre.id,
        poidsKg: membre.poids,
        tailleCm: membre.taille,
      ),
    );
  }

  /// Change le membre qui porte le téléphone.
  Future<void> choisirMembreSuivi(int memberId) async {
    await _choisir(memberId);
    notifyListeners();
  }

  /// Enregistre de nouveaux réglages et prévient le service.
  Future<void> modifier(ReglagesActivite nouveaux) async {
    _reglages = nouveaux;
    notifyListeners();
    await _prefs.enregistrerReglages(nouveaux);
    prevenirService();
  }

  /// Active ou coupe le suivi en arrière-plan. Les permissions sont
  /// demandées AVANT par l'écran (avec une explication).
  Future<bool> activerSuivi(bool actif) async {
    await modifier(_reglages.copyWith(suiviArrierePlan: actif));
    if (!actif) {
      await arreterSuivi();
      return true;
    }
    final ok = await demarrerSuivi();
    if (!ok) {
      _erreur = 'Le suivi n’a pas pu démarrer.';
      notifyListeners();
    }
    return ok;
  }

  // ---------------------------------------------------------------------------
  // Données de démonstration (soutenance)
  // ---------------------------------------------------------------------------

  /// Génère 30 jours de démo marqués « [démo] ». null en cas d'erreur.
  Future<ResultatDemo?> genererDemo() => _surDemo(() => _donneesDemo.generer());

  /// Supprime UNIQUEMENT les données marquées « [démo] ».
  Future<ResultatDemo?> supprimerDemo() =>
      _surDemo(() => _donneesDemo.supprimer());

  Future<ResultatDemo?> _surDemo(Future<ResultatDemo> Function() action) async {
    _demoEnCours = true;
    _erreur = null;
    notifyListeners();
    try {
      return await action();
    } catch (e) {
      _erreur = 'Données de démo : $e';
      return null;
    } finally {
      _demoEnCours = false;
      notifyListeners();
    }
  }
}
