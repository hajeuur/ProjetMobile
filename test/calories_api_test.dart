import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panier_malin/core/database_helper.dart';
import 'package:panier_malin/features/activite/models/activity_type.dart';
import 'package:panier_malin/features/activite/repositories/calories_cache_repository.dart';
import 'package:panier_malin/features/activite/services/api_key_store.dart';
import 'package:panier_malin/features/activite/services/calories_api_service.dart';
import 'package:panier_malin/features/activite/services/calories_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fausse clé en mémoire (pas de stockage sécurisé dans les tests).
class FausseCle implements ApiKeyStore {
  FausseCle([this.valeur]);
  String? valeur;
  @override
  Future<String?> lire() async => valeur;
  @override
  Future<void> ecrire(String cle) async => valeur = cle;
  @override
  Future<void> effacer() async => valeur = null;
}

/// Réponse type de l'API (format de la documentation).
String reponseApi(num kcalParHeure, {String nom = 'Walking 3.0 mph'}) =>
    jsonEncode([
      {
        'name': nom,
        'calories_per_hour': kcalParHeure,
        'duration_minutes': 60,
        'total_calories': kcalParHeure,
      },
      {
        'name': 'Autre résultat',
        'calories_per_hour': 999,
        'duration_minutes': 60,
        'total_calories': 999,
      },
    ]);

/// Un faux client HTTP qui compte les appels et garde la dernière requête.
class FauxServeur {
  FauxServeur(this.repondre);
  final Future<http.Response> Function(http.Request requete) repondre;
  int appels = 0;
  http.Request? derniere;

  late final MockClient client = MockClient((requete) {
    appels++;
    derniere = requete;
    return repondre(requete);
  });
}

void main() {
  // ===========================================================================
  // Client HTTP de l'API Ninjas
  // ===========================================================================
  group('CaloriesApiService', () {
    Future<ReponseApiCalories> appeler(
      FauxServeur serveur, {
      String? cle = 'cle-test',
      double poidsKg = 70,
      Duration delai = const Duration(seconds: 8),
    }) => CaloriesApiService(
      client: serveur.client,
      cles: FausseCle(cle),
      delaiMax: delai,
    ).kcalParHeure(terme: 'walking', poidsKg: poidsKg);

    Future<ErreurApi> erreurDe(Future<Object?> appel) async {
      try {
        await appel;
      } on ApiCaloriesException catch (e) {
        return e.erreur;
      }
      fail('Une ApiCaloriesException était attendue');
    }

    test('succès : paramètres, en-tête et premier résultat', () async {
      final serveur = FauxServeur(
        (_) async => http.Response(reponseApi(280), 200),
      );
      final reponse = await appeler(serveur);

      expect(reponse.kcalParHeure, 280);
      expect(reponse.nom, 'Walking 3.0 mph'); // le meilleur résultat
      final requete = serveur.derniere!;
      expect(requete.method, 'GET');
      expect(requete.url.host, 'api.api-ninjas.com');
      expect(requete.url.path, '/v1/caloriesburned');
      expect(requete.url.queryParameters['activity'], 'walking');
      // 70 kg × 2,20462 = 154,3 → 154 livres
      expect(requete.url.queryParameters['weight'], '154');
      expect(requete.url.queryParameters['duration'], '60');
      expect(requete.headers['X-Api-Key'], 'cle-test');
    });

    test('poids converti en livres et limité à 50–500', () {
      expect(CaloriesApiService.kgEnLivres(60), 132);
      expect(CaloriesApiService.kgEnLivres(15), 50);
      expect(CaloriesApiService.kgEnLivres(300), 500);
    });

    test('pas de clé → erreur, et aucun appel réseau', () async {
      final serveur = FauxServeur((_) async => http.Response('[]', 200));
      expect(await erreurDe(appeler(serveur, cle: null)), ErreurApi.pasDeCle);
      expect(serveur.appels, 0);
    });

    test('codes d’erreur HTTP', () async {
      Future<ErreurApi> avecCode(int code, [String corps = '']) => erreurDe(
        appeler(FauxServeur((_) async => http.Response(corps, code))),
      );
      expect(await avecCode(401), ErreurApi.cleRefusee);
      expect(await avecCode(403), ErreurApi.cleRefusee);
      expect(await avecCode(429), ErreurApi.quotaAtteint);
      expect(await avecCode(500), ErreurApi.erreurServeur);
      expect(
        await avecCode(400, '{"error": "Invalid weight"}'),
        ErreurApi.requeteInvalide,
      );
    });

    test('message d’erreur de l’API repris dans le détail', () async {
      try {
        await appeler(
          FauxServeur(
            (_) async => http.Response('{"error": "Invalid weight"}', 400),
          ),
        );
        fail('erreur attendue');
      } on ApiCaloriesException catch (e) {
        expect(e.detail, 'Invalid weight');
      }
    });

    test('activité inconnue (tableau vide)', () async {
      final serveur = FauxServeur((_) async => http.Response('[]', 200));
      expect(await erreurDe(appeler(serveur)), ErreurApi.activiteInconnue);
    });

    test('réponse illisible', () async {
      for (final corps in ['<html>', '{"a": 1}', '[{"name": "x"}]']) {
        final serveur = FauxServeur((_) async => http.Response(corps, 200));
        expect(await erreurDe(appeler(serveur)), ErreurApi.reponseInvalide);
      }
    });

    test('hors ligne (pas de réseau)', () async {
      final sansReseau = FauxServeur(
        (_) => Future.error(const SocketException('Failed host lookup')),
      );
      expect(await erreurDe(appeler(sansReseau)), ErreurApi.horsLigne);

      final connexionCoupee = FauxServeur(
        (_) => Future.error(http.ClientException('Connection closed')),
      );
      expect(await erreurDe(appeler(connexionCoupee)), ErreurApi.horsLigne);
    });

    test('délai dépassé', () async {
      final lent = FauxServeur((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return http.Response(reponseApi(280), 200);
      });
      expect(
        await erreurDe(appeler(lent, delai: const Duration(milliseconds: 50))),
        ErreurApi.delaiDepasse,
      );
    });
  });

  // ===========================================================================
  // Choix de la source : cache → API → formule MET
  // ===========================================================================
  group('CaloriesService', () {
    sqfliteFfiInit();
    late Database db;
    late CaloriesCacheRepository cache;
    var maintenant = DateTime(2026, 12, 21, 10);
    final marche = ActivityType.depuisCle('marche'); // MET 3,5, « walking »

    setUp(() async {
      db = await DatabaseHelper.ouvrir(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      cache = CaloriesCacheRepository(
        databaseHelper: DatabaseHelper.pourTests(db),
      );
      maintenant = DateTime(2026, 12, 21, 10);
    });
    tearDown(() => db.close());

    CaloriesService service(FauxServeur serveur, {String? cle = 'cle'}) =>
        CaloriesService(
          api: CaloriesApiService(client: serveur.client, cles: FausseCle(cle)),
          cache: cache,
          horloge: () => maintenant,
        );

    test('API → mise en cache → 2e appel servi par le cache', () async {
      final serveur = FauxServeur(
        (_) async => http.Response(reponseApi(280), 200),
      );
      final calories = service(serveur);

      final premier = await calories.taux(marche, 60);
      expect(premier.source, SourceCalories.api);
      expect(premier.kcalParHeure, 280);
      expect(premier.message, isNull);
      expect(await cache.compter(), 1);

      final second = await calories.taux(marche, 60.4); // arrondi à 60 kg
      expect(second.source, SourceCalories.cache);
      expect(second.kcalParHeure, 280);
      expect(serveur.appels, 1); // pas de 2e appel réseau
    });

    test(
      'cache de moins de 30 jours : utilisé même sans clé ni réseau',
      () async {
        await cache.enregistrer(
          EntreeCacheCalories(
            terme: 'walking',
            poidsKg: 60,
            kcalParHeure: 250,
            dateMaj: maintenant.subtract(const Duration(days: 29)),
          ),
        );
        final serveur = FauxServeur(
          (_) => Future.error(const SocketException('hors ligne')),
        );
        final taux = await service(serveur, cle: null).taux(marche, 60);
        expect(taux.source, SourceCalories.cache);
        expect(taux.kcalParHeure, 250);
        expect(serveur.appels, 0);
      },
    );

    test(
      'cache de plus de 30 jours : redemandé à l’API et mis à jour',
      () async {
        await cache.enregistrer(
          EntreeCacheCalories(
            terme: 'walking',
            poidsKg: 60,
            kcalParHeure: 250,
            dateMaj: maintenant.subtract(const Duration(days: 31)),
          ),
        );
        final serveur = FauxServeur(
          (_) async => http.Response(reponseApi(290), 200),
        );
        final taux = await service(serveur).taux(marche, 60);
        expect(taux.source, SourceCalories.api);
        expect(taux.kcalParHeure, 290);
        final entree = await cache.lire('walking', 60);
        expect(entree!.kcalParHeure, 290);
        expect(entree.dateMaj, maintenant);
        expect(await cache.compter(), 1); // remplacée, pas dupliquée
      },
    );

    test('hors ligne → formule MET avec message discret', () async {
      final serveur = FauxServeur(
        (_) => Future.error(const SocketException('hors ligne')),
      );
      final taux = await service(serveur).taux(marche, 60);
      expect(taux.source, SourceCalories.met);
      expect(taux.kcalParHeure, 3.5 * 60); // MET × poids
      expect(taux.message, 'hors ligne');
      expect(taux.texteSource, 'Source : Estimation MET — hors ligne');
      expect(await cache.compter(), 0); // rien en cache
    });

    test(
      'erreur de l’API (clé refusée) → formule MET, jamais d’exception',
      () async {
        final serveur = FauxServeur((_) async => http.Response('', 401));
        final taux = await service(serveur).taux(marche, 60);
        expect(taux.source, SourceCalories.met);
        expect(taux.message, 'clé API refusée');
      },
    );

    test('pas de clé → formule MET, sans appel réseau', () async {
      final serveur = FauxServeur(
        (_) async => http.Response(reponseApi(280), 200),
      );
      final taux = await service(serveur, cle: null).taux(marche, 60);
      expect(taux.source, SourceCalories.met);
      expect(taux.message, 'pas de clé API');
      expect(taux.texteSource, 'Source : Estimation MET — pas de clé API');
      expect(serveur.appels, 0);
    });

    test('activité sans terme anglais (Autre) → MET directement', () async {
      final serveur = FauxServeur(
        (_) async => http.Response(reponseApi(280), 200),
      );
      final autre = ActivityType.depuisCle('autre'); // MET 4
      final taux = await service(serveur).taux(autre, 60);
      expect(taux.source, SourceCalories.met);
      expect(taux.kcalParHeure, 240);
      expect(taux.message, isNull);
      expect(serveur.appels, 0);
    });

    test('poids différent → autre entrée de cache', () async {
      final serveur = FauxServeur(
        (_) async => http.Response(reponseApi(280), 200),
      );
      final calories = service(serveur);
      await calories.taux(marche, 60);
      await calories.taux(marche, 80);
      expect(serveur.appels, 2);
      expect(await cache.compter(), 2);
    });
  });

  // ===========================================================================
  // Calcul des calories à partir d'un taux
  // ===========================================================================
  group('TauxCalorique.calories', () {
    const taux = TauxCalorique(kcalParHeure: 438, source: SourceCalories.api);

    test('kcal/h × intensité × durée (activité avec intensité)', () {
      // Tennis forte, 30 min : 438 × 1,25 × 0,5 = 273,75 → 274
      expect(
        taux.calories(
          type: ActivityType.depuisCle('tennis'),
          intensite: Intensite.forte,
          duree: const Duration(minutes: 30),
        ),
        274,
      );
    });

    test('sans champ intensité : coefficient ignoré', () {
      // Marche « forte », 30 min : 438 × 0,5 = 219
      expect(
        taux.calories(
          type: ActivityType.depuisCle('marche'),
          intensite: Intensite.forte,
          duree: const Duration(minutes: 30),
        ),
        219,
      );
    });

    test('MET hors ligne = même résultat que l’ancienne formule', () {
      // Marche, 60 kg, 30 min : 3,5 × 60 × 0,5 = 105
      expect(
        CaloriesService.tauxMet(ActivityType.depuisCle('marche'), 60).calories(
          type: ActivityType.depuisCle('marche'),
          intensite: Intensite.moyenne,
          duree: const Duration(minutes: 30),
        ),
        105,
      );
    });
  });
}
