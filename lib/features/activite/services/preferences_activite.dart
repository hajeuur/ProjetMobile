import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'compteur_pas_journalier.dart';
import 'regles_notifications.dart';

// =============================================================================
// Préférences de la Gestion 6 (shared_preferences, PAS dans SQLite).
//
// On utilise SharedPreferencesAsync (sans cache en mémoire) : l'application
// ET le service en arrière-plan (un autre « isolate ») lisent et écrivent
// les mêmes valeurs, il faut donc toujours relire la valeur à jour.
//
// Toutes les clés commencent par « g6_ » pour ne pas gêner les autres
// gestions.
// =============================================================================

/// Réglages modifiables dans l'écran Réglages.
class ReglagesActivite {
  const ReglagesActivite({
    this.suiviArrierePlan = false,
    this.podometre = true,
    this.accelerometre = true,
    this.barometre = true,
    this.notifObjectif = true,
    this.notifRappelSoir = true,
    this.notifBougez = true,
    this.minutesRappelSoir = ReglesNotifications.minutesRappelParDefaut,
  });

  /// Service en arrière-plan (désactivé tant que l'utilisateur ne l'a pas
  /// activé lui-même : il faut d'abord expliquer les permissions).
  final bool suiviArrierePlan;

  // Un capteur désactivé n'est plus écouté NULLE PART (séance, diagnostic,
  // arrière-plan).
  final bool podometre;
  final bool accelerometre;
  final bool barometre;

  final bool notifObjectif;
  final bool notifRappelSoir;
  final bool notifBougez;

  /// Heure du rappel du soir, en minutes depuis minuit (20 h = 1200).
  final int minutesRappelSoir;

  ReglagesActivite copyWith({
    bool? suiviArrierePlan,
    bool? podometre,
    bool? accelerometre,
    bool? barometre,
    bool? notifObjectif,
    bool? notifRappelSoir,
    bool? notifBougez,
    int? minutesRappelSoir,
  }) => ReglagesActivite(
    suiviArrierePlan: suiviArrierePlan ?? this.suiviArrierePlan,
    podometre: podometre ?? this.podometre,
    accelerometre: accelerometre ?? this.accelerometre,
    barometre: barometre ?? this.barometre,
    notifObjectif: notifObjectif ?? this.notifObjectif,
    notifRappelSoir: notifRappelSoir ?? this.notifRappelSoir,
    notifBougez: notifBougez ?? this.notifBougez,
    minutesRappelSoir: minutesRappelSoir ?? this.minutesRappelSoir,
  );
}

/// Profil du membre qui porte le téléphone, recopié ici par l'application :
/// le service en arrière-plan n'a ainsi pas besoin de lire la table
/// household_members (Gestion 1).
class MembreSuivi {
  const MembreSuivi({required this.id, this.poidsKg, this.tailleCm});
  final int id;
  final double? poidsKg;
  final double? tailleCm;
}

/// Source des pas « passifs » (podomètre toute la journée) pour les
/// Objectifs et les Bilans.
abstract class PasPassifsSource {
  /// Pas passifs d'un membre pour un jour, ou null si inconnus (membre qui
  /// ne porte pas le téléphone, jour sans suivi…).
  Future<int?> pasPassifs(int memberId, DateTime jour);
}

class PreferencesActivite implements PasPassifsSource {
  PreferencesActivite({SharedPreferencesAsync? prefs})
    : _prefsInjectees = prefs;

  final SharedPreferencesAsync? _prefsInjectees;
  SharedPreferencesAsync? _prefsCreees;

  /// Créées à la première utilisation (et non dans le constructeur) : sans
  /// plateforme (tests), l'erreur reste dans les méthodes async, qui la
  /// gèrent.
  SharedPreferencesAsync get _prefs =>
      _prefsInjectees ?? (_prefsCreees ??= SharedPreferencesAsync());

  /// Nombre de jours gardés dans l'historique des pas passifs.
  static const int joursHistorique = 31;

  /// Au-delà, un indicateur « séance en cours » est considéré comme oublié
  /// (application arrêtée brutalement pendant une séance).
  static const Duration dureeMaxSeance = Duration(hours: 6);

  // ----- Clés -----
  static const _suivi = 'g6_suivi_arriere_plan';
  static const _podometre = 'g6_capteur_podometre';
  static const _accelerometre = 'g6_capteur_accelerometre';
  static const _barometre = 'g6_capteur_barometre';
  static const _notifObjectif = 'g6_notif_objectif';
  static const _notifRappelSoir = 'g6_notif_rappel_soir';
  static const _notifBougez = 'g6_notif_bougez';
  static const _minutesRappel = 'g6_minutes_rappel_soir';
  static const _membreId = 'g6_membre_suivi_id';
  static const _membrePoids = 'g6_membre_suivi_poids';
  static const _membreTaille = 'g6_membre_suivi_taille';
  static const _compteur = 'g6_compteur_pas';
  static const _historique = 'g6_pas_passifs';
  static const _dernierMouvement = 'g6_dernier_mouvement';
  // Format « 2026-12-17|100,2750 » : jour + objectifs déjà notifiés.
  static const _objectifsNotifies = 'g6_objectifs_notifies';
  static const _rappelEnvoye = 'g6_rappel_soir_envoye_jour';
  static const _dernierBougez = 'g6_dernier_bougez';
  static const _seance = 'g6_seance_en_cours_depuis';

  // ---------------------------------------------------------------------------
  // Réglages
  // ---------------------------------------------------------------------------

  Future<ReglagesActivite> lireReglages() async {
    const defaut = ReglagesActivite();
    Future<bool> b(String cle, bool valeur) async =>
        await _prefs.getBool(cle) ?? valeur;
    return ReglagesActivite(
      suiviArrierePlan: await b(_suivi, defaut.suiviArrierePlan),
      podometre: await b(_podometre, defaut.podometre),
      accelerometre: await b(_accelerometre, defaut.accelerometre),
      barometre: await b(_barometre, defaut.barometre),
      notifObjectif: await b(_notifObjectif, defaut.notifObjectif),
      notifRappelSoir: await b(_notifRappelSoir, defaut.notifRappelSoir),
      notifBougez: await b(_notifBougez, defaut.notifBougez),
      minutesRappelSoir:
          await _prefs.getInt(_minutesRappel) ?? defaut.minutesRappelSoir,
    );
  }

  Future<void> enregistrerReglages(ReglagesActivite r) async {
    await _prefs.setBool(_suivi, r.suiviArrierePlan);
    await _prefs.setBool(_podometre, r.podometre);
    await _prefs.setBool(_accelerometre, r.accelerometre);
    await _prefs.setBool(_barometre, r.barometre);
    await _prefs.setBool(_notifObjectif, r.notifObjectif);
    await _prefs.setBool(_notifRappelSoir, r.notifRappelSoir);
    await _prefs.setBool(_notifBougez, r.notifBougez);
    await _prefs.setInt(_minutesRappel, r.minutesRappelSoir);
  }

  // ---------------------------------------------------------------------------
  // Membre qui porte le téléphone
  // ---------------------------------------------------------------------------

  Future<MembreSuivi?> lireMembreSuivi() async {
    final id = await _prefs.getInt(_membreId);
    if (id == null) return null;
    return MembreSuivi(
      id: id,
      poidsKg: await _prefs.getDouble(_membrePoids),
      tailleCm: await _prefs.getDouble(_membreTaille),
    );
  }

  /// Plus aucun membre suivi (le compte connecté n'a pas de membre) : le
  /// service n'enregistre alors plus d'activité pour un autre compte.
  Future<void> oublierMembreSuivi() async {
    await _prefs.remove(_membreId);
    await _prefs.remove(_membrePoids);
    await _prefs.remove(_membreTaille);
  }

  Future<void> enregistrerMembreSuivi(MembreSuivi membre) async {
    await _prefs.setInt(_membreId, membre.id);
    final poids = membre.poidsKg;
    final taille = membre.tailleCm;
    poids == null
        ? await _prefs.remove(_membrePoids)
        : await _prefs.setDouble(_membrePoids, poids);
    taille == null
        ? await _prefs.remove(_membreTaille)
        : await _prefs.setDouble(_membreTaille, taille);
  }

  // ---------------------------------------------------------------------------
  // Compteur de pas et historique des pas passifs
  // ---------------------------------------------------------------------------

  Future<CompteurPasJournalier> lireCompteur() async {
    final texte = await _prefs.getString(_compteur);
    if (texte == null) return CompteurPasJournalier();
    try {
      return CompteurPasJournalier.fromMap(
        (jsonDecode(texte) as Map).cast<String, Object?>(),
      );
    } catch (_) {
      return CompteurPasJournalier(); // valeur abîmée : on repart de zéro
    }
  }

  Future<void> enregistrerCompteur(CompteurPasJournalier compteur) =>
      _prefs.setString(_compteur, jsonEncode(compteur.toMap()));

  static String _cleJour(DateTime d) =>
      jourSansHeure(d).toIso8601String().substring(0, 10); // 2026-12-16

  Future<Map<String, int>> _lireHistorique() async {
    final texte = await _prefs.getString(_historique);
    if (texte == null) return {};
    try {
      return (jsonDecode(texte) as Map).map(
        (cle, valeur) => MapEntry(cle as String, (valeur as num).toInt()),
      );
    } catch (_) {
      return {};
    }
  }

  /// Enregistre les pas passifs d'un jour (garde les 31 derniers jours).
  Future<void> enregistrerPasPassifs(DateTime jour, int pas) async {
    final historique = await _lireHistorique();
    historique[_cleJour(jour)] = pas;
    final cles = historique.keys.toList()..sort();
    while (cles.length > joursHistorique) {
      historique.remove(cles.removeAt(0));
    }
    await _prefs.setString(_historique, jsonEncode(historique));
  }

  /// Pas passifs d'un jour, seulement pour le membre qui porte le
  /// téléphone. Ne lève jamais d'erreur (null en cas de problème).
  @override
  Future<int?> pasPassifs(int memberId, DateTime jour) async {
    try {
      if (await _prefs.getInt(_membreId) != memberId) return null;
      return (await _lireHistorique())[_cleJour(jour)];
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // État des notifications
  // ---------------------------------------------------------------------------

  Future<DateTime?> _lireDate(String cle) async {
    final texte = await _prefs.getString(cle);
    return texte == null ? null : DateTime.tryParse(texte);
  }

  Future<void> _ecrireDate(String cle, DateTime d) =>
      _prefs.setString(cle, d.toIso8601String());

  Future<DateTime?> lireDernierMouvement() => _lireDate(_dernierMouvement);
  Future<void> enregistrerDernierMouvement(DateTime d) =>
      _ecrireDate(_dernierMouvement, d);

  Future<DateTime?> lireDernierBougez() => _lireDate(_dernierBougez);
  Future<void> enregistrerDernierBougez(DateTime d) =>
      _ecrireDate(_dernierBougez, d);

  /// Objectifs (en pas) déjà notifiés ce jour-là (vide un autre jour).
  Future<Set<int>> objectifsNotifies(DateTime jour) async {
    final texte = await _prefs.getString(_objectifsNotifies);
    if (texte == null) return {};
    final morceaux = texte.split('|');
    if (morceaux.length != 2 || morceaux[0] != _cleJour(jour)) return {};
    return morceaux[1].split(',').map(int.tryParse).whereType<int>().toSet();
  }

  Future<void> marquerObjectifNotifie(DateTime jour, int objectif) async {
    final deja = await objectifsNotifies(jour);
    await _prefs.setString(
      _objectifsNotifies,
      '${_cleJour(jour)}|${{...deja, objectif}.join(',')}',
    );
  }

  Future<bool> rappelSoirEnvoye(DateTime jour) async =>
      await _prefs.getString(_rappelEnvoye) == _cleJour(jour);
  Future<void> marquerRappelSoirEnvoye(DateTime jour) =>
      _prefs.setString(_rappelEnvoye, _cleJour(jour));

  /// Tout l'état des notifications pour aujourd'hui.
  Future<EtatNotifications> lireEtatNotifications(DateTime jour) async =>
      EtatNotifications(
        objectifsNotifies: await objectifsNotifies(jour),
        rappelSoirEnvoye: await rappelSoirEnvoye(jour),
        dernierMouvement: await lireDernierMouvement(),
        dernierBougez: await lireDernierBougez(),
      );

  // ---------------------------------------------------------------------------
  // Séance en direct (pas de détection automatique pendant une séance)
  // ---------------------------------------------------------------------------

  Future<void> signalerSeance({required bool enCours, DateTime? instant}) =>
      enCours
      ? _ecrireDate(_seance, instant ?? DateTime.now())
      : _prefs.remove(_seance);

  /// true si une séance en direct est en cours (indicateur de moins de 6 h).
  Future<bool> seanceEnCours(DateTime maintenant) async {
    final depuis = await _lireDate(_seance);
    return depuis != null && maintenant.difference(depuis) < dureeMaxSeance;
  }
}
