import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:pedometer/pedometer.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../repositories/activity_goal_repository.dart';
import '../repositories/activity_repository.dart';
import 'api_key_store.dart';
import 'calories_api_service.dart';
import 'calories_service.dart';
import 'compteur_pas_journalier.dart';
import 'detecteur_activite_auto.dart';
import 'enregistreur_activite_auto.dart';
import 'notifications_activite.dart';
import 'preferences_activite.dart';
import 'regles_notifications.dart';
import 'sensor_calculs.dart';

// =============================================================================
// Suivi des pas en ARRIÈRE-PLAN (flutter_background_service).
//
// Android lance un « service de premier plan » : il continue quand
// l'application est fermée, avec une notification permanente discrète
// « PanierMalin compte vos pas ». Le code du service tourne dans un autre
// « isolate » que l'interface : les deux communiquent par
// shared_preferences (PreferencesActivite) et par de petits messages
// (invoke / on).
//
// Ce service ne lit et n'écrit QUE les tables de la Gestion 6 :
// activities, activity_goals (lecture) et calories_api_cache.
// =============================================================================

/// Côté APPLICATION : configurer, démarrer, arrêter le service.
class SuiviArrierePlan {
  SuiviArrierePlan._();

  static const String titreNotification = 'PanierMalin compte vos pas';

  // Noms des messages échangés avec le service.
  static const String messageReglages = 'reglages';
  static const String messagePas = 'pas';
  static const String messageActivite = 'activite';

  static bool _configure = false;

  /// Le service n'existe que sur Android (pas dans les tests ni sur PC).
  static bool get disponible => Platform.isAndroid;

  /// À appeler au lancement de l'application.
  static Future<void> configurer() async {
    if (!disponible || _configure) return;
    try {
      // Le canal de la notification permanente doit exister AVANT.
      await NotificationsActivite.initialiser();
      await FlutterBackgroundService().configure(
        androidConfiguration: AndroidConfiguration(
          onStart: serviceSuiviPas,
          autoStart: false, // démarré seulement si activé dans Réglages
          autoStartOnBoot: true, // relancé après un redémarrage
          isForegroundMode: true,
          notificationChannelId: NotificationsActivite.canalSuivi,
          initialNotificationTitle: titreNotification,
          initialNotificationContent: 'Démarrage…',
          foregroundServiceNotificationId: NotificationsActivite.idSuivi,
          foregroundServiceTypes: [AndroidForegroundType.health],
        ),
        iosConfiguration: IosConfiguration(autoStart: false),
      );
      _configure = true;
    } catch (_) {
      // Configuration impossible : l'application fonctionne sans suivi.
    }
  }

  static Future<bool> estEnCours() async {
    if (!disponible) return false;
    try {
      return await FlutterBackgroundService().isRunning();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> demarrer() async {
    if (!disponible) return false;
    await configurer();
    try {
      if (await estEnCours()) {
        prevenirReglagesModifies();
        return true;
      }
      return await FlutterBackgroundService().startService();
    } catch (_) {
      return false;
    }
  }

  /// Le réglage « suivi » a déjà été enregistré à false : on demande au
  /// service de relire ses réglages, il s'arrête alors de lui-même. Il n'y a
  /// pas de message « arrêter » : un ancien message arrivé en retard
  /// pourrait arrêter un service qu'on vient de réactiver.
  static Future<void> arreter() async => prevenirReglagesModifies();

  /// Le service relit les réglages (capteurs, notifications…).
  static void prevenirReglagesModifies() {
    if (!disponible) return;
    try {
      FlutterBackgroundService().invoke(messageReglages);
    } catch (_) {}
  }

  /// Messages envoyés par le service (« pas », « activite »).
  static Stream<Map<String, dynamic>?> ecouter(String message) {
    if (!disponible) return const Stream.empty();
    try {
      return FlutterBackgroundService().on(message);
    } catch (_) {
      return const Stream.empty();
    }
  }
}

/// Point d'entrée du service (appelé par Android, dans un autre isolate).
/// L'annotation empêche le compilateur de supprimer cette fonction.
@pragma('vm:entry-point')
Future<void> serviceSuiviPas(ServiceInstance service) async {
  // Indispensable pour utiliser les plugins (capteurs, base…) ici.
  DartPluginRegistrant.ensureInitialized();
  await MoteurSuivi(service).demarrer();
}

/// Côté SERVICE : écoute des capteurs, une mesure par minute, détection
/// automatique, pas du jour et notifications.
class MoteurSuivi {
  MoteurSuivi(this._service);

  /// Une mesure par minute.
  static const Duration intervalle = Duration(minutes: 1);

  /// Batterie : l'accéléromètre n'est écouté que 10 s par minute.
  static const Duration fenetreAccelerometre = Duration(seconds: 10);

  final ServiceInstance _service;
  final PreferencesActivite _prefs = PreferencesActivite();
  final DetecteurActiviteAuto _detecteur = DetecteurActiviteAuto();
  final ActivityRepository _activites = ActivityRepository();
  late final EnregistreurActiviteAuto _enregistreur = EnregistreurActiviteAuto(
    activites: _activites,
    calories: CaloriesService(
      api: CaloriesApiService(cles: const SecureApiKeyStore()),
    ),
  );

  ReglagesActivite _reglages = const ReglagesActivite();
  CompteurPasJournalier _compteur = CompteurPasJournalier();

  StreamSubscription<StepCount>? _podometre;
  StreamSubscription<AccelerometerEvent>? _accelerometre;
  Timer? _minuteur;
  Timer? _finFenetre;
  bool _occupe = false;
  bool _arrete = false;

  // ----- Podomètre -----
  bool _podometreRecu = false; // au moins une valeur reçue
  int? _dernierTotalBrut;
  int _pasMinute = 0; // pas depuis la dernière mesure

  // ----- Fenêtre de l'accéléromètre -----
  bool _accelerometreAbsent = false;
  double? _variationFenetre;
  int _pasFenetre = 0;
  Duration _dureeFenetre = Duration.zero;

  DateTime _debutMinute = DateTime.now();

  Future<void> demarrer() async {
    _reglages = await _prefs.lireReglages();
    // Suivi désactivé (ex. relancé par Android au démarrage du téléphone
    // alors que l'utilisateur l'a coupé) : on s'arrête tout de suite.
    if (!_reglages.suiviArrierePlan) {
      await _service.stopSelf();
      return;
    }
    _compteur = await _prefs.lireCompteur();

    _service
        .on(SuiviArrierePlan.messageReglages)
        .listen((_) => _rechargerReglages());

    _lancer();
    await _mettreAJourNotification(_compteur.pasPour(DateTime.now()));
  }

  /// Écoute les capteurs et lance la mesure de chaque minute.
  void _lancer() {
    _arrete = false;
    _ecouterPodometre();
    _debutMinute = DateTime.now();
    _ouvrirFenetreAccelerometre();
    _minuteur?.cancel();
    _minuteur = Timer.periodic(intervalle, (_) => _chaqueMinute());
  }

  // ---------------------------------------------------------------------------
  // Capteurs
  // ---------------------------------------------------------------------------

  void _ecouterPodometre() {
    if (!_reglages.podometre) return;
    try {
      _podometre = Pedometer.stepCountStream.listen(
        _surPas,
        onError: (Object _) => _podometre = null, // absent ou refusé
        cancelOnError: true,
      );
    } catch (_) {
      _podometre = null;
    }
  }

  void _surPas(StepCount evenement) {
    final total = evenement.steps;
    final precedent = _dernierTotalBrut;
    if (precedent != null) {
      final difference = total - precedent;
      // Total plus petit = redémarrage : le nouveau total est le nombre de
      // pas faits depuis.
      _pasMinute += difference >= 0 ? difference : total;
    }
    _dernierTotalBrut = total;
    _podometreRecu = true;

    final termine = _compteur.mettreAJour(
      total,
      DateTime.now(),
      depuisDemarrage: _depuisDemarrage(),
    );
    if (termine != null) {
      unawaited(_prefs.enregistrerPasPassifs(termine.jour, termine.pas));
    }
  }

  /// Temps depuis le démarrage du téléphone (fichier système Linux
  /// /proc/uptime). Ne dépend pas de l'heure du téléphone. null si illisible :
  /// c'est le cas sur le Galaxy A04 (Android 13 interdit ce fichier aux
  /// applications). Le redémarrage est alors repéré par la BAISSE du total
  /// du podomètre (le service est relancé au démarrage du téléphone).
  static Duration? _depuisDemarrage() {
    try {
      final texte = File('/proc/uptime').readAsStringSync();
      final secondes = double.parse(texte.split(' ').first);
      return Duration(milliseconds: (secondes * 1000).round());
    } catch (_) {
      return null;
    }
  }

  /// Écoute l'accéléromètre pendant 10 s seulement (batterie).
  void _ouvrirFenetreAccelerometre() {
    _variationFenetre = null;
    _pasFenetre = 0;
    _dureeFenetre = Duration.zero;
    if (_arrete || !_reglages.accelerometre || _accelerometreAbsent) return;
    if (_accelerometre != null) return; // fenêtre déjà ouverte

    final estimateur = EstimateurIntensite(fenetre: fenetreAccelerometre);
    final detecteurPas = DetecteurDePas();
    final debut = DateTime.now();
    var mesures = 0;
    try {
      _accelerometre =
          accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)
              .listen(
                (e) {
                  mesures++;
                  final instant = DateTime.now();
                  final norme = normeAcceleration(e.x, e.y, e.z);
                  estimateur.ajouter(norme, instant);
                  if (detecteurPas.ajouter(norme, instant)) _pasFenetre++;
                },
                onError: (Object _) {
                  _accelerometreAbsent = true;
                  _fermerFenetre();
                },
                cancelOnError: true,
              );
    } catch (_) {
      _accelerometreAbsent = true;
      return;
    }
    _finFenetre = Timer(fenetreAccelerometre, () {
      _fermerFenetre();
      if (mesures < 2) {
        _accelerometreAbsent = true; // aucune mesure : capteur absent
        return;
      }
      _variationFenetre = estimateur.ecartType;
      _dureeFenetre = DateTime.now().difference(debut);
    });
  }

  void _fermerFenetre() {
    _finFenetre?.cancel();
    _accelerometre?.cancel();
    _accelerometre = null;
  }

  // ---------------------------------------------------------------------------
  // Une fois par minute
  // ---------------------------------------------------------------------------

  Future<void> _chaqueMinute() async {
    if (_occupe) return; // la minute précédente n'est pas finie
    _occupe = true;
    try {
      final maintenant = DateTime.now();

      // 0. Réglages relus à chaque minute (heure du rappel, interrupteurs…).
      // SharedPreferencesAsync n'a pas de cache : on lit toujours la valeur
      // écrite par l'application, sans reload(). Le message « reglages »
      // envoyé par l'application ne sert plus qu'à réagir plus vite.
      await _appliquerReglages(await _prefs.lireReglages());
      if (!_reglages.suiviArrierePlan) return; // service en cours d'arrêt

      // 1. Minuit passé sans nouveau pas : on change quand même de jour.
      final termine = _compteur.changerDeJourSiBesoin(maintenant);
      if (termine != null) {
        await _prefs.enregistrerPasPassifs(termine.jour, termine.pas);
      }

      // 2. Mesure de la minute écoulée.
      final mesure = _mesurerMinute(maintenant);

      // 3. Détection automatique (rien pendant une séance en direct).
      final seance = await _prefs.seanceEnCours(maintenant);
      final periode = _detecteur.ajouter(mesure, seanceEnCours: seance);
      final membre = await _prefs.lireMembreSuivi();
      if (periode != null && membre != null) {
        await _enregistrerPeriode(periode, membre);
      }

      // 4. Mouvement (pour « Bougez un peu »).
      if (ReglesNotifications.estUnMouvement(
        pas: mesure.pas,
        variation: mesure.variation,
      )) {
        await _prefs.enregistrerDernierMouvement(maintenant);
      }

      // 5. Pas du jour = max(pas passifs, somme des pas des activités).
      final pasDuJour = await _pasDuJour(maintenant, membre);
      await _mettreAJourNotification(pasDuJour);
      _service.invoke(SuiviArrierePlan.messagePas, {'pas': pasDuJour});

      // 6. Notifications.
      if (membre != null) {
        await _verifierNotifications(maintenant, pasDuJour, membre.id);
      }
    } catch (erreur) {
      // Une erreur ne doit jamais arrêter le service : on réessaie dans
      // une minute. Le message reste visible dans « flutter logs ».
      debugPrint('PanierMalin (suivi) : $erreur');
    } finally {
      _occupe = false;
      _ouvrirFenetreAccelerometre();
    }
  }

  MesureMinute _mesurerMinute(DateTime maintenant) {
    final duree = maintenant.difference(_debutMinute);
    int pas;
    if (_reglages.podometre && _podometreRecu) {
      pas = _pasMinute;
    } else if (_dureeFenetre > Duration.zero) {
      // Pas de podomètre : on extrapole les pas de la fenêtre de 10 s.
      pas = (_pasFenetre * duree.inMilliseconds / _dureeFenetre.inMilliseconds)
          .round();
    } else {
      pas = 0;
    }
    final mesure = MesureMinute(
      debut: _debutMinute,
      fin: maintenant,
      pas: pas,
      variation: _variationFenetre,
    );
    _debutMinute = maintenant;
    _pasMinute = 0;
    return mesure;
  }

  Future<void> _enregistrerPeriode(
    PeriodeDetectee periode,
    MembreSuivi membre,
  ) async {
    final activite = await _enregistreur.enregistrer(periode, membre);
    if (activite != null) {
      // L'application (si elle est ouverte) recharge ses listes.
      _service.invoke(SuiviArrierePlan.messageActivite, {'id': activite.id});
    }
  }

  Future<int> _pasDuJour(DateTime maintenant, MembreSuivi? membre) async {
    // Dernière valeur connue, même si le podomètre n'a encore rien envoyé
    // depuis le démarrage du service (sinon on affichait seulement les pas
    // des activités, ex. « 199 pas » au lieu de 1576).
    final passifs = _compteur.pasPassifsConnus(
      maintenant,
      podometreActif: _reglages.podometre,
    );
    if (passifs != null) {
      await _prefs.enregistrerCompteur(_compteur);
      await _prefs.enregistrerPasPassifs(maintenant, passifs);
    }
    if (membre == null) return passifs ?? 0;
    final activites = await _activites.getForDay(membre.id, maintenant);
    return pasEffectifs(
      pasPassifs: passifs,
      pasActivites: activites.fold(0, (total, a) => total + a.pas),
    );
  }

  Future<void> _verifierNotifications(
    DateTime maintenant,
    int pas,
    int memberId,
  ) async {
    // Objectif relu dans la base à chaque fois : une modification faite
    // dans l'application est prise en compte dans la minute.
    final objectif = (await ActivityGoalRepository().getOuDefaut(memberId))
        .pasVises;
    final aEnvoyer = ReglesNotifications.aEnvoyer(
      reglages: _reglages,
      maintenant: maintenant,
      pas: pas,
      objectif: objectif,
      etat: await _prefs.lireEtatNotifications(maintenant),
    );

    // On note l'envoi AVANT d'envoyer : en cas d'erreur, pas de répétition
    // toutes les minutes.
    if (aEnvoyer.contains(TypeNotification.objectif)) {
      await _prefs.marquerObjectifNotifie(maintenant, objectif);
      await NotificationsActivite.objectifAtteint(pas);
    }
    if (aEnvoyer.contains(TypeNotification.rappelSoir)) {
      await _prefs.marquerRappelSoirEnvoye(maintenant);
      await NotificationsActivite.rappelDuSoir(pas, objectif);
    }
    if (aEnvoyer.contains(TypeNotification.bougez)) {
      await _prefs.enregistrerDernierBougez(maintenant);
      await NotificationsActivite.bougezUnPeu();
    }
  }

  Future<void> _mettreAJourNotification(int pas) async {
    final service = _service;
    if (service is AndroidServiceInstance) {
      await service.setForegroundNotificationInfo(
        title: SuiviArrierePlan.titreNotification,
        content: '$pas pas aujourd’hui',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Réglages modifiés / arrêt
  // ---------------------------------------------------------------------------

  Future<void> _rechargerReglages() async {
    await _appliquerReglages(await _prefs.lireReglages());
  }

  /// Applique de nouveaux réglages. Les capteurs ne sont réécoutés que si
  /// leurs interrupteurs ont changé.
  Future<void> _appliquerReglages(ReglagesActivite nouveaux) async {
    final ancien = _reglages;
    _reglages = nouveaux;
    if (!nouveaux.suiviArrierePlan) {
      await _arreter();
      return;
    }
    if (ancien.podometre == nouveaux.podometre &&
        ancien.accelerometre == nouveaux.accelerometre) {
      return;
    }
    // On réécoute les capteurs selon les nouveaux réglages.
    await _podometre?.cancel();
    _podometre = null;
    _podometreRecu = false;
    _dernierTotalBrut = null;
    _fermerFenetre();
    _accelerometreAbsent = false;
    _ecouterPodometre();
    _ouvrirFenetreAccelerometre();
  }

  Future<void> _arreter() async {
    if (_arrete) return;
    _arrete = true;
    _minuteur?.cancel();
    _fermerFenetre();
    await _podometre?.cancel();
    _podometre = null;
    _podometreRecu = false;
    _dernierTotalBrut = null;
    try {
      // Une marche en cours est enregistrée si elle est assez longue.
      final periode = _detecteur.terminer();
      final membre = await _prefs.lireMembreSuivi();
      if (periode != null && membre != null) {
        await _enregistrerPeriode(periode, membre);
      }
      await _prefs.enregistrerCompteur(_compteur);

      // Dernière vérification : le suivi a pu être réactivé pendant l'arrêt
      // (interrupteur coupé puis remis très vite). Dans ce cas, on continue.
      final reglages = await _prefs.lireReglages();
      if (reglages.suiviArrierePlan) {
        _reglages = reglages;
        _lancer();
        return;
      }
    } catch (erreur) {
      debugPrint('PanierMalin (suivi, arrêt) : $erreur');
    }
    await _service.stopSelf();
  }
}
