import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/recipes_module.dart';
import 'package:panier_malin/features/users/data/user_repository.dart';
import 'package:panier_malin/features/users/logic/panier_captcha.dart';
import 'package:panier_malin/features/users/logic/password_hasher.dart';
import 'package:panier_malin/features/users/services/auth_service.dart';
import 'package:panier_malin/features/users/services/captcha_verifier.dart';
import 'package:panier_malin/features/users/services/session_storage.dart';
import 'package:panier_malin/features/users/users_module.dart';
import 'package:panier_malin/features/users/viewmodels/auth_view_model.dart';
import 'package:panier_malin/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

List<String> _matchingIdsFor(CaptchaChallenge challenge) {
  final ids = <String>[];
  for (final entry in challenge.requirements.entries) {
    final matching = challenge.gridItems
        .where((item) => item.category == entry.key)
        .take(entry.value)
        .map((item) => item.id);
    ids.addAll(matching);
  }
  return ids;
}

List<String> _visibleMatchingNamesFromInstruction(
  WidgetTester tester,
  String instruction,
) {
  final selected = <String>[];
  for (final cat in CaptchaFoodCategory.values) {
    final pattern = RegExp(
      '(\\d+)\\s+(?:${RegExp.escape(cat.plural)}|${RegExp.escape(cat.singular)})',
    );
    final match = pattern.firstMatch(instruction);
    if (match == null) continue;
    final needed = int.parse(match.group(1)!);
    var foundCount = 0;
    for (final item in PanierCaptchaGenerator.catalog.where((i) => i.category == cat)) {
      if (foundCount >= needed) break;
      if (find.text(item.name).evaluate().isNotEmpty) {
        selected.add(item.name);
        foundCount++;
      }
    }
    expect(foundCount, needed);
  }
  return selected;
}

Future<void> _pumpUntilSettled(WidgetTester tester) async {
  for (var i = 0; i < 60; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await tester.pump();
    if (i >= 3 && find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      break;
    }
  }
}

Future<void> solveCaptchaDialog(WidgetTester tester) async {
  await tester.runAsync(() async {
    await tester.tap(find.text('Je ne suis pas un robot'));
    await _pumpUntilSettled(tester);
  });
  await tester.pumpAndSettle();

  final instructionFinder = find.byWidgetPredicate(
    (w) => w is Text && (w.data?.startsWith('Mettez ') ?? false),
  );
  expect(instructionFinder, findsOneWidget);
  final instruction = (tester.widget<Text>(instructionFinder)).data!;

  var picked = 0;
  for (final cat in CaptchaFoodCategory.values) {
    final pattern = RegExp(
      '(\\d+)\\s+(?:${RegExp.escape(cat.plural)}|${RegExp.escape(cat.singular)})',
    );
    final match = pattern.firstMatch(instruction);
    if (match == null) continue;
    final needed = int.parse(match.group(1)!);
    var catPicked = 0;
    for (final item in PanierCaptchaGenerator.catalog.where((i) => i.category == cat)) {
      if (catPicked >= needed) break;
      final tile = find.text(item.name);
      if (tile.evaluate().isNotEmpty) {
        await tester.tap(tile.first);
        await tester.pump();
        catPicked++;
        picked++;
      }
    }
    expect(catPicked, needed);
  }
  expect(picked, greaterThan(0));

  await tester.runAsync(() async {
    await tester.tap(find.widgetWithText(FilledButton, 'Valider'));
    await _pumpUntilSettled(tester);
  });
  await tester.pumpAndSettle();
}

void main() {
  sqfliteFfiInit();

  group('PanierCaptchaGenerator (pur Dart)', () {
    test('génère des défis toujours résolvables et variés sur 100 tirages', () {
      var now = DateTime(2026, 6, 1, 10, 0);
      final instructions = <String>{};
      final orders = <String>{};

      for (var seed = 0; seed < 100; seed++) {
        final gen = PanierCaptchaGenerator(
          random: Random(seed),
          clock: () => now,
        );
        final challenge = gen.generate();

        expect(challenge.gridItems.length, 9);
        expect(
          challenge.gridItems.map((e) => e.id).toSet().length,
          9,
          reason: 'Chaque case doit contenir un aliment distinct.',
        );
        expect(challenge.isSolvable, isTrue);
        expect(challenge.expiresAt, now.add(const Duration(seconds: 30)));
        expect(challenge.matchesSelection(_matchingIdsFor(challenge)), isTrue);

        instructions.add(challenge.instruction);
        orders.add(challenge.gridItems.map((e) => e.id).join(','));
        now = now.add(const Duration(seconds: 1));
      }

      expect(instructions.length, greaterThan(5));
      expect(orders.length, greaterThan(50));
    });
  });

  group('LocalPanierCaptchaVerifier', () {
    test('bonne réponse produit un jeton à usage unique', () async {
      var now = DateTime(2026, 6, 1, 12, 0);
      final verifier = LocalPanierCaptchaVerifier(
        random: Random(7),
        clock: () => now,
      );

      final challenge = await verifier.generateChallenge();
      final result = await verifier.verifySelection(
        challengeId: challenge.id,
        selectedItemIds: _matchingIdsFor(challenge),
      );

      expect(result.isVerified, isTrue);
      expect(result.token, isNotNull);
      expect(await verifier.consumeToken(result.token!), isTrue);
      expect(await verifier.consumeToken(result.token!), isFalse);
    });

    test('mauvaise réponse échoue et invalide le défi courant', () async {
      var now = DateTime(2026, 6, 1, 12, 0);
      final verifier = LocalPanierCaptchaVerifier(
        random: Random(11),
        clock: () => now,
      );

      final challenge = await verifier.generateChallenge();
      final wrong = await verifier.verifySelection(
        challengeId: challenge.id,
        selectedItemIds: const [],
      );

      expect(wrong.isVerified, isFalse);
      expect(wrong.status, CaptchaCheckStatus.wrongSelection);
      expect(wrong.remainingAttemptsBeforeCooldown, 2);

      // Le même défi ne peut pas être rejoué.
      final replay = await verifier.verifySelection(
        challengeId: challenge.id,
        selectedItemIds: _matchingIdsFor(challenge),
      );
      expect(replay.isVerified, isFalse);
      expect(replay.status, CaptchaCheckStatus.challengeNotFound);
    });

    test('expiration après 30 secondes refuse même une sélection exacte', () async {
      var now = DateTime(2026, 6, 1, 12, 0);
      final verifier = LocalPanierCaptchaVerifier(
        random: Random(19),
        clock: () => now,
      );

      final challenge = await verifier.generateChallenge();
      final answer = _matchingIdsFor(challenge);

      now = now.add(const Duration(seconds: 30));
      final res = await verifier.verifySelection(
        challengeId: challenge.id,
        selectedItemIds: answer,
      );

      expect(res.isVerified, isFalse);
      expect(res.status, CaptchaCheckStatus.expired);
      expect(await verifier.failureCount(), 1);
    });

    test('3 échecs déclenchent une pause de 30 s persistée en SQLite après redémarrage', () async {
      var now = DateTime(2026, 6, 1, 12, 0);
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.close);
      final repo = UserRepository(db);

      final verifier1 = LocalPanierCaptchaVerifier(
        random: Random(3),
        clock: () => now,
        stateStore: SqliteCaptchaStateStore(repo),
      );

      for (var i = 0; i < 3; i++) {
        final c = await verifier1.generateChallenge();
        final res = await verifier1.verifySelection(
          challengeId: c.id,
          selectedItemIds: const [],
        );
        expect(res.isVerified, isFalse);
        if (i == 2) {
          expect(res.cooldownUntil, now.add(const Duration(seconds: 30)));
        }
      }

      // Simule un redémarrage de l'application avec une nouvelle instance.
      now = now.add(const Duration(seconds: 10));
      final verifier2 = LocalPanierCaptchaVerifier(
        random: Random(4),
        clock: () => now,
        stateStore: SqliteCaptchaStateStore(repo),
      );

      final remaining = await verifier2.remainingCooldown();
      expect(remaining, const Duration(seconds: 20));

      final blockedChallenge = await verifier2.generateChallenge();
      final blockedRes = await verifier2.verifySelection(
        challengeId: blockedChallenge.id,
        selectedItemIds: _matchingIdsFor(blockedChallenge),
      );
      expect(blockedRes.status, CaptchaCheckStatus.cooldownActive);
      expect(blockedRes.isVerified, isFalse);

      // Une fois les 30 secondes écoulées, la vérification redevient possible.
      now = now.add(const Duration(seconds: 20));
      expect(await verifier2.remainingCooldown(), isNull);
      final fresh = await verifier2.generateChallenge();
      final ok = await verifier2.verifySelection(
        challengeId: fresh.id,
        selectedItemIds: _matchingIdsFor(fresh),
      );
      expect(ok.isVerified, isTrue);
    });
  });

  group('UI PanierCaptcha et intégration Connexion / Inscription', () {
    Future<(PanierMalinApp, AuthService, Database)> buildApp() async {
      await initializeDateFormatting('fr_FR');
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.close);
      final recipeService = RecipesModule.createService(
        db: db,
        stock: DemoStockGateway(),
        household: DemoHouseholdGateway(),
        shopping: DemoShoppingGateway(),
      );
      final authService = UsersModule.createAuthService(
        db: db,
        sessionStorage: InMemorySessionStorage(),
        hasher: PasswordHasher(iterations: 1000),
        random: Random(5),
      );
      final app = PanierMalinApp(
        service: recipeService,
        authService: authService,
      );
      return (app, authService, db);
    }

    Future<void> pumpUntilSettled(WidgetTester tester) =>
        _pumpUntilSettled(tester);

    testWidgets('case à cocher sur inscription, glisser-déposer et tap accessible', (tester) async {
      late PanierMalinApp app;
      await tester.runAsync(() async {
        (app, _, _) = await buildApp();
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });

      await tester.tap(find.text('Créer un compte'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nom complet'),
        'Lina Test',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adresse e-mail'),
        'lina@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mot de passe'),
        'Password123!',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirmer le mot de passe'),
        'Password123!',
      );

      // Impossible de s'inscrire sans résoudre le captcha.
      await tester.tap(find.text('Créer mon compte'));
      await tester.pump();
      expect(find.text('Veuillez valider le contrôle anti-robot.'), findsOneWidget);

      // Ouvre PanierCaptcha et teste glisser-déposer + tap accessible.
      await tester.runAsync(() async {
        await tester.tap(find.text('Je ne suis pas un robot'));
        await _pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      final instructionFinder = find.byWidgetPredicate(
        (w) => w is Text && (w.data?.startsWith('Mettez ') ?? false),
      );
      final instruction = tester.widget<Text>(instructionFinder).data!;
      final neededNames = _visibleMatchingNamesFromInstruction(tester, instruction);
      expect(neededNames, isNotEmpty);

      // Glisse le premier aliment requis vers la zone panier.
      final itemCenter = tester.getCenter(find.text(neededNames.first).first);
      final dropCenter = tester.getCenter(find.text('Déposez les aliments ici'));
      await tester.drag(
        find.text(neededNames.first).first,
        dropCenter - itemCenter,
      );
      await tester.pumpAndSettle();
      expect(find.text('Panier (1)'), findsOneWidget);

      // Utilise le tap accessible pour les suivants.
      for (final name in neededNames.skip(1)) {
        await tester.tap(find.text(name).first);
        await tester.pump();
      }

      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Valider'));
        for (var i = 0; i < 60; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await tester.pump();
          if (find.text('PanierCaptcha').evaluate().isEmpty) break;
        }
      });
      await tester.pumpAndSettle();

      expect(find.text('Vérifié (usage unique)'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Créer mon compte'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Lina Test'), findsOneWidget);
    });

    testWidgets('apparaît sur la connexion après 3 échecs et persiste au redémarrage', (tester) async {
      late PanierMalinApp app;
      late AuthService auth;
      late Database db;
      await tester.runAsync(() async {
        (app, auth, db) = await buildApp();
        await auth.signUp(
          name: 'Karim',
          email: 'karim@example.com',
          password: 'Password123!',
        );
        await auth.logout();
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });

      expect(find.text('Je ne suis pas un robot'), findsNothing);

      for (var i = 0; i < 3; i++) {
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Adresse e-mail'),
          'karim@example.com',
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Mot de passe'),
          'MauvaisMotDePasse',
        );
        await tester.runAsync(() async {
          await tester.tap(find.text('Se connecter'));
          await pumpUntilSettled(tester);
        });
        await tester.pumpAndSettle();
      }

      expect(find.text('Je ne suis pas un robot'), findsOneWidget);

      // Nouvelle instance d'AuthViewModel sur la même base : le blocage persiste.
      late AuthViewModel nextVm;
      await tester.runAsync(() async {
        final nextAuth = UsersModule.createAuthService(
          db: db,
          sessionStorage: InMemorySessionStorage(),
          hasher: PasswordHasher(iterations: 1000),
        );
        nextVm = AuthViewModel(nextAuth);
        await nextVm.restoreSession();
      });
      expect(nextVm.loginCaptchaRequired, isTrue);

      // Sans captcha, la connexion est refusée même avec le bon mot de passe.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mot de passe'),
        'Password123!',
      );
      await tester.tap(find.text('Se connecter'));
      await tester.pump();
      expect(find.text('Veuillez valider le contrôle anti-robot.'), findsOneWidget);

      // Après résolution du captcha, la connexion réussit.
      await solveCaptchaDialog(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Se connecter'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Karim'), findsOneWidget);
      late bool stillRequired;
      await tester.runAsync(() async {
        stillRequired = await auth.isLoginCaptchaRequired();
      });
      expect(stillRequired, isFalse);
    });
  });
}
