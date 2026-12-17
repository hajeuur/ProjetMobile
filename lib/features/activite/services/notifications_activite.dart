import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:permission_handler/permission_handler.dart';

/// Notifications de la Gestion 6 (flutter_local_notifications).
///
/// Utilisé par l'application (création des canaux, permission) ET par le
/// service en arrière-plan (envoi des rappels). Aucune méthode ne lève
/// d'erreur : une notification ratée ne doit jamais planter le service.
class NotificationsActivite {
  NotificationsActivite._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialise = false;

  // ----- Canaux Android (réglables par l'utilisateur dans Android) -----

  /// Notification permanente du service : importance basse (pas de son,
  /// pas d'icône envahissante).
  static const String canalSuivi = 'g6_suivi_pas';
  static const String canalRappels = 'g6_rappels_activite';

  /// Identifiant de la notification permanente du service.
  static const int idSuivi = 6000;
  static const int idObjectif = 6001;
  static const int idRappelSoir = 6002;
  static const int idBougez = 6003;

  static Future<void> initialiser() async {
    if (_initialise) return;
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
      );
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          canalSuivi,
          'Suivi des pas',
          description: 'Notification permanente pendant le comptage des pas.',
          importance: Importance.low,
          showBadge: false,
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          canalRappels,
          'Rappels d’activité',
          description: 'Objectif atteint, rappel du soir, « Bougez un peu ».',
          importance: Importance.defaultImportance,
        ),
      );
      _initialise = true;
    } catch (_) {
      // Plateforme sans notifications (tests, ordinateur) : on ignore.
    }
  }

  /// true si l'application a le droit d'afficher des notifications.
  static Future<bool> autorisees() async {
    try {
      return await Permission.notification.isGranted;
    } catch (_) {
      return false;
    }
  }

  /// Demande la permission POST_NOTIFICATIONS (Android 13 et plus).
  /// L'écran doit d'abord expliquer pourquoi (voir l'écran Réglages).
  static Future<bool> demanderPermission() async {
    try {
      return await Permission.notification.request().isGranted;
    } catch (_) {
      return false;
    }
  }

  /// [test] : notification envoyée par le bouton « Tester les
  /// notifications », marquée « [Test] » pour ne pas la confondre avec une
  /// vraie.
  static Future<void> afficher(
    int id,
    String titre,
    String texte, {
    bool test = false,
  }) async {
    await initialiser();
    try {
      await _plugin.show(
        id: id,
        title: test ? '[Test] $titre' : titre,
        body: texte,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            canalRappels,
            'Rappels d’activité',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
        ),
      );
    } catch (_) {
      // Permission refusée ou plateforme non prise en charge : on ignore.
    }
  }

  /// Vérifie que les notifications peuvent s'afficher. Renvoie null si
  /// tout va bien, sinon une phrase qui explique le problème.
  static Future<String?> verifier() async {
    if (!await autorisees()) {
      return 'Les notifications ne sont pas autorisées pour PanierMalin.';
    }
    await initialiser();
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      if (android == null) return null;
      if (await android.areNotificationsEnabled() == false) {
        return 'Les notifications de PanierMalin sont désactivées dans '
            'Android.';
      }
      // Un canal peut être désactivé à la main dans les paramètres Android.
      final canaux = await android.getNotificationChannels() ?? [];
      for (final canal in canaux) {
        if (canal.id == canalRappels && canal.importance == Importance.none) {
          return 'La catégorie « Rappels d’activité » est désactivée dans '
              'les paramètres Android de PanierMalin.';
        }
      }
      if (!canaux.any((c) => c.id == canalRappels)) {
        return 'La catégorie « Rappels d’activité » n’a pas pu être créée.';
      }
    } catch (_) {
      // Vérification impossible : on essaie quand même d'envoyer.
    }
    return null;
  }

  /// Envoie tout de suite un exemple de chaque notification (bouton
  /// « Tester les notifications » des Réglages, utile pour une démo).
  static Future<void> envoyerExemples() async {
    await objectifAtteint(8000, test: true);
    await rappelDuSoir(2100, 8000, test: true);
    await bougezUnPeu(test: true);
  }

  // ----- Les messages -----

  static Future<void> objectifAtteint(int pas, {bool test = false}) => afficher(
    idObjectif,
    'Objectif de pas atteint 🎉',
    'Bravo ! Vous avez fait $pas pas aujourd’hui.',
    test: test,
  );

  static Future<void> rappelDuSoir(
    int pas,
    int objectif, {
    bool test = false,
  }) => afficher(
    idRappelSoir,
    'Encore un petit effort',
    'Vous êtes à $pas pas sur $objectif. Une courte marche ce soir ?',
    test: test,
  );

  static Future<void> bougezUnPeu({bool test = false}) => afficher(
    idBougez,
    'Bougez un peu',
    'Aucun mouvement depuis 2 h : levez-vous quelques minutes.',
    test: test,
  );
}
