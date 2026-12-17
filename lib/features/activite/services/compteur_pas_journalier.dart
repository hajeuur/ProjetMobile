import 'dart:math';

// =============================================================================
// Pas du jour à partir du podomètre Android (classe PURE, testée dans
// test/suivi_arriere_plan_test.dart).
//
// Le podomètre Android (TYPE_STEP_COUNTER) ne donne PAS les pas du jour :
// il donne le total des pas depuis le DÉMARRAGE du téléphone. Il faut donc :
//   - mémoriser la valeur de « minuit » (la base) pour calculer les pas du
//     jour : pas du jour = total actuel − base ;
//   - gérer un redémarrage du téléphone : le total repart de 0. On garde
//     alors les pas déjà faits dans la journée (pasAvantRedemarrage).
// =============================================================================

/// Un jour terminé (pour l'historique des pas passifs).
class JourTermine {
  const JourTermine(this.jour, this.pas);
  final DateTime jour;
  final int pas;
}

/// Date sans l'heure (minuit).
DateTime jourSansHeure(DateTime d) => DateTime(d.year, d.month, d.day);

/// Pas à utiliser pour un jour, sans jamais compter deux fois :
/// les pas passifs (podomètre, toute la journée) COMPRENNENT déjà les pas
/// faits pendant les activités. On prend donc le plus grand des deux.
int pasEffectifs({required int? pasPassifs, required int pasActivites}) =>
    max(pasPassifs ?? 0, pasActivites);

class CompteurPasJournalier {
  CompteurPasJournalier();

  /// Jour en cours (minuit), null avant la première mesure.
  DateTime? jour;

  /// Valeur du podomètre au début du jour (ou juste après un redémarrage).
  int? base;

  /// Pas du jour comptés AVANT un redémarrage du téléphone.
  int pasAvantRedemarrage = 0;

  /// Dernière valeur brute du podomètre.
  int? dernierTotal;

  /// Temps écoulé depuis le démarrage du téléphone lors de la dernière
  /// mesure (lu dans /proc/uptime). S'il DIMINUE, le téléphone a redémarré.
  Duration? dernierDepuisDemarrage;

  /// Pas faits aujourd'hui.
  int get pasDuJour {
    final b = base;
    final t = dernierTotal;
    if (b == null || t == null) return pasAvantRedemarrage;
    return pasAvantRedemarrage + max(0, t - b);
  }

  /// Pas d'un jour donné : 0 si le compteur concerne un autre jour.
  int pasPour(DateTime date) => jour == jourSansHeure(date) ? pasDuJour : 0;

  /// Pas passifs CONNUS pour [date], utilisés par le service.
  ///
  /// Après un redémarrage du service, Android (Samsung) n'envoie la valeur
  /// du podomètre qu'au prochain pas : en attendant, on garde la dernière
  /// valeur enregistrée (ex. 1576) au lieu de l'oublier. null si le
  /// podomètre est désactivé dans les Réglages.
  int? pasPassifsConnus(DateTime date, {required bool podometreActif}) =>
      podometreActif ? pasPour(date) : null;

  /// Nouvelle valeur du podomètre [total] reçue à [instant].
  ///
  /// [depuisDemarrage] : temps depuis le démarrage du téléphone (null si
  /// inconnu). Renvoie le jour précédent s'il vient de se terminer (pour
  /// l'enregistrer dans l'historique), sinon null.
  JourTermine? mettreAJour(
    int total,
    DateTime instant, {
    Duration? depuisDemarrage,
  }) {
    final aujourdhui = jourSansHeure(instant);

    // Toute première mesure : on ne sait pas combien de pas ont été faits
    // avant l'installation, on part donc de 0 aujourd'hui.
    if (jour == null || base == null || dernierTotal == null) {
      jour = aujourdhui;
      base = total;
      pasAvantRedemarrage = 0;
      dernierTotal = total;
      dernierDepuisDemarrage = depuisDemarrage;
      return null;
    }

    // Redémarrage : le total a diminué, ou le temps depuis le démarrage a
    // diminué (utile si on a déjà refait plus de pas qu'avant).
    final ancienDemarrage = dernierDepuisDemarrage;
    final redemarre =
        total < dernierTotal! ||
        (depuisDemarrage != null &&
            ancienDemarrage != null &&
            depuisDemarrage < ancienDemarrage);

    JourTermine? termine;
    if (aujourdhui != jour) {
      // Nouveau jour : les pas jusqu'à la dernière mesure appartiennent au
      // jour précédent. La base devient la dernière valeur connue (≈ minuit).
      termine = JourTermine(jour!, pasDuJour);
      jour = aujourdhui;
      pasAvantRedemarrage = 0;
      base = redemarre ? 0 : dernierTotal;
    } else if (redemarre) {
      // Même jour, mais le téléphone a redémarré : on garde les pas déjà
      // faits, et le nouveau total (reparti de 0) s'y ajoute.
      pasAvantRedemarrage = pasDuJour;
      base = 0;
    }

    dernierTotal = total;
    dernierDepuisDemarrage = depuisDemarrage ?? dernierDepuisDemarrage;
    return termine;
  }

  /// À appeler régulièrement (même sans nouveau pas) : passe au jour
  /// suivant après minuit. Sans cela, sans aucun pas après minuit, on
  /// afficherait encore les pas de la veille.
  JourTermine? changerDeJourSiBesoin(DateTime instant) {
    final total = dernierTotal;
    if (jour == null || total == null) return null;
    if (jour == jourSansHeure(instant)) return null;
    return mettreAJour(total, instant, depuisDemarrage: dernierDepuisDemarrage);
  }

  // ----- Sauvegarde (shared_preferences, en JSON) -----

  Map<String, Object?> toMap() => {
    'jour': jour?.toIso8601String(),
    'base': base,
    'pasAvantRedemarrage': pasAvantRedemarrage,
    'dernierTotal': dernierTotal,
    'depuisDemarrageSecondes': dernierDepuisDemarrage?.inSeconds,
  };

  factory CompteurPasJournalier.fromMap(Map<String, Object?> map) {
    final jour = map['jour'] as String?;
    final secondes = map['depuisDemarrageSecondes'] as int?;
    return CompteurPasJournalier()
      ..jour = jour == null ? null : DateTime.tryParse(jour)
      ..base = map['base'] as int?
      ..pasAvantRedemarrage = (map['pasAvantRedemarrage'] as int?) ?? 0
      ..dernierTotal = map['dernierTotal'] as int?
      ..dernierDepuisDemarrage = secondes == null
          ? null
          : Duration(seconds: secondes);
  }
}
