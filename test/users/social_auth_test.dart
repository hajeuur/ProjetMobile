import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/dashboard.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/recipes/data/demo_recipes.dart';
import 'package:panier_malin/features/recipes/data/recipe_schema.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/recipes_module.dart';
import 'package:panier_malin/features/users/data/user_repository.dart';
import 'package:panier_malin/features/users/data/users_schema.dart';
import 'package:panier_malin/features/users/logic/password_hasher.dart';
import 'package:panier_malin/features/users/models/user.dart';
import 'package:panier_malin/features/users/services/auth_service.dart';
import 'package:panier_malin/features/users/services/session_storage.dart';
import 'package:panier_malin/features/users/services/social_auth_client.dart';
import 'package:panier_malin/features/users/services/social_auth_config.dart';
import 'package:panier_malin/features/users/users_module.dart';
import 'package:panier_malin/features/users/viewmodels/auth_view_model.dart';
import 'package:panier_malin/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('Configuration et schéma social SQLite', () {
    test('SocialAuthConfig expose isGoogleConfigured et isFacebookConfigured', () {
      const empty = SocialAuthConfig();
      expect(empty.isGoogleConfigured, isFalse);
      expect(empty.isFacebookConfigured, isFalse);

      const googleOnly = SocialAuthConfig(
        googleWebClientId: '123.apps.googleusercontent.com',
      );
      expect(googleOnly.isGoogleConfigured, isTrue);
      expect(googleOnly.isFacebookConfigured, isFalse);

      const partialFacebook = SocialAuthConfig(facebookAppId: '999');
      expect(partialFacebook.isFacebookConfigured, isFalse);

      const full = SocialAuthConfig(
        googleWebClientId: '123.apps.googleusercontent.com',
        facebookAppId: '999',
        facebookClientToken: 'tok',
      );
      expect(full.isGoogleConfigured, isTrue);
      expect(full.isFacebookConfigured, isTrue);
    });

    test('migration v2 -> v3 ajoute user_social_links et migre les comptes sociaux existants', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 2,
          onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, _) async {
            await RecipeSchema.create(d);
            await d.execute('''
              CREATE TABLE users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                email TEXT NOT NULL UNIQUE,
                password_hash TEXT,
                password_salt TEXT,
                provider TEXT NOT NULL DEFAULT 'email',
                provider_id TEXT,
                role TEXT NOT NULL DEFAULT 'user',
                active INTEGER NOT NULL DEFAULT 1,
                photo_path TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )''');
            await d.execute('''
              CREATE TABLE household_members (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                name TEXT NOT NULL,
                allergies TEXT NOT NULL DEFAULT '[]',
                diets TEXT NOT NULL DEFAULT '[]',
                calorie_target REAL NOT NULL DEFAULT 2000,
                created_at TEXT NOT NULL
              )''');
            final now = DateTime(2026, 2, 1).toIso8601String();
            await d.insert('users', {
              'name': 'Amira Google',
              'email': 'amira@example.com',
              'provider': 'google',
              'provider_id': 'google-sub-1',
              'created_at': now,
              'updated_at': now,
            });
          },
        ),
      );
      addTearDown(db.close);

      await UsersSchema.upgrade(db, 2, AppDatabase.version);

      final repo = UserRepository(db);
      final found = await repo.findByProvider(AuthProvider.google, 'google-sub-1');
      expect(found, isNotNull);
      expect(found!.email, 'amira@example.com');
      expect(await repo.listLinkedProviders(found.id!), [AuthProvider.google]);
    });
  });

  group('AuthService et AuthViewModel — Google et Facebook', () {
    late Database db;
    late InMemorySessionStorage session;
    late UserRepository repo;
    late FakeSocialAuthClient social;
    late AuthService auth;
    late AuthViewModel vm;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      session = InMemorySessionStorage();
      repo = UserRepository(db);
      social = FakeSocialAuthClient();
      auth = AuthService(
        repository: repo,
        sessionStorage: session,
        hasher: PasswordHasher(iterations: 1000),
        socialAuthClient: social,
      );
      vm = AuthViewModel(auth);
    });

    tearDown(() => db.close());

    test('connexion Google crée un compte sans mot de passe puis retrouve par (provider, provider_id)', () async {
      social.googleResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.google,
          providerId: 'g-101',
          email: 'Ines@Example.com',
          name: 'Ines Haddad',
        ),
      );

      final outcome = await vm.signInWithSocial(AuthProvider.google);
      expect(outcome?.status, SocialLoginStatus.authenticated);
      expect(vm.isAuthenticated, isTrue);
      expect(vm.currentUser!.email, 'ines@example.com');
      expect(vm.currentUser!.provider, AuthProvider.google);
      expect(vm.currentUser!.providerId, 'g-101');
      expect(vm.currentUser!.passwordHash, isNull);
      expect(vm.linkedProviders, [AuthProvider.google]);
      expect(await session.readUserId(), vm.currentUser!.id);

      await vm.logout();
      expect(vm.isAuthenticated, isFalse);

      // Reconnexion par (provider, provider_id), même si l'e-mail change côté fournisseur.
      social.googleResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.google,
          providerId: 'g-101',
          email: 'autre-alias@example.com',
          name: 'Ines Haddad',
        ),
      );
      final second = await vm.signInWithSocial(AuthProvider.google);
      expect(second?.status, SocialLoginStatus.authenticated);
      expect(vm.currentUser!.email, 'ines@example.com');
      expect((await repo.listUsers()).length, 1);
    });

    test('compte social désactivé est bloqué à la connexion', () async {
      social.facebookResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.facebook,
          providerId: 'fb-9',
          email: 'nour@example.com',
          name: 'Nour',
        ),
      );
      await vm.signInWithSocial(AuthProvider.facebook);
      final user = vm.currentUser!;
      await vm.logout();

      await repo.updateUser(user.copyWith(active: false));

      final outcome = await vm.signInWithSocial(AuthProvider.facebook);
      expect(outcome, isNull);
      expect(vm.isAuthenticated, isFalse);
      expect(
        vm.error,
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    });

    test('conflit d\'e-mail refuse la liaison automatique et exige le mot de passe existant', () async {
      final localUser = await auth.signUp(
        name: 'Sami',
        email: 'sami@example.com',
        password: 'Password123!',
      );
      await auth.logout();

      social.googleResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.google,
          providerId: 'g-sami',
          email: 'SAMI@example.com',
          name: 'Sami G',
        ),
      );

      final outcome = await vm.signInWithSocial(AuthProvider.google);
      expect(outcome?.status, SocialLoginStatus.emailConflict);
      expect(vm.isAuthenticated, isFalse);
      expect(outcome?.conflict?.hasPassword, isTrue);
      expect(await repo.findByProvider(AuthProvider.google, 'g-sami'), isNull);

      // Mauvais mot de passe refusé.
      final wrong = await vm.confirmSocialLinkWithPassword('MauvaisMotDePasse!');
      expect(wrong, isFalse);
      expect(vm.error, 'E-mail ou mot de passe incorrect.');
      expect(vm.isAuthenticated, isFalse);
      expect(await repo.findByProvider(AuthProvider.google, 'g-sami'), isNull);

      // Bon mot de passe lie le compte et connecte l'utilisateur existant.
      final ok = await vm.confirmSocialLinkWithPassword('Password123!');
      expect(ok, isTrue);
      expect(vm.isAuthenticated, isTrue);
      expect(vm.currentUser!.id, localUser.id);
      expect(vm.linkedProviders, [AuthProvider.google]);
      expect(
        (await repo.findByProvider(AuthProvider.google, 'g-sami'))?.id,
        localUser.id,
      );
    });

    test('conflit d\'e-mail avec compte social existant exige confirmation par le fournisseur déjà lié', () async {
      social.facebookResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.facebook,
          providerId: 'fb-yasmine',
          email: 'yasmine@example.com',
          name: 'Yasmine',
        ),
      );
      await vm.signInWithSocial(AuthProvider.facebook);
      final fbUser = vm.currentUser!;
      await vm.logout();

      social.googleResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.google,
          providerId: 'g-yasmine',
          email: 'yasmine@example.com',
          name: 'Yasmine',
        ),
      );
      final conflictOutcome = await vm.signInWithSocial(AuthProvider.google);
      expect(conflictOutcome?.status, SocialLoginStatus.emailConflict);
      expect(conflictOutcome?.conflict?.hasPassword, isFalse);
      expect(
        conflictOutcome?.conflict?.existingProviders,
        [AuthProvider.facebook],
      );

      final linked = await vm.confirmSocialLinkWithExistingProvider(
        AuthProvider.facebook,
      );
      expect(linked, isTrue);
      expect(vm.currentUser?.id, fbUser.id);
      expect(
        vm.linkedProviders,
        containsAll([AuthProvider.facebook, AuthProvider.google]),
      );
    });

    test('e-mail Facebook manquant demande l\'adresse puis crée ou détecte un conflit', () async {
      social.facebookResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.facebook,
          providerId: 'fb-no-mail-1',
          email: null,
          name: 'Mehdi FB',
        ),
      );

      final first = await vm.signInWithSocial(AuthProvider.facebook);
      expect(first?.status, SocialLoginStatus.needsEmail);
      expect(vm.isAuthenticated, isFalse);

      // Cas 1 : e-mail libre -> création du compte.
      final created = await vm.submitMissingSocialEmail('mehdi.fb@example.com');
      expect(created?.status, SocialLoginStatus.authenticated);
      expect(vm.isAuthenticated, isTrue);
      expect(vm.currentUser!.email, 'mehdi.fb@example.com');
      await vm.logout();

      // Cas 2 : nouveau Facebook sans e-mail qui saisit un e-mail déjà pris -> conflit.
      await auth.signUp(
        name: 'Lina',
        email: 'lina@example.com',
        password: 'Password123!',
      );
      await auth.logout();

      social.facebookResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.facebook,
          providerId: 'fb-no-mail-2',
          email: null,
          name: 'Lina FB',
        ),
      );
      final needEmail2 = await vm.signInWithSocial(AuthProvider.facebook);
      expect(needEmail2?.status, SocialLoginStatus.needsEmail);

      final conflict = await vm.submitMissingSocialEmail('lina@example.com');
      expect(conflict?.status, SocialLoginStatus.emailConflict);
      expect(await vm.confirmSocialLinkWithPassword('Password123!'), isTrue);
      expect(vm.currentUser!.email, 'lina@example.com');
      expect(vm.linkedProviders, [AuthProvider.facebook]);
    });

    test('liaison explicite depuis un compte connecté et refus si déjà pris ailleurs', () async {
      final alice = await auth.signUp(
        name: 'Alice',
        email: 'alice@example.com',
        password: 'Password123!',
      );
      await vm.restoreSession();

      social.googleResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.google,
          providerId: 'g-alice',
          email: 'alice.google@example.com',
          name: 'Alice',
        ),
      );

      expect(await vm.linkSocialAccount(AuthProvider.google), isTrue);
      expect(vm.linkedProviders, [AuthProvider.google]);

      // Un autre utilisateur ne peut pas lier le même compte Google.
      await vm.logout();
      await vm.signUp(
        name: 'Bob',
        email: 'bob@example.com',
        password: 'Password123!',
      );
      expect(await vm.linkSocialAccount(AuthProvider.google), isFalse);
      expect(vm.error, contains('déjà associé à un autre utilisateur'));
      expect((await repo.findByProvider(AuthProvider.google, 'g-alice'))?.id, alice.id);
    });

    test('clés manquantes désactivent le fournisseur sans planter', () async {
      social.config = const SocialAuthConfig();
      expect(vm.isSocialConfigured(AuthProvider.google), isFalse);
      expect(vm.isSocialConfigured(AuthProvider.facebook), isFalse);

      final outcome = await vm.signInWithSocial(AuthProvider.google);
      expect(outcome, isNull);
      expect(vm.error, contains('GOOGLE_WEB_CLIENT_ID'));
    });
  });

  group('Écrans Connexion et Mon compte — social', () {
    Future<(PanierMalinApp, AuthService, FakeSocialAuthClient)> buildApp({
      SocialAuthConfig config = const SocialAuthConfig(
        googleWebClientId: 'fake-google-web-client-id',
        facebookAppId: '1234567890',
        facebookClientToken: 'fake-fb-client-token',
      ),
    }) async {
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
      await seedDemoRecipesIfEmpty(recipeService.repository, 1);
      final session = InMemorySessionStorage();
      final social = FakeSocialAuthClient(config: config);
      final authService = UsersModule.createAuthService(
        db: db,
        sessionStorage: session,
        hasher: PasswordHasher(iterations: 1000),
        socialAuthClient: social,
      );
      final app = PanierMalinApp(
        service: recipeService,
        authService: authService,
      );
      return (app, authService, social);
    }

    Future<void> pumpUntilSettled(WidgetTester tester) async {
      for (var i = 0; i < 15; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    }

    testWidgets('boutons Google et Facebook désactivés avec message si clés manquantes', (tester) async {
      late PanierMalinApp app;
      await tester.runAsync(() async {
        (app, _, _) = await buildApp(config: const SocialAuthConfig());
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      final googleBtn = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Continuer avec Google'),
      );
      final facebookBtn = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Continuer avec Facebook'),
      );
      expect(googleBtn.onPressed, isNull);
      expect(facebookBtn.onPressed, isNull);
      expect(find.textContaining('GOOGLE_WEB_CLIENT_ID'), findsOneWidget);
      expect(find.textContaining('FACEBOOK_APP_ID'), findsOneWidget);
    });

    testWidgets('connexion Google puis liaison Facebook dans Mon compte', (tester) async {
      late PanierMalinApp app;
      late FakeSocialAuthClient social;
      await tester.runAsync(() async {
        (app, _, social) = await buildApp();
      });

      social.googleResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.google,
          providerId: 'ui-g-1',
          email: 'salma@example.com',
          name: 'Salma Ben Ali',
        ),
      );
      social.facebookResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.facebook,
          providerId: 'ui-fb-1',
          email: 'salma@example.com',
          name: 'Salma',
        ),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Continuer avec Google'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Salma Ben Ali'), findsOneWidget);
      expect(dashboard, findsOneWidget); // intégration : l'accueil connecté est le tableau de bord

      await tester.tap(find.text('Mon compte'));
      await tester.pumpAndSettle();

      expect(find.text('Comptes liés'), findsOneWidget);
      expect(find.text('Compte lié'), findsOneWidget);
      expect(find.text('Lier'), findsOneWidget);

      await tester.ensureVisible(find.text('Lier'));
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Lier'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Compte lié'), findsNWidgets(2));
    });

    testWidgets('Mon compte affiche les boutons Lier désactivés avec message si clés manquantes', (tester) async {
      late PanierMalinApp app;
      late AuthService auth;
      await tester.runAsync(() async {
        (app, auth, _) = await buildApp(config: const SocialAuthConfig());
        await auth.signUp(
          name: 'Nadia',
          email: 'nadia@example.com',
          password: 'Password123!',
        );
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      await tester.tap(find.text('Mon compte'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Comptes liés'));
      await tester.pumpAndSettle();

      final linkButtons = tester.widgetList<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Lier'),
      );
      expect(linkButtons.length, 2);
      for (final btn in linkButtons) {
        expect(btn.onPressed, isNull);
      }
      expect(find.textContaining('GOOGLE_WEB_CLIENT_ID'), findsOneWidget);
      expect(find.textContaining('FACEBOOK_APP_ID'), findsOneWidget);
    });

    testWidgets('dialogue d\'e-mail Facebook manquant puis dialogue de conflit d\'e-mail', (tester) async {
      late PanierMalinApp app;
      late AuthService auth;
      late FakeSocialAuthClient social;
      await tester.runAsync(() async {
        (app, auth, social) = await buildApp();
        await auth.signUp(
          name: 'Omar',
          email: 'omar@example.com',
          password: 'Password123!',
        );
        await auth.logout();
      });

      social.facebookResult = const SocialAuthResult.success(
        SocialAccountInfo(
          provider: AuthProvider.facebook,
          providerId: 'ui-fb-omar',
          email: null,
          name: 'Omar FB',
        ),
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Continuer avec Facebook'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Adresse e-mail requise'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextFormField),
        ),
        'omar@example.com',
      );
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Continuer'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Compte existant détecté'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextFormField),
        ),
        'Password123!',
      );
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Confirmer et lier'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Omar'), findsOneWidget);
      expect(dashboard, findsOneWidget); // intégration : l'accueil connecté est le tableau de bord
    });
  });
}
