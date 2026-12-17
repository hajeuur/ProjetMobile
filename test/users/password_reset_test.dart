import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/recipes_module.dart';
import 'package:panier_malin/features/users/data/user_repository.dart';
import 'package:panier_malin/features/users/logic/password_hasher.dart';
import 'package:panier_malin/features/users/services/auth_service.dart';
import 'package:panier_malin/features/users/services/emailjs_config.dart';
import 'package:panier_malin/features/users/services/password_reset_email_sender.dart';
import 'package:panier_malin/features/users/services/session_storage.dart';
import 'package:panier_malin/features/users/users_module.dart';
import 'package:panier_malin/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FixedCodeRandom implements Random {
  _FixedCodeRandom(this.value);

  final int value;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0;

  @override
  int nextInt(int max) => value % max;
}

void main() {
  sqfliteFfiInit();

  const testEmailJsConfig = EmailJsConfig(
    serviceId: 'service_panier',
    templateId: 'tpl_reset',
    publicKey: 'pub_key_demo',
  );

  group('EmailJsPasswordResetSender (HTTP mocké)', () {
    test('envoie la requête REST EmailJS sans clé privée', () async {
      Map<String, dynamic>? capturedBody;
      Uri? capturedUri;

      final sender = EmailJsPasswordResetSender(
        config: testEmailJsConfig,
        client: MockClient((req) async {
          capturedUri = req.url;
          capturedBody = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response('OK', 200);
        }),
      );

      await sender.sendResetCode(
        toEmail: 'claire@example.com',
        toName: 'Claire',
        code: '048291',
        expiresInMinutes: 10,
      );

      expect(capturedUri, EmailJsPasswordResetSender.endpoint);
      expect(capturedBody?['service_id'], 'service_panier');
      expect(capturedBody?['template_id'], 'tpl_reset');
      expect(capturedBody?['user_id'], 'pub_key_demo');
      expect(capturedBody?.containsKey('accessToken'), isFalse);

      final params = capturedBody?['template_params'] as Map<String, dynamic>;
      expect(params['to_email'], 'claire@example.com');
      expect(params['to_name'], 'Claire');
      expect(params['reset_code'], '048291');
      expect(params['expires_minutes'], '10');
    });

    test('mode hors ligne remonte une erreur lisible en français', () async {
      final sender = EmailJsPasswordResetSender(
        config: testEmailJsConfig,
        client: MockClient((_) async => throw http.ClientException('Offline')),
      );

      await expectLater(
        () => sender.sendResetCode(
          toEmail: 'claire@example.com',
          toName: 'Claire',
          code: '123456',
          expiresInMinutes: 10,
        ),
        throwsA(
          isA<PasswordResetEmailException>().having(
            (e) => e.message,
            'message',
            contains('connexion internet'),
          ),
        ),
      );
    });

    test('erreur HTTP EmailJS remonte le code statut', () async {
      final sender = EmailJsPasswordResetSender(
        config: testEmailJsConfig,
        client: MockClient((_) async => http.Response('Bad Request', 400)),
      );

      await expectLater(
        () => sender.sendResetCode(
          toEmail: 'claire@example.com',
          toName: 'Claire',
          code: '123456',
          expiresInMinutes: 10,
        ),
        throwsA(
          isA<PasswordResetEmailException>().having(
            (e) => e.message,
            'message',
            contains('400'),
          ),
        ),
      );
    });
  });

  group('AuthService — réinitialisation de mot de passe', () {
    late Database db;
    late UserRepository repo;
    late DateTime now;
    late String? lastSentCode;
    late bool simulateOffline;
    late AuthService auth;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      repo = UserRepository(db);
      now = DateTime(2026, 7, 1, 14, 0);
      lastSentCode = null;
      simulateOffline = false;

      final sender = EmailJsPasswordResetSender(
        config: testEmailJsConfig,
        client: MockClient((req) async {
          if (simulateOffline) {
            throw http.ClientException('No network');
          }
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final params = body['template_params'] as Map<String, dynamic>;
          lastSentCode = params['reset_code'] as String;
          return http.Response('OK', 200);
        }),
      );

      auth = AuthService(
        repository: repo,
        sessionStorage: InMemorySessionStorage(),
        hasher: PasswordHasher(iterations: 1000),
        resetEmailSender: sender,
        random: _FixedCodeRandom(42719),
        clock: () => now,
      );

      await auth.signUp(
        name: 'Claire Dupont',
        email: 'claire@example.com',
        password: 'OldPassword1!',
      );
      await auth.logout();
    });

    tearDown(() => db.close());

    test('succès : code haché en base, usage unique et nouveau mot de passe actif', () async {
      final info = await auth.requestPasswordReset('claire@example.com');
      expect(lastSentCode, '042719');
      expect(info.expiresAt, now.add(const Duration(minutes: 10)));

      // Vérifie qu'aucun code en clair n'est stocké dans SQLite.
      final user = await repo.findByEmail('claire@example.com');
      final record = await repo.findLatestPasswordReset(user!.id!);
      expect(record, isNotNull);
      expect(record!.codeHash, isNot('042719'));
      expect(record.codeSalt, isNotEmpty);

      await auth.confirmPasswordReset(
        email: 'claire@example.com',
        code: lastSentCode!,
        newPassword: 'NewPassword2!',
      );

      // L'ancien mot de passe échoue et le nouveau fonctionne.
      await expectLater(
        () => auth.login(email: 'claire@example.com', password: 'OldPassword1!'),
        throwsA(isA<AuthException>()),
      );
      final loggedIn = await auth.login(
        email: 'claire@example.com',
        password: 'NewPassword2!',
      );
      expect(loggedIn.email, 'claire@example.com');

      // Réutilisation du même code refusée (usage unique).
      await expectLater(
        () => auth.confirmPasswordReset(
          email: 'claire@example.com',
          code: lastSentCode!,
          newPassword: 'AnotherPassword3!',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Aucun code actif'),
          ),
        ),
      );
    });

    test('hors ligne lors de l\'envoi : aucun code enregistré ni quota consommé', () async {
      simulateOffline = true;
      await expectLater(
        () => auth.requestPasswordReset('claire@example.com'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('connexion internet'),
          ),
        ),
      );

      final user = await repo.findByEmail('claire@example.com');
      expect(await repo.findLatestPasswordReset(user!.id!), isNull);

      simulateOffline = false;
      await auth.requestPasswordReset('claire@example.com');
      expect(lastSentCode, '042719');
    });

    test('code erroné décrémente les essais et bloque après 5 échecs', () async {
      await auth.requestPasswordReset('claire@example.com');

      for (var i = 0; i < 4; i++) {
        await expectLater(
          () => auth.confirmPasswordReset(
            email: 'claire@example.com',
            code: '999999',
            newPassword: 'NewPassword2!',
          ),
          throwsA(
            isA<AuthException>().having(
              (e) => e.message,
              'message',
              contains('Code incorrect'),
            ),
          ),
        );
      }

      // 5e erreur : le code est invalidé même si le bon code est saisi ensuite.
      await expectLater(
        () => auth.confirmPasswordReset(
          email: 'claire@example.com',
          code: '999999',
          newPassword: 'NewPassword2!',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Trop de tentatives'),
          ),
        ),
      );

      await expectLater(
        () => auth.confirmPasswordReset(
          email: 'claire@example.com',
          code: '042719',
          newPassword: 'NewPassword2!',
        ),
        throwsA(isA<AuthException>()),
      );
    });

    test('code expiré après 10 minutes est refusé', () async {
      await auth.requestPasswordReset('claire@example.com');
      now = now.add(const Duration(minutes: 10));

      await expectLater(
        () => auth.confirmPasswordReset(
          email: 'claire@example.com',
          code: '042719',
          newPassword: 'NewPassword2!',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('expiré'),
          ),
        ),
      );
    });

    test('limite le délai de renvoi (60 s) et le nombre de renvois (3 / 30 min)', () async {
      await auth.requestPasswordReset('claire@example.com');

      now = now.add(const Duration(seconds: 20));
      await expectLater(
        () => auth.requestPasswordReset('claire@example.com'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('patienter'),
          ),
        ),
      );

      now = now.add(const Duration(seconds: 60));
      await auth.requestPasswordReset('claire@example.com');
      now = now.add(const Duration(seconds: 60));
      await auth.requestPasswordReset('claire@example.com');

      now = now.add(const Duration(seconds: 60));
      await expectLater(
        () => auth.requestPasswordReset('claire@example.com'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Nombre maximal de renvois'),
          ),
        ),
      );
    });
  });

  group('Écran Mot de passe oublié', () {
    testWidgets('flux complet depuis la connexion avec EmailJS mocké', (tester) async {
      String? sentCode;
      final sender = EmailJsPasswordResetSender(
        config: testEmailJsConfig,
        client: MockClient((req) async {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final params = body['template_params'] as Map<String, dynamic>;
          sentCode = params['reset_code'] as String;
          return http.Response('OK', 200);
        }),
      );

      // Préparation en temps réel. La base sans isolate fonctionne avec pump().
      late Database db;
      late AuthService auth;
      await tester.runAsync(() async {
        await initializeDateFormatting('fr_FR');
        db = await AppDatabase.open(
          factory: databaseFactoryFfiNoIsolate,
          path: inMemoryDatabasePath,
        );
        auth = UsersModule.createAuthService(
          db: db,
          sessionStorage: InMemorySessionStorage(),
          hasher: PasswordHasher(iterations: 1000),
          resetEmailSender: sender,
          random: _FixedCodeRandom(135790),
        );
        await auth.signUp(
          name: 'Nadia',
          email: 'nadia@example.com',
          password: 'OldPassword1!',
        );
        await auth.logout();
      });
      addTearDown(() => db.close());

      // Avance jusqu'à l'apparition du widget attendu, sans pumpAndSettle.
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 100; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (finder.evaluate().isNotEmpty) {
            await tester.pump(const Duration(milliseconds: 500));
            return;
          }
        }
        fail('Widget jamais affiché : $finder');
      }

      Future<void> tapText(String text) async {
        // Laisse disparaître un éventuel SnackBar « Code envoyé / réinitialisé »
        // qui recouvre le bas de l'écran et empêcherait le tap d'atteindre le bouton.
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.ensureVisible(find.text(text));
        await tester.pump();
        await tester.tap(find.text(text));
        await tester.pump();
      }

      Future<void> fill(String label, String value) async {
        await tester.enterText(
          find.widgetWithText(TextFormField, label),
          value,
        );
      }

      await tester.pumpWidget(
        PanierMalinApp(
          service: RecipesModule.createService(
            db: db,
            stock: DemoStockGateway(),
            household: DemoHouseholdGateway(),
            shopping: DemoShoppingGateway(),
          ),
          authService: auth,
        ),
      );
      await waitFor(find.text('Mot de passe oublié ?'));

      await tapText('Mot de passe oublié ?');
      await waitFor(find.text('Envoyer le code'));

      await fill('Adresse e-mail du compte', 'nadia@example.com');
      await tapText('Envoyer le code');
      await waitFor(find.widgetWithText(TextFormField, 'Code à 6 chiffres'));
      expect(sentCode, '135790');

      await fill('Code à 6 chiffres', sentCode!);
      await fill('Nouveau mot de passe', 'NewPassword2!');
      await fill('Confirmer le nouveau mot de passe', 'NewPassword2!');
      await tapText('Réinitialiser le mot de passe');
      await waitFor(find.text('Mot de passe oublié ?'));

      await fill('Adresse e-mail', 'nadia@example.com');
      await fill('Mot de passe', 'NewPassword2!');
      await tapText('Se connecter');
      await waitFor(find.textContaining('Nadia'));

      expect(find.textContaining('Nadia'), findsWidgets);
    });
  });
}