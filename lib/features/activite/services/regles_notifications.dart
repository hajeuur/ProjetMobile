import 'preferences_activite.dart';
import 'sensor_calculs.dart';

/// Les trois notifications de rappel.
enum TypeNotification { objectif, rappelSoir, bougez }

/// Ce qui a déjà été envoyé aujourd'hui (lu dans les préférences).
class EtatNotifications {
  const EtatNotifications({
    this.objectifsNotifies = const {},
    this.rappelSoirEnvoye = false,
    this.dernierMouvement,
    this.dernierBougez,
  });

  /// Objectifs (en pas) déjà notifiés aujourd'hui.
  final Set<int> objectifsNotifies;
  final bool rappelSoirEnvoye;
  final DateTime? dernierMouvement;
  final DateTime? dernierBougez;
}

// =============================================================================
// Règles des notifications (fonctions PURES, testées dans
// test/suivi_arriere_plan_test.dart). Le service en arrière-plan les
// appelle environ une fois par minute.
// =============================================================================

class ReglesNotifications {
  ReglesNotifications._(); // uniquement des méthodes statiques

  /// Rappel du soir si moins de 50 % de l'objectif de pas.
  static const double partRappelSoir = 0.5;

  /// « Bougez un peu » : après 2 h sans mouvement, entre 8 h et 21 h.
  static const Duration delaiInactivite = Duration(hours: 2);
  static const int heureDebutJournee = 8;
  static const int heureFinJournee = 21;

  /// Une minute compte comme « mouvement » à partir de 20 pas, ou si
  /// l'accéléromètre mesure une intensité au moins moyenne.
  static const int pasMouvement = 20;

  /// Heure du rappel du soir par défaut : 20 h (en minutes depuis minuit).
  static const int minutesRappelParDefaut = 20 * 60;

  /// Objectif de pas atteint : une fois par jour POUR CHAQUE objectif.
  /// Si l'objectif est modifié dans la journée puis atteint, la
  /// notification repart (ex. 100 pas le matin, puis 2 750 l'après-midi).
  static bool objectifAtteint({
    required int pas,
    required int objectif,
    required Set<int> objectifsDejaNotifies,
  }) =>
      objectif > 0 &&
      pas >= objectif &&
      !objectifsDejaNotifies.contains(objectif);

  /// Rappel du soir : l'heure choisie est PASSÉE (et pas « égale » : le
  /// service ne tourne qu'une fois par minute, il pourrait manquer la
  /// minute exacte), il n'a pas encore été envoyé aujourd'hui, et on a
  /// fait moins de 50 % de l'objectif.
  ///
  /// On ne marque le jour qu'APRÈS un envoi : si on a plus de 50 % à
  /// l'heure du rappel, puis que l'objectif est augmenté, le rappel peut
  /// encore partir.
  static bool rappelDuSoir({
    required DateTime maintenant,
    required int minutesRappel,
    required int pas,
    required int objectif,
    required bool dejaEnvoyeAujourdhui,
  }) =>
      !dejaEnvoyeAujourdhui &&
      maintenant.hour * 60 + maintenant.minute >= minutesRappel &&
      rappelDuSoirNecessaire(pas: pas, objectif: objectif);

  /// Le rappel du soir est utile si on a fait moins de 50 % de l'objectif.
  static bool rappelDuSoirNecessaire({
    required int pas,
    required int objectif,
  }) => objectif > 0 && pas < objectif * partRappelSoir;

  /// Toutes les règles ensemble : quelles notifications envoyer
  /// maintenant ? (une notification désactivée dans les Réglages n'est
  /// jamais envoyée).
  static Set<TypeNotification> aEnvoyer({
    required ReglagesActivite reglages,
    required DateTime maintenant,
    required int pas,
    required int objectif,
    required EtatNotifications etat,
  }) => {
    if (reglages.notifObjectif &&
        objectifAtteint(
          pas: pas,
          objectif: objectif,
          objectifsDejaNotifies: etat.objectifsNotifies,
        ))
      TypeNotification.objectif,
    if (reglages.notifRappelSoir &&
        rappelDuSoir(
          maintenant: maintenant,
          minutesRappel: reglages.minutesRappelSoir,
          pas: pas,
          objectif: objectif,
          dejaEnvoyeAujourdhui: etat.rappelSoirEnvoye,
        ))
      TypeNotification.rappelSoir,
    if (reglages.notifBougez &&
        bougezUnPeu(
          maintenant: maintenant,
          dernierMouvement: etat.dernierMouvement,
          dernierRappel: etat.dernierBougez,
        ))
      TypeNotification.bougez,
  };

  /// Cette minute est-elle un « mouvement » ?
  static bool estUnMouvement({required int pas, double? variation}) =>
      pas >= pasMouvement ||
      (variation ?? 0) >= EstimateurIntensite.seuilMoyenne;

  /// « Bougez un peu » : 2 h sans mouvement pendant la journée.
  ///
  /// On compte à partir du plus récent de : dernier mouvement, 8 h ce
  /// jour-là, dernier rappel « Bougez un peu ». Ainsi, pas de rappel dès
  /// 8 h après une nuit de sommeil, et au plus un rappel toutes les 2 h.
  static bool bougezUnPeu({
    required DateTime maintenant,
    required DateTime? dernierMouvement,
    required DateTime? dernierRappel,
  }) {
    final debutJournee = DateTime(
      maintenant.year,
      maintenant.month,
      maintenant.day,
      heureDebutJournee,
    );
    final finJournee = DateTime(
      maintenant.year,
      maintenant.month,
      maintenant.day,
      heureFinJournee,
    );
    if (maintenant.isBefore(debutJournee) || !maintenant.isBefore(finJournee)) {
      return false;
    }
    var depuis = debutJournee;
    for (final d in [dernierMouvement, dernierRappel]) {
      if (d != null && d.isAfter(depuis)) depuis = d;
    }
    return maintenant.difference(depuis) >= delaiInactivite;
  }
}
