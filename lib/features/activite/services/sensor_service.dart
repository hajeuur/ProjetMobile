import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../models/activity_type.dart';
import 'preferences_activite.dart';
import 'sensor_calculs.dart';

/// État d'un capteur.
enum EtatCapteur {
  recherche('Recherche…'),
  disponible('Disponible'),
  indisponible('Non disponible'),
  desactive('Désactivé dans les Réglages');

  const EtatCapteur(this.libelle);
  final String libelle;
}

/// Lit le podomètre, l'accéléromètre et le baromètre pendant une séance.
///
/// RÈGLE IMPORTANTE : un capteur absent ne doit JAMAIS faire planter
/// l'application. Chaque flux a un `onError` qui marque le capteur
/// « non disponible », et un délai : sans aucune mesure au bout de
/// quelques secondes, le capteur est aussi considéré comme absent.
///
/// Pas : le podomètre du téléphone est le plus précis, mais certains
/// téléphones n'en ont pas, et il peut n'envoyer sa première valeur qu'au
/// premier pas. Les pas sont donc TOUJOURS comptés en parallèle avec
/// l'accéléromètre ; dès que le podomètre envoie une valeur, il prend le
/// relais (sans perdre les pas déjà comptés).
class SensorService extends ChangeNotifier {
  /// [reglages] : un capteur désactivé dans les Réglages n'est pas écouté.
  SensorService({this.reglages = const ReglagesActivite()});

  final ReglagesActivite reglages;

  /// Délai sans mesure au-delà duquel un capteur est déclaré absent.
  static const Duration delaiDetection = Duration(seconds: 3);

  /// On prévient l'interface au plus 5 fois par seconde (l'accéléromètre
  /// envoie environ 50 mesures par seconde : redessiner à chaque fois
  /// ralentirait le téléphone).
  static const Duration intervalleRafraichissement = Duration(
    milliseconds: 200,
  );

  // ----- États des capteurs -----
  EtatCapteur etatPodometre = EtatCapteur.recherche;
  EtatCapteur etatAccelerometre = EtatCapteur.recherche;
  EtatCapteur etatBarometre = EtatCapteur.recherche;

  // ----- Dernières valeurs brutes (pour l'écran Diagnostic) -----
  int? totalPodometre; // pas depuis le démarrage du téléphone
  double? derniereNorme; // norme de l'accélération, en m/s²
  double? pression; // hPa

  // ----- Calculs -----
  final EstimateurIntensite _estimateur = EstimateurIntensite();
  final DetecteurDePas _detecteur = DetecteurDePas();
  final CompteurEtages _compteurEtages = CompteurEtages();

  int _pasAccelerometre = 0;
  int? _pasAccelerometreAuRelais; // valeur au moment du relais podomètre
  int _pasPodometre = 0; // pas du podomètre depuis le relais
  int? _dernierTotalPodometre;

  bool _enPause = false;
  bool _demarre = false;
  DateTime _dernierRafraichissement = DateTime(2000);

  StreamSubscription<StepCount>? _abonnementPodometre;
  StreamSubscription<AccelerometerEvent>? _abonnementAccelerometre;
  StreamSubscription<BarometerEvent>? _abonnementBarometre;
  Timer? _delaiAccelerometre;
  Timer? _delaiBarometre;

  // ---------------------------------------------------------------------------
  // Valeurs lues par l'interface
  // ---------------------------------------------------------------------------

  /// Pas comptés depuis le début (hors pauses).
  int get pas {
    final auRelais = _pasAccelerometreAuRelais;
    return auRelais == null ? _pasAccelerometre : auRelais + _pasPodometre;
  }

  /// true si les pas viennent (pour l'instant) de l'accéléromètre.
  bool get pasParAccelerometre => _pasAccelerometreAuRelais == null;

  int get etages => _compteurEtages.etages;

  /// Intensité estimée sur les dernières secondes.
  Intensite get intensite => _estimateur.intensite;

  double get variationAcceleration => _estimateur.ecartType;

  bool get enPause => _enPause;

  // ---------------------------------------------------------------------------
  // Permission « Activité physique » (Android 10 et plus)
  // ---------------------------------------------------------------------------

  static Future<PermissionStatus> statutPermissionActivite() async {
    try {
      return await Permission.activityRecognition.status;
    } catch (_) {
      // Plateforme sans cette permission : rien à demander.
      return PermissionStatus.granted;
    }
  }

  static Future<PermissionStatus> demanderPermissionActivite() async {
    try {
      return await Permission.activityRecognition.request();
    } catch (_) {
      return PermissionStatus.granted;
    }
  }

  /// true si le téléphone a un baromètre (une mesure reçue en moins de
  /// 3 s). false s'il n'en a pas (Galaxy A04) : jamais d'erreur.
  static Future<bool> detecterBarometre() async {
    final resultat = Completer<bool>();
    StreamSubscription<BarometerEvent>? abonnement;
    try {
      abonnement = barometerEventStream().listen(
        (_) {
          if (!resultat.isCompleted) resultat.complete(true);
        },
        onError: (Object _) {
          if (!resultat.isCompleted) resultat.complete(false);
        },
        cancelOnError: true,
      );
    } catch (_) {
      return false;
    }
    final present = await resultat.future.timeout(
      delaiDetection,
      onTimeout: () => false,
    );
    await abonnement.cancel();
    return present;
  }

  // ---------------------------------------------------------------------------
  // Démarrer / pause / arrêter
  // ---------------------------------------------------------------------------

  void demarrer() {
    if (_demarre) return;
    _demarre = true;
    // Un capteur désactivé dans les Réglages n'est jamais écouté.
    if (reglages.podometre) {
      _ecouterPodometre();
    } else {
      etatPodometre = EtatCapteur.desactive;
    }
    if (reglages.accelerometre) {
      _ecouterAccelerometre();
    } else {
      etatAccelerometre = EtatCapteur.desactive;
    }
    if (reglages.barometre) {
      _ecouterBarometre();
    } else {
      etatBarometre = EtatCapteur.desactive;
    }
  }

  void pause() {
    _enPause = true;
    _rafraichir(force: true);
  }

  void reprendre() {
    _enPause = false;
    _rafraichir(force: true);
  }

  /// Arrête l'écoute des capteurs (à appeler à la fin de la séance).
  void arreter() {
    _demarre = false;
    _abonnementPodometre?.cancel();
    _abonnementAccelerometre?.cancel();
    _abonnementBarometre?.cancel();
    _abonnementPodometre = null;
    _abonnementAccelerometre = null;
    _abonnementBarometre = null;
    _delaiAccelerometre?.cancel();
    _delaiBarometre?.cancel();
  }

  @override
  void dispose() {
    arreter();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Podomètre (package pedometer)
  // ---------------------------------------------------------------------------

  void _ecouterPodometre() {
    try {
      _abonnementPodometre = Pedometer.stepCountStream.listen(
        _surPasPodometre,
        // Pas de podomètre, ou permission refusée : on garde l'accéléromètre.
        onError: (Object _) {
          etatPodometre = EtatCapteur.indisponible;
          _rafraichir(force: true);
        },
        cancelOnError: true,
      );
    } catch (_) {
      etatPodometre = EtatCapteur.indisponible;
    }
  }

  void _surPasPodometre(StepCount evenement) {
    final total = evenement.steps;
    totalPodometre = total;
    final dernier = _dernierTotalPodometre;

    if (dernier == null) {
      // Première valeur : le podomètre prend le relais de l'accéléromètre.
      etatPodometre = EtatCapteur.disponible;
      _pasAccelerometreAuRelais = _pasAccelerometre;
    } else if (!_enPause) {
      // Le total peut repartir de 0 si le téléphone a redémarré.
      final nouveaux = total - dernier;
      if (nouveaux > 0) _pasPodometre += nouveaux;
    }
    _dernierTotalPodometre = total;
    _rafraichir(force: true);
  }

  // ---------------------------------------------------------------------------
  // Accéléromètre (package sensors_plus)
  // ---------------------------------------------------------------------------

  void _ecouterAccelerometre() {
    _delaiAccelerometre = Timer(delaiDetection, () {
      if (etatAccelerometre == EtatCapteur.recherche) {
        etatAccelerometre = EtatCapteur.indisponible;
        _rafraichir(force: true);
      }
    });
    try {
      _abonnementAccelerometre =
          accelerometerEventStream(
            samplingPeriod: SensorInterval.gameInterval, // ≈ 50 mesures/s
          ).listen(
            _surAcceleration,
            onError: (Object _) {
              etatAccelerometre = EtatCapteur.indisponible;
              _rafraichir(force: true);
            },
            cancelOnError: true,
          );
    } catch (_) {
      etatAccelerometre = EtatCapteur.indisponible;
    }
  }

  void _surAcceleration(AccelerometerEvent e) {
    etatAccelerometre = EtatCapteur.disponible;
    final maintenant = DateTime.now();
    final norme = normeAcceleration(e.x, e.y, e.z);
    derniereNorme = norme;
    _estimateur.ajouter(norme, maintenant);

    // Comptage de pas « de secours » (toujours actif, hors pause).
    if (_detecteur.ajouter(norme, maintenant) && !_enPause) {
      _pasAccelerometre++;
    }
    _rafraichir();
  }

  // ---------------------------------------------------------------------------
  // Baromètre (package sensors_plus) — souvent absent sur les petits modèles
  // ---------------------------------------------------------------------------

  void _ecouterBarometre() {
    _delaiBarometre = Timer(delaiDetection, () {
      if (etatBarometre == EtatCapteur.recherche) {
        etatBarometre = EtatCapteur.indisponible;
        _rafraichir(force: true);
      }
    });
    try {
      _abonnementBarometre = barometerEventStream().listen(
        (e) {
          etatBarometre = EtatCapteur.disponible;
          pression = e.pressure;
          // En pause, la pression est suivie mais les étages ne comptent pas.
          _compteurEtages.ajouter(e.pressure, compter: !_enPause);
          _rafraichir();
        },
        onError: (Object _) {
          etatBarometre = EtatCapteur.indisponible;
          _rafraichir(force: true);
        },
        cancelOnError: true,
      );
    } catch (_) {
      etatBarometre = EtatCapteur.indisponible;
    }
  }

  // ---------------------------------------------------------------------------

  void _rafraichir({bool force = false}) {
    final maintenant = DateTime.now();
    if (!force &&
        maintenant.difference(_dernierRafraichissement) <
            intervalleRafraichissement) {
      return;
    }
    _dernierRafraichissement = maintenant;
    notifyListeners();
  }
}
