import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/core/database_helper.dart';
import 'package:panier_malin/features/activite/models/activity.dart';
import 'package:panier_malin/features/activite/repositories/activity_goal_repository.dart';
import 'package:panier_malin/features/activite/repositories/activity_repository.dart';
import 'package:panier_malin/features/activite/repositories/calories_cache_repository.dart';
import 'package:panier_malin/features/activite/repositories/daily_report_repository.dart';
import 'package:panier_malin/features/activite/repositories/member_reader.dart';
import 'package:panier_malin/features/activite/services/api_key_store.dart';
import 'package:panier_malin/features/activite/services/calories_api_service.dart';
import 'package:panier_malin/features/activite/services/calories_service.dart';
import 'package:panier_malin/features/activite/services/compteur_pas_journalier.dart';
import 'package:panier_malin/features/activite/services/consumed_calories_source.dart';
import 'package:panier_malin/features/activite/services/daily_report_service.dart';
import 'package:panier_malin/features/activite/services/detecteur_activite_auto.dart';
import 'package:panier_malin/features/activite/services/enregistreur_activite_auto.dart';
import 'package:panier_malin/features/activite/services/preferences_activite.dart';
import 'package:panier_malin/features/activite/services/regles_notifications.dart';
import 'package:panier_malin/features/activite/models/activity_type.dart';
import 'package:panier_malin/features/activite/viewmodels/goal_viewmodel.dart';
import 'package:panier_malin/features/activite/viewmodels/reglages_viewmodel.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Pas de clé API : les calories viennent de la formule MET (sans réseau).
class SansCle implements ApiKeyStore {
  @override
  Future<String?> lire() async => null;
  @override
  Future<void> ecrire(String cle) async {}
  @override
  Future<void> effacer() async {}
}

/// Faux pas passifs (podomètre en arrière-plan).
class FauxPasPassifs implements PasPassifsSource {
  FauxPasPassifs(this.parJour);
  final Map<DateTime, int> parJour;
  @override
  Future<int?> pasPassifs(int memberId, DateTime jour) async =>
      memberId == 1 ? parJour[jourSansHeure(jour)] : null;
}

/// Une mesure d'une minute commençant à [debut].
MesureMinute minute(DateTime debut, int pas, {double? variation}) =>
    MesureMinute(
      debut: debut,
      fin: debut.add(const Duration(minutes: 1)),
      pas: pas,
      variation: variation,
    );

void main() {
  // ===========================================================================
  // Pas du jour : valeur de minuit et redémarrage du téléphone
  // ===========================================================================
  group('CompteurPasJournalier', () {
    test('première mesure = 0 pas, puis on ajoute les nouveaux pas', () {
      final c = CompteurPasJournalier();
      // Le podomètre compte depuis le démarrage : 52 000 pas déjà.
      c.mettreAJour(52000, DateTime(2026, 12, 16, 9));
      expect(c.pasDuJour, 0);
      c.mettreAJour(53250, DateTime(2026, 12, 16, 10));
      expect(c.pasDuJour, 1250);
    });

    test(
      'minuit : la veille est terminée, on repart de la dernière valeur',
      () {
        final c = CompteurPasJournalier();
        c.mettreAJour(10000, DateTime(2026, 12, 15, 8));
        c.mettreAJour(16000, DateTime(2026, 12, 15, 23, 50)); // 6 000 la veille

        final termine = c.mettreAJour(16100, DateTime(2026, 12, 16, 0, 5));
        expect(termine!.jour, DateTime(2026, 12, 15));
        expect(termine.pas, 6000);
        // Les 100 pas après la dernière mesure comptent pour le nouveau jour.
        expect(c.pasDuJour, 100);
        expect(c.jour, DateTime(2026, 12, 16));
      },
    );

    test('minuit sans aucun pas : on change quand même de jour', () {
      final c = CompteurPasJournalier();
      c.mettreAJour(1000, DateTime(2026, 12, 15, 8));
      c.mettreAJour(4000, DateTime(2026, 12, 15, 22));

      expect(c.changerDeJourSiBesoin(DateTime(2026, 12, 15, 23)), isNull);
      final termine = c.changerDeJourSiBesoin(DateTime(2026, 12, 16, 0, 1));
      expect(termine!.pas, 3000);
      expect(c.pasDuJour, 0);
      expect(c.pasPour(DateTime(2026, 12, 16, 7)), 0);
      // pasPour un autre jour : 0 (le compteur ne concerne qu'aujourd'hui).
      expect(c.pasPour(DateTime(2026, 12, 15, 7)), 0);
    });

    test('redémarrage du téléphone : les pas du jour sont gardés', () {
      final c = CompteurPasJournalier();
      c.mettreAJour(20000, DateTime(2026, 12, 16, 8));
      c.mettreAJour(23000, DateTime(2026, 12, 16, 12)); // 3 000 pas
      // Redémarrage : le podomètre repart de 0.
      c.mettreAJour(40, DateTime(2026, 12, 16, 12, 30));
      expect(c.pasDuJour, 3040);
      c.mettreAJour(1040, DateTime(2026, 12, 16, 14));
      expect(c.pasDuJour, 4040);
    });

    test('redémarrage repéré par /proc/uptime même si le total a remonté', () {
      final c = CompteurPasJournalier();
      c.mettreAJour(
        500,
        DateTime(2026, 12, 16, 8),
        depuisDemarrage: const Duration(hours: 5),
      );
      c.mettreAJour(
        2500,
        DateTime(2026, 12, 16, 10),
        depuisDemarrage: const Duration(hours: 7),
      ); // 2 000 pas
      // Téléphone redémarré, service relancé tard : 3 000 pas depuis.
      c.mettreAJour(
        3000,
        DateTime(2026, 12, 16, 15),
        depuisDemarrage: const Duration(hours: 2),
      );
      expect(c.pasDuJour, 5000);
    });

    test('redémarrage pendant la nuit : nouveau jour depuis 0', () {
      final c = CompteurPasJournalier();
      c.mettreAJour(8000, DateTime(2026, 12, 15, 9));
      c.mettreAJour(12000, DateTime(2026, 12, 15, 21));
      final termine = c.mettreAJour(150, DateTime(2026, 12, 16, 8));
      expect(termine!.pas, 4000);
      expect(c.pasDuJour, 150);
    });

    test('sauvegarde puis relecture (service relancé)', () {
      final c = CompteurPasJournalier()
        ..mettreAJour(
          1000,
          DateTime(2026, 12, 16, 8),
          depuisDemarrage: const Duration(minutes: 90),
        )
        ..mettreAJour(1800, DateTime(2026, 12, 16, 9));
      final relu = CompteurPasJournalier.fromMap(c.toMap());
      expect(relu.pasDuJour, 800);
      expect(relu.jour, DateTime(2026, 12, 16));
      expect(relu.dernierDepuisDemarrage, const Duration(minutes: 90));
      relu.mettreAJour(2000, DateTime(2026, 12, 16, 10));
      expect(relu.pasDuJour, 1000);
    });

    test('service relancé SANS nouveau pas : la dernière valeur est gardée '
        '(Galaxy A04, 17/12 13:53)', () {
      // État lu sur le téléphone : base 89, dernier total 1665 → 1576 pas.
      final relu = CompteurPasJournalier.fromMap(const {
        'jour': '2026-12-17T00:00:00.000',
        'base': 89,
        'pasAvantRedemarrage': 0,
        'dernierTotal': 1665,
        'depuisDemarrageSecondes': null,
      });
      final maintenant = DateTime(2026, 12, 17, 13, 55);
      // Aucun pas reçu depuis le redémarrage du service : 1576 quand même
      // (avant la correction : null, donc seulement les 199 pas des
      // activités).
      expect(relu.pasPassifsConnus(maintenant, podometreActif: true), 1576);
      expect(
        pasEffectifs(
          pasPassifs: relu.pasPassifsConnus(maintenant, podometreActif: true),
          pasActivites: 199,
        ),
        1576,
      );
      // Podomètre désactivé dans les Réglages : pas de pas passifs.
      expect(relu.pasPassifsConnus(maintenant, podometreActif: false), isNull);
      // Le lendemain : 0 (les pas de la veille ne comptent pas).
      expect(
        relu.pasPassifsConnus(DateTime(2026, 12, 18, 8), podometreActif: true),
        0,
      );
      // Puis le podomètre envoie enfin une valeur : les pas faits pendant
      // que le service était arrêté sont rattrapés.
      relu.mettreAJour(1765, DateTime(2026, 12, 17, 13, 56));
      expect(relu.pasPassifsConnus(maintenant, podometreActif: true), 1676);
    });

    test('pas effectifs = max(passifs, activités) : jamais deux fois', () {
      expect(pasEffectifs(pasPassifs: 6000, pasActivites: 2500), 6000);
      expect(pasEffectifs(pasPassifs: 1000, pasActivites: 2500), 2500);
      expect(pasEffectifs(pasPassifs: null, pasActivites: 2500), 2500);
    });
  });

  // ===========================================================================
  // Détection automatique de la marche et de la course
  // ===========================================================================
  group('DetecteurActiviteAuto', () {
    final t0 = DateTime(2026, 12, 16, 10);
    DateTime t(int minutes) => t0.add(Duration(minutes: minutes));

    /// Ajoute des minutes de [pas] chacune à partir de [depart], puis deux
    /// minutes calmes ; renvoie la période détectée (ou null).
    PeriodeDetectee? marcher(
      DetecteurActiviteAuto d,
      int minutes,
      int pas, {
      double? variation,
      int depart = 0,
    }) {
      PeriodeDetectee? resultat;
      for (var i = 0; i < minutes; i++) {
        resultat ??= d.ajouter(
          minute(t(depart + i), pas, variation: variation),
        );
      }
      for (var i = 0; i < 3; i++) {
        resultat ??= d.ajouter(minute(t(depart + minutes + i), 0));
      }
      return resultat;
    }

    test('4 min de marche → activité marche', () {
      final p = marcher(DetecteurActiviteAuto(), 4, 100)!;
      expect(p.cleType, 'marche');
      expect(p.pas, 400);
      expect(p.dureeActive, const Duration(minutes: 4));
      expect(p.debut, t(0));
      expect(p.fin, t(4));
      expect(p.intensite, Intensite.moyenne); // sans accéléromètre
    });

    test('3 min exactement : pas assez long (il faut PLUS de 3 min)', () {
      expect(marcher(DetecteurActiviteAuto(), 3, 100), isNull);
    });

    test('course : cadence ≥ 140, ou ≥ 120 avec une intensité forte', () {
      expect(marcher(DetecteurActiviteAuto(), 5, 160)!.cleType, 'course');
      expect(
        marcher(DetecteurActiviteAuto(), 5, 125, variation: 3.5)!.cleType,
        'course',
      );
      expect(
        marcher(DetecteurActiviteAuto(), 5, 125, variation: 2)!.cleType,
        'marche',
      );
    });

    test('peu de pas (rangement, bureau) : rien', () {
      expect(marcher(DetecteurActiviteAuto(), 10, 30), isNull);
    });

    test('une courte pause (feu rouge) ne coupe pas la marche', () {
      final d = DetecteurActiviteAuto();
      for (var i = 0; i < 2; i++) {
        expect(d.ajouter(minute(t(i), 100)), isNull);
      }
      expect(d.ajouter(minute(t(2), 0)), isNull); // 1 min d'arrêt
      final p = marcher(d, 2, 100, depart: 3)!;
      expect(p.dureeActive, const Duration(minutes: 4));
      expect(p.pas, 400);
      expect(p.debut, t(0));
    });

    test('intensité calculée avec l’accéléromètre', () {
      expect(
        marcher(DetecteurActiviteAuto(), 5, 100, variation: 0.5)!.intensite,
        Intensite.faible,
      );
      expect(
        marcher(DetecteurActiviteAuto(), 5, 150, variation: 4)!.intensite,
        Intensite.forte,
      );
    });

    test('anti-doublon : rien pendant une séance en direct', () {
      final d = DetecteurActiviteAuto();
      d.ajouter(minute(t(0), 100));
      d.ajouter(minute(t(1), 100));
      // La séance commence : la marche en cours est oubliée.
      for (var i = 2; i < 30; i++) {
        expect(d.ajouter(minute(t(i), 150), seanceEnCours: true), isNull);
      }
      expect(d.periodeEnCours, isFalse);
      expect(d.ajouter(minute(t(30), 0)), isNull);
      expect(d.ajouter(minute(t(31), 0)), isNull);
    });

    test('arrêt du service : la marche en cours est terminée', () {
      final d = DetecteurActiviteAuto();
      for (var i = 0; i < 5; i++) {
        d.ajouter(minute(t(i), 100));
      }
      expect(d.terminer()!.pas, 500);
      expect(d.terminer(), isNull);
    });
  });

  // ===========================================================================
  // Enregistrement d'une activité détectée (anti-doublon en base)
  // ===========================================================================
  group('EnregistreurActiviteAuto', () {
    sqfliteFfiInit();
    late Database db;
    late ActivityRepository activites;
    late EnregistreurActiviteAuto enregistreur;
    const membre = MembreSuivi(id: 1, poidsKg: 60, tailleCm: 165);
    final periode = PeriodeDetectee(
      cleType: 'course',
      debut: DateTime(2026, 12, 16, 18),
      fin: DateTime(2026, 12, 16, 18, 21),
      dureeActive: const Duration(minutes: 20),
      pas: 3200,
      intensite: Intensite.forte,
    );

    setUp(() async {
      db = await DatabaseHelper.ouvrir(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      final helper = DatabaseHelper.pourTests(db);
      activites = ActivityRepository(databaseHelper: helper);
      enregistreur = EnregistreurActiviteAuto(
        activites: activites,
        calories: CaloriesService(
          api: CaloriesApiService(cles: SansCle()),
          cache: CaloriesCacheRepository(databaseHelper: helper),
        ),
      );
    });
    tearDown(() => db.close());

    test(
      'crée une activité capteur avec pas, durée, distance et calories',
      () async {
        final a = (await enregistreur.enregistrer(periode, membre))!;
        expect(a.id, isNotNull);
        expect(a.type, 'course');
        expect(a.source, 'capteur');
        expect(a.pas, 3200);
        expect(a.dureeActiveSecondes, 20 * 60);
        expect(a.description, EnregistreurActiviteAuto.description);
        // Sans clé API : formule MET, 9,8 × 60 kg × 1/3 h = 196 kcal.
        expect(a.calories, 196);
        // 3 200 pas × 1,65 m × 0,65 = 3,43 km
        expect(a.distanceKm, closeTo(3.432, 0.001));
        expect((await activites.getAll()).length, 1);
      },
    );

    test(
      'anti-doublon : créneau déjà occupé (séance, saisie) → rien',
      () async {
        await activites.create(
          Activity(
            memberId: 1,
            type: 'course',
            debut: DateTime(2026, 12, 16, 18, 10),
            fin: DateTime(2026, 12, 16, 18, 40),
            source: 'capteur',
          ),
        );
        expect(await enregistreur.enregistrer(periode, membre), isNull);
        expect((await activites.getAll()).length, 1);
      },
    );

    test('activité juste avant (sans chevauchement) : enregistrée', () async {
      await activites.create(
        Activity(
          memberId: 1,
          type: 'marche',
          debut: DateTime(2026, 12, 16, 17, 30),
          fin: DateTime(2026, 12, 16, 18),
        ),
      );
      expect(await enregistreur.enregistrer(periode, membre), isNotNull);
      expect((await activites.getAll()).length, 2);
    });
  });

  // ===========================================================================
  // Règles des notifications
  // ===========================================================================
  group('ReglesNotifications', () {
    test('objectif atteint : une fois par jour POUR CHAQUE objectif', () {
      bool atteint(int pas, int objectif, Set<int> deja) =>
          ReglesNotifications.objectifAtteint(
            pas: pas,
            objectif: objectif,
            objectifsDejaNotifies: deja,
          );
      expect(atteint(8000, 8000, {}), isTrue);
      expect(atteint(7999, 8000, {}), isFalse);
      expect(atteint(9500, 8000, {8000}), isFalse); // déjà envoyé
      // Objectif changé dans la journée puis atteint : ça repart.
      expect(atteint(2800, 2750, {100}), isTrue);
      expect(atteint(2800, 2750, {100, 2750}), isFalse);
    });

    test('rappel du soir : heure PASSÉE (minute exacte non requise), '
        'pas encore envoyé, moins de 50 %', () {
      bool rappel(int h, int m, {int pas = 1374, bool deja = false}) =>
          ReglesNotifications.rappelDuSoir(
            maintenant: DateTime(2026, 12, 17, h, m),
            minutesRappel: 12 * 60 + 16,
            pas: pas,
            objectif: 2750,
            dejaEnvoyeAujourdhui: deja,
          );
      expect(rappel(12, 15), isFalse); // pas encore l'heure
      expect(rappel(12, 16), isTrue); // 1 374 < 1 375 (49,96 %)
      expect(rappel(12, 19), isTrue); // minute 12:16 manquée : part quand même
      expect(rappel(12, 19, deja: true), isFalse); // une fois par jour
      expect(rappel(12, 19, pas: 1375), isFalse); // 50 % exactement
    });

    test('« Bougez un peu » : 2 h sans mouvement entre 8 h et 21 h', () {
      bool bougez(int h, int m, {DateTime? mouvement, DateTime? rappel}) =>
          ReglesNotifications.bougezUnPeu(
            maintenant: DateTime(2026, 12, 16, h, m),
            dernierMouvement: mouvement,
            dernierRappel: rappel,
          );
      final hier = DateTime(2026, 12, 15, 23);
      // Après une nuit sans bouger : pas de rappel dès 8 h…
      expect(bougez(8, 0, mouvement: hier), isFalse);
      expect(bougez(9, 59, mouvement: hier), isFalse);
      // … mais à 10 h (2 h depuis 8 h).
      expect(bougez(10, 0, mouvement: hier), isTrue);

      final mouvement = DateTime(2026, 12, 16, 13);
      expect(bougez(14, 59, mouvement: mouvement), isFalse);
      expect(bougez(15, 0, mouvement: mouvement), isTrue);

      // Un rappel à 15 h : le suivant pas avant 17 h.
      final rappel = DateTime(2026, 12, 16, 15);
      expect(bougez(16, 0, mouvement: mouvement, rappel: rappel), isFalse);
      expect(bougez(17, 0, mouvement: mouvement, rappel: rappel), isTrue);

      // Hors de la journée : jamais.
      expect(bougez(21, 0, mouvement: hier), isFalse);
      expect(bougez(7, 59, mouvement: hier), isFalse);
    });

    test('scénario du Galaxy A04 (17/12) : objectif changé puis rappel', () {
      const reglages = ReglagesActivite(minutesRappelSoir: 12 * 60 + 16);
      final mouvement = DateTime(2026, 12, 17, 12, 13);
      Set<TypeNotification> envoyer(
        int h,
        int m,
        int pas,
        int objectif,
        EtatNotifications etat,
      ) => ReglesNotifications.aEnvoyer(
        reglages: reglages,
        maintenant: DateTime(2026, 12, 17, h, m),
        pas: pas,
        objectif: objectif,
        etat: etat,
      );

      // 11:35 : objectif de 100 pas atteint.
      expect(
        envoyer(
          11,
          35,
          120,
          100,
          EtatNotifications(dernierMouvement: mouvement),
        ),
        {TypeNotification.objectif},
      );
      // 12:16 : objectif passé à 2 750, 1 374 pas → rappel (et pas de
      // nouvel « objectif atteint »).
      final apres = EtatNotifications(
        objectifsNotifies: {100},
        dernierMouvement: mouvement,
      );
      expect(envoyer(12, 16, 1374, 2750, apres), {TypeNotification.rappelSoir});
      // Plus tard, 2 750 atteint : nouvelle notification d'objectif.
      expect(
        envoyer(
          17,
          0,
          2800,
          2750,
          EtatNotifications(
            objectifsNotifies: {100},
            rappelSoirEnvoye: true,
            dernierMouvement: DateTime(2026, 12, 17, 16, 59),
          ),
        ),
        {TypeNotification.objectif},
      );
    });

    test('objectif réglé SOUS les pas déjà faits : notification', () {
      // Galaxy A04, 17/12 : 1 576 pas, objectif passé à 1 560 (100 et
      // 2 750 déjà notifiés plus tôt).
      expect(
        ReglesNotifications.aEnvoyer(
          reglages: const ReglagesActivite(minutesRappelSoir: 13 * 60 + 17),
          maintenant: DateTime(2026, 12, 17, 13, 54),
          pas: 1576,
          objectif: 1560,
          etat: EtatNotifications(
            objectifsNotifies: {100, 2750},
            rappelSoirEnvoye: true,
            dernierMouvement: DateTime(2026, 12, 17, 13, 18),
          ),
        ),
        {TypeNotification.objectif},
      );
      // La minute suivante : plus rien (déjà notifié pour 1 560).
      expect(
        ReglesNotifications.aEnvoyer(
          reglages: const ReglagesActivite(minutesRappelSoir: 13 * 60 + 17),
          maintenant: DateTime(2026, 12, 17, 13, 55),
          pas: 1576,
          objectif: 1560,
          etat: EtatNotifications(
            objectifsNotifies: {100, 2750, 1560},
            rappelSoirEnvoye: true,
            dernierMouvement: DateTime(2026, 12, 17, 13, 18),
          ),
        ),
        isEmpty,
      );
    });

    test('notification désactivée dans les Réglages : jamais envoyée', () {
      const tout = ReglagesActivite(minutesRappelSoir: 12 * 60);
      final etat = EtatNotifications(dernierMouvement: DateTime(2026, 12, 17));
      Set<TypeNotification> envoyer(ReglagesActivite r) =>
          ReglesNotifications.aEnvoyer(
            reglages: r,
            maintenant: DateTime(2026, 12, 17, 15),
            pas: 0,
            objectif: 0,
            etat: etat,
          );
      // Objectif 0 : pas d'« objectif atteint » ni de rappel ; reste Bougez.
      expect(envoyer(tout), {TypeNotification.bougez});
      expect(envoyer(tout.copyWith(notifBougez: false)), isEmpty);

      final avecObjectif = ReglesNotifications.aEnvoyer(
        reglages: tout.copyWith(notifObjectif: false, notifRappelSoir: false),
        maintenant: DateTime(2026, 12, 17, 15),
        pas: 100,
        objectif: 8000,
        etat: etat,
      );
      expect(avecObjectif, {TypeNotification.bougez});
    });

    test('mouvement : 20 pas ou intensité au moins moyenne', () {
      expect(ReglesNotifications.estUnMouvement(pas: 20), isTrue);
      expect(ReglesNotifications.estUnMouvement(pas: 5), isFalse);
      expect(
        ReglesNotifications.estUnMouvement(pas: 0, variation: 1.2),
        isTrue,
      );
    });
  });

  // ===========================================================================
  // Préférences (shared_preferences en mémoire)
  // ===========================================================================
  group('PreferencesActivite', () {
    late PreferencesActivite prefs;
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      prefs = PreferencesActivite();
    });

    test('réglages par défaut puis enregistrés', () async {
      final defaut = await prefs.lireReglages();
      expect(defaut.suiviArrierePlan, isFalse); // activé par l'utilisateur
      expect(
        defaut.podometre && defaut.accelerometre && defaut.barometre,
        isTrue,
      );
      expect(defaut.minutesRappelSoir, 20 * 60);

      await prefs.enregistrerReglages(
        defaut.copyWith(barometre: false, minutesRappelSoir: 21 * 60 + 30),
      );
      final relus = await prefs.lireReglages();
      expect(relus.barometre, isFalse);
      expect(relus.podometre, isTrue);
      expect(relus.minutesRappelSoir, 21 * 60 + 30);
    });

    test(
      'pas passifs : seulement pour le membre qui porte le téléphone',
      () async {
        await prefs.enregistrerMembreSuivi(
          const MembreSuivi(id: 2, poidsKg: 70),
        );
        await prefs.enregistrerPasPassifs(DateTime(2026, 12, 16, 18), 6400);
        expect(await prefs.pasPassifs(2, DateTime(2026, 12, 16)), 6400);
        expect(await prefs.pasPassifs(1, DateTime(2026, 12, 16)), isNull);
        expect(await prefs.pasPassifs(2, DateTime(2026, 12, 15)), isNull);
      },
    );

    test('historique limité à 31 jours', () async {
      await prefs.enregistrerMembreSuivi(const MembreSuivi(id: 1));
      for (var i = 0; i < 40; i++) {
        await prefs.enregistrerPasPassifs(DateTime(2026, 11, 1 + i), i);
      }
      expect(await prefs.pasPassifs(1, DateTime(2026, 11, 1)), isNull);
      expect(await prefs.pasPassifs(1, DateTime(2026, 11, 10)), 9);
      expect(await prefs.pasPassifs(1, DateTime(2026, 12, 10)), 39);
    });

    test('séance en cours : oubliée après 6 h (application arrêtée)', () async {
      final debut = DateTime(2026, 12, 16, 10);
      await prefs.signalerSeance(enCours: true, instant: debut);
      expect(
        await prefs.seanceEnCours(debut.add(const Duration(hours: 1))),
        isTrue,
      );
      expect(
        await prefs.seanceEnCours(debut.add(const Duration(hours: 7))),
        isFalse,
      );
      await prefs.signalerSeance(enCours: false);
      expect(await prefs.seanceEnCours(debut), isFalse);
    });

    test('notifications : état du jour (objectifs notifiés, rappel)', () async {
      final jour = DateTime(2026, 12, 17, 11, 35);
      expect(await prefs.objectifsNotifies(jour), isEmpty);
      await prefs.marquerObjectifNotifie(jour, 100);
      await prefs.marquerObjectifNotifie(
        jour.add(const Duration(hours: 1)),
        2750,
      );
      expect(await prefs.objectifsNotifies(DateTime(2026, 12, 17, 22)), {
        100,
        2750,
      });
      // Le lendemain, on repart de zéro.
      expect(await prefs.objectifsNotifies(DateTime(2026, 12, 18, 8)), isEmpty);

      expect(await prefs.rappelSoirEnvoye(jour), isFalse);
      await prefs.marquerRappelSoirEnvoye(jour);
      final etat = await prefs.lireEtatNotifications(
        DateTime(2026, 12, 17, 20),
      );
      expect(etat.rappelSoirEnvoye, isTrue);
      expect(etat.objectifsNotifies, {100, 2750});
      expect(
        (await prefs.lireEtatNotifications(DateTime(2026, 12, 18)))
            .rappelSoirEnvoye,
        isFalse,
      );
    });

    test(
      'ReglagesViewModel : membre par défaut recopié pour le service',
      () async {
        sqfliteFfiInit();
        final db = await DatabaseHelper.ouvrir(
          inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        );
        var demarrages = 0;
        final vm = ReglagesViewModel(
          preferences: prefs,
          memberReader: MemberReader(
            databaseHelper: DatabaseHelper.pourTests(db),
          ),
          demarrerSuivi: () async {
            demarrages++;
            return true;
          },
          arreterSuivi: () async {},
          prevenirService: () {},
        );
        await vm.charger();
        expect(vm.membreSuiviId, 1);
        final suivi = (await prefs.lireMembreSuivi())!;
        expect(suivi.poidsKg, 60); // membre « Test » de la base
        expect(suivi.tailleCm, 165);
        expect(demarrages, 0); // suivi pas encore activé

        await vm.activerSuivi(true);
        expect(demarrages, 1);
        expect((await prefs.lireReglages()).suiviArrierePlan, isTrue);

        // Retour dans l'application : le suivi activé est relancé (sans
        // effet s'il tourne déjà).
        await vm.verifierSuivi();
        expect(demarrages, 2);
        // Suivi coupé : plus de relance.
        await vm.activerSuivi(false);
        await vm.verifierSuivi();
        expect(demarrages, 2);
        await db.close();
      },
    );
  });

  // ===========================================================================
  // Objectifs et Bilans : max(pas passifs, pas des activités)
  // ===========================================================================
  group('Objectifs et Bilans sans double comptage', () {
    sqfliteFfiInit();
    late Database db;
    late DatabaseHelper helper;
    final aujourdhui = jourSansHeure(DateTime.now());

    setUp(() async {
      db = await DatabaseHelper.ouvrir(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      helper = DatabaseHelper.pourTests(db);
      // Une marche de 2 500 pas aujourd'hui.
      await ActivityRepository(databaseHelper: helper).create(
        Activity(
          memberId: 1,
          type: 'marche',
          debut: aujourdhui.add(const Duration(hours: 9)),
          fin: aujourdhui.add(const Duration(hours: 9, minutes: 25)),
          pas: 2500,
          calories: 90,
        ),
      );
    });
    tearDown(() => db.close());

    Future<int> pasObjectifs(int? passifs) async {
      final vm = GoalViewModel(
        activityRepository: ActivityRepository(databaseHelper: helper),
        memberReader: MemberReader(databaseHelper: helper),
        goalRepository: ActivityGoalRepository(databaseHelper: helper),
        pasPassifs: FauxPasPassifs({aujourdhui: ?passifs}),
      );
      await vm.charger();
      return vm.progression(1).pas;
    }

    test('Objectifs : 6 000 pas passifs comprennent la marche', () async {
      expect(await pasObjectifs(6000), 6000); // et non 8 500
      expect(await pasObjectifs(1000), 2500); // podomètre coupé une partie
      expect(await pasObjectifs(null), 2500); // pas de suivi
    });

    test('Bilan : mêmes pas, et la veille avec seulement des pas passifs '
        'compte pour la règle des 3 jours', () async {
      final hier = DateTime(
        aujourdhui.year,
        aujourdhui.month,
        aujourdhui.day - 1,
      );
      final avantHier = DateTime(
        aujourdhui.year,
        aujourdhui.month,
        aujourdhui.day - 2,
      );
      final service = DailyReportService(
        activityRepository: ActivityRepository(databaseHelper: helper),
        memberReader: MemberReader(databaseHelper: helper),
        goalRepository: ActivityGoalRepository(databaseHelper: helper),
        reportRepository: DailyReportRepository(databaseHelper: helper),
        pasPassifs: FauxPasPassifs({
          aujourdhui: 3000,
          hier: 3500,
          avantHier: 2000,
        }),
      );
      final bilan = await service.genererBilan(
        memberId: 1,
        date: aujourdhui,
        sourceCalories: const SaisieManuelleCalories(1800),
      );
      expect(bilan.pas, 3000);
      // 3 jours sous 4 000 pas (grâce aux pas passifs) : conseil de marche.
      expect(
        bilan.recommandations.any((r) => r.toLowerCase().contains('march')),
        isTrue,
      );
    });
  });
}
