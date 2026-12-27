import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/recipes/data/demo_recipes.dart';
import 'package:panier_malin/features/recipes/data/recipe_schema.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/recipes_module.dart';
import 'package:panier_malin/features/users/data/household_repository.dart';
import 'package:panier_malin/features/users/data/user_repository.dart';
import 'package:panier_malin/features/users/data/users_schema.dart';
import 'package:panier_malin/features/users/logic/password_hasher.dart';
import 'package:panier_malin/features/users/models/household_member.dart';
import 'package:panier_malin/features/users/models/user.dart';
import 'package:panier_malin/features/users/services/admin_seed_config.dart';
import 'package:panier_malin/features/users/services/admin_service.dart';
import 'package:panier_malin/features/users/services/auth_service.dart';
import 'package:panier_malin/features/users/services/biometric_authenticator.dart';
import 'package:panier_malin/features/users/services/session_storage.dart';
import 'package:panier_malin/features/users/services/user_session.dart';
import 'package:panier_malin/features/users/users_module.dart';
import 'package:panier_malin/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers/wait_for.dart';

class _FakeBiometricAuthenticator implements BiometricAuthenticator {
  @override
  Future<BiometricAvailability> checkAvailability() async =>
      BiometricAvailability.available;

  @override
  Future<BiometricAuthOutcome> authenticate({required String reason}) async =>
      BiometricAuthOutcome.success;
}

void main() {
  sqfliteFfiInit();

  group('AdminSeedConfig et initialisation', () {
    late Database db;
    late UserRepository repo;
    late InMemorySessionStorage session;
    late AuthService auth;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      repo = UserRepository(db);
      session = InMemorySessionStorage();
      auth = AuthService(repository: repo, sessionStorage: session);
    });

    tearDown(() => db.close());

    test('ne crée aucun admin si la configuration env est vide', () async {
      const config = AdminSeedConfig();
      expect(config.isConfigured, isFalse);

      final seeded = await auth.seedInitialAdmin(config);
      expect(seeded, isNull);
      expect(await repo.listUsers(), isEmpty);
    });

    test('crée le premier admin depuis la config avec mot de passe haché et idempotence', () async {
      const config = AdminSeedConfig(
        name: 'Super Admin',
        email: 'Admin@PanierMalin.local',
        password: 'AdminSecret!2026',
      );

      final seeded = await auth.seedInitialAdmin(config);
      expect(seeded, isNotNull);
      expect(seeded!.role, UserRole.admin);
      expect(seeded.email, 'admin@paniermalin.local');
      expect(seeded.passwordHash, isNotNull);
      expect(seeded.passwordHash, isNot('AdminSecret!2026'));

      // Idempotent lors des démarrages suivants.
      final secondRun = await auth.seedInitialAdmin(
        const AdminSeedConfig(
          name: 'Autre Admin',
          email: 'autre@paniermalin.local',
          password: 'AutreSecret!2026',
        ),
      );
      expect(secondRun, isNull);
      expect((await repo.listUsers()).length, 1);

      // L'admin peut se connecter via le service d'authentification.
      final logged = await auth.login(
        email: 'admin@paniermalin.local',
        password: 'AdminSecret!2026',
      );
      expect(logged.isAdmin, isTrue);
    });

    test('rejette une configuration admin invalide', () async {
      await expectLater(
        () => auth.seedInitialAdmin(
          const AdminSeedConfig(
            email: 'email-invalide',
            password: 'AdminSecret!2026',
          ),
        ),
        throwsA(isA<AuthException>()),
      );
      await expectLater(
        () => auth.seedInitialAdmin(
          const AdminSeedConfig(
            email: 'admin@test.fr',
            password: '123',
          ),
        ),
        throwsA(isA<AuthException>()),
      );
    });
  });

  group('Migration SQLite v4 -> v5', () {
    test('ajoute session_epoch sans perdre les compteurs existants', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 4,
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
            await d.execute('''
              CREATE TABLE user_social_links (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                provider TEXT NOT NULL,
                provider_id TEXT NOT NULL,
                created_at TEXT NOT NULL,
                UNIQUE(provider, provider_id),
                UNIQUE(user_id, provider)
              )''');
            await d.execute('''
              CREATE TABLE auth_security_state (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                failed_login_attempts INTEGER NOT NULL DEFAULT 0,
                captcha_failures INTEGER NOT NULL DEFAULT 0,
                captcha_cooldown_until TEXT
              )''');
            await d.execute('''
              CREATE TABLE password_reset_codes (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                code_hash TEXT NOT NULL,
                code_salt TEXT NOT NULL,
                attempts INTEGER NOT NULL DEFAULT 0,
                expires_at TEXT NOT NULL,
                created_at TEXT NOT NULL,
                used_at TEXT
              )''');
            await d.insert('auth_security_state', {
              'id': 1,
              'failed_login_attempts': 2,
              'captcha_failures': 1,
            });
          },
        ),
      );
      addTearDown(db.close);

      await UsersSchema.upgrade(db, 4, 5);

      final repo = UserRepository(db);
      final security = await repo.readSecurityState();
      expect(security.failedLoginAttempts, 2);
      expect(security.captchaFailures, 1);
      expect(security.sessionEpoch, 1);
    });
  });

  group('AdminService — contrôle de rôle et actions', () {
    late Database db;
    late UserRepository repo;
    late HouseholdRepository householdRepo;
    late InMemorySessionStorage session;
    late UserSession userSession;
    late AuthService auth;
    late AdminService adminService;
    late AppUser admin;
    late AppUser alice;
    late AppUser bob;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      repo = UserRepository(db);
      householdRepo = HouseholdRepository(db);
      session = InMemorySessionStorage();
      userSession = UserSession();
      auth = AuthService(
        repository: repo,
        sessionStorage: session,
        userSession: userSession,
        biometricAuthenticator: _FakeBiometricAuthenticator(),
      );
      adminService = AdminService(
        repository: repo,
        userSession: userSession,
        sessionStorage: session,
      );

      admin = (await auth.seedInitialAdmin(
        const AdminSeedConfig(
          name: 'Admin Principal',
          email: 'admin@test.fr',
          password: 'AdminPassword1!',
        ),
      ))!;
      alice = await auth.signUp(
        name: 'Alice Martin',
        email: 'alice@test.fr',
        password: 'AlicePassword1!',
      );
      bob = await auth.signUp(
        name: 'Bob Dupont',
        email: 'bob@test.fr',
        password: 'BobPassword1!',
      );
      await auth.logout();
    });

    tearDown(() => db.close());

    test('un utilisateur non connecté ne peut appeler aucune action admin', () async {
      await expectLater(
        () => adminService.listUsers(),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.setUserActive(userId: alice.id!, active: false),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.deleteUser(alice.id!),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.revokeAllSessions(),
        throwsA(isA<AdminException>()),
      );
    });

    test('un utilisateur normal ne peut appeler aucune action admin', () async {
      await auth.login(email: alice.email, password: 'AlicePassword1!');

      await expectLater(
        () => adminService.listUsers(),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.setUserActive(userId: bob.id!, active: false),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.deleteUser(bob.id!),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.revokeAllSessions(),
        throwsA(isA<AdminException>()),
      );

      // Même si la session en mémoire est falsifiée avec role=admin, la base bloque.
      userSession.setUser(alice.copyWith(role: UserRole.admin));
      await expectLater(
        () => adminService.listUsers(),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.setUserActive(userId: bob.id!, active: false),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.deleteUser(bob.id!),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.revokeAllSessions(),
        throwsA(isA<AdminException>()),
      );

      // Aucune donnée modifiée en base.
      expect((await repo.findById(bob.id!))?.active, isTrue);
      expect((await repo.listUsers()).length, 3);
    });

    test('un admin peut lister et rechercher des utilisateurs', () async {
      await auth.login(email: admin.email, password: 'AdminPassword1!');

      final all = await adminService.listUsers();
      expect(all.length, 3);

      final byName = await adminService.listUsers(query: 'alice');
      expect(byName.map((u) => u.email), ['alice@test.fr']);

      final byEmail = await adminService.listUsers(query: 'BOB@test');
      expect(byEmail.map((u) => u.email), ['bob@test.fr']);

      // Caractère spécial SQL LIKE (%) traité littéralement.
      final wildcard = await adminService.listUsers(query: '%');
      expect(wildcard, isEmpty);
    });

    test('désactiver et réactiver un utilisateur contrôle son accès', () async {
      await auth.login(email: admin.email, password: 'AdminPassword1!');

      final disabled = await adminService.setUserActive(
        userId: alice.id!,
        active: false,
      );
      expect(disabled.active, isFalse);

      await auth.logout();
      await expectLater(
        () => auth.login(email: alice.email, password: 'AlicePassword1!'),
        throwsA(isA<AuthException>()),
      );

      await auth.login(email: admin.email, password: 'AdminPassword1!');
      final enabled = await adminService.setUserActive(
        userId: alice.id!,
        active: true,
      );
      expect(enabled.active, isTrue);

      await auth.logout();
      final logged = await auth.login(
        email: alice.email,
        password: 'AlicePassword1!',
      );
      expect(logged.id, alice.id);
    });

    test('supprimer un utilisateur supprime aussi les données de son foyer', () async {
      await householdRepo.insertMember(
        HouseholdMember(
          userId: alice.id!,
          name: 'Alice',
          allergies: const ['arachide'],
        ),
      );
      await householdRepo.insertMember(
        HouseholdMember(
          userId: bob.id!,
          name: 'Bob',
          diets: const ['végétarien'],
        ),
      );

      await auth.login(email: admin.email, password: 'AdminPassword1!');
      await adminService.deleteUser(alice.id!);

      expect(await repo.findById(alice.id!), isNull);
      expect(await householdRepo.listMembers(alice.id!), isEmpty);
      expect(await repo.findById(bob.id!), isNotNull);
      expect((await householdRepo.listMembers(bob.id!)).length, 1);
    });

    test('impossible de désactiver ou supprimer le dernier administrateur', () async {
      await auth.login(email: admin.email, password: 'AdminPassword1!');

      await expectLater(
        () => adminService.setUserActive(userId: admin.id!, active: false),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.deleteUser(admin.id!),
        throwsA(isA<AdminException>()),
      );

      // Si un deuxième admin actif existe, le premier peut être désactivé ou supprimé.
      final digest = await PasswordHasher().hash('Admin2Password1!');
      final secondAdminId = await repo.insertUser(
        AppUser(
          name: 'Admin Secondaire',
          email: 'admin2@test.fr',
          passwordHash: digest.hash,
          passwordSalt: digest.salt,
          role: UserRole.admin,
          active: true,
        ),
      );

      final disabledSecond = await adminService.setUserActive(
        userId: secondAdminId,
        active: false,
      );
      expect(disabledSecond.active, isFalse);

      // Le dernier admin encore actif reste protégé contre la désactivation et la suppression.
      await expectLater(
        () => adminService.setUserActive(userId: admin.id!, active: false),
        throwsA(isA<AdminException>()),
      );
      await expectLater(
        () => adminService.deleteUser(admin.id!),
        throwsA(isA<AdminException>()),
      );

      // Le second admin (inactif) peut être supprimé car admin.id reste actif.
      await adminService.deleteUser(secondAdminId);
      expect(await repo.findById(secondAdminId), isNull);
    });

    test('revokeAllSessions efface la session courante et invalide les sessions antérieures', () async {
      // Simule une session précédente d'Alice avec biométrie.
      final alicePriorStorage = InMemorySessionStorage();
      final aliceAuth = AuthService(
        repository: repo,
        sessionStorage: alicePriorStorage,
        biometricAuthenticator: _FakeBiometricAuthenticator(),
      );
      await aliceAuth.login(email: alice.email, password: 'AlicePassword1!');
      await aliceAuth.enableBiometricUnlock(userId: alice.id!);
      expect(await alicePriorStorage.readUserId(), alice.id);
      expect(await alicePriorStorage.readSessionEpoch(), 1);

      // L'admin se connecte et révoque toutes les sessions.
      await auth.login(email: admin.email, password: 'AdminPassword1!');
      await auth.enableBiometricUnlock(userId: admin.id!);
      await adminService.revokeAllSessions();

      expect(userSession.currentUser, isNull);
      expect(await session.readUserId(), isNull);
      expect(await session.readBiometricUserId(), isNull);
      expect((await repo.readSecurityState()).sessionEpoch, 2);

      // L'ancienne session d'Alice (époque 1) ne peut plus restaurer ni déverrouiller par biométrie.
      expect(await aliceAuth.restoreSession(), isNull);
      expect(await alicePriorStorage.readUserId(), isNull);

      final staleBiometricStorage = InMemorySessionStorage(
        initialUserId: alice.id,
        initialBiometricUserId: alice.id,
        initialSessionEpoch: 1,
      );
      final staleAuth = AuthService(
        repository: repo,
        sessionStorage: staleBiometricStorage,
        biometricAuthenticator: _FakeBiometricAuthenticator(),
      );
      await expectLater(
        () => staleAuth.unlockWithBiometrics(),
        throwsA(isA<AuthException>()),
      );
      expect(await staleBiometricStorage.readUserId(), isNull);
      expect(await staleBiometricStorage.readBiometricUserId(), isNull);

      // Une nouvelle connexion après révocation fonctionne normalement.
      final freshLogin = await auth.login(
        email: admin.email,
        password: 'AdminPassword1!',
      );
      expect(freshLogin.id, admin.id);
      expect(await session.readSessionEpoch(), 2);
      expect(await auth.restoreSession(), isNotNull);
    });
  });

  group('Interface Admin (widget tests)', () {
    Future<(PanierMalinApp, AuthService, HouseholdRepository, UserRepository)>
        buildApp() async {
      await initializeDateFormatting('fr_FR');
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.close);
      final session = InMemorySessionStorage();
      final userSession = UserSession();
      final repo = UserRepository(db);
      final householdRepo = HouseholdRepository(db);
      final auth = UsersModule.createAuthService(
        db: db,
        sessionStorage: session,
        userSession: userSession,
        hasher: PasswordHasher(iterations: 1000),
      );
      final householdService = UsersModule.createHouseholdService(
        db: db,
        userSession: userSession,
      );
      final recipeService = RecipesModule.createService(
        db: db,
        stock: DemoStockGateway(),
        household: UsersModule.createHouseholdGateway(householdService),
        shopping: DemoShoppingGateway(),
      );
      await seedDemoRecipesIfEmpty(recipeService.repository, 1);

      await auth.seedInitialAdmin(
        const AdminSeedConfig(
          name: 'Admin Chef',
          email: 'admin@panier.fr',
          password: 'AdminPassword1!',
        ),
      );
      final user = await auth.signUp(
        name: 'Claire Demo',
        email: 'claire@panier.fr',
        password: 'ClairePassword1!',
      );
      await householdRepo.insertMember(
        HouseholdMember(
          userId: user.id!,
          name: 'Claire',
          allergies: const ['arachide'],
        ),
      );
      await auth.logout();

      final app = PanierMalinApp(
        service: recipeService,
        authService: auth,
        householdService: householdService,
      );
      return (app, auth, householdRepo, repo);
    }

    Future<void> pumpSettled(WidgetTester tester) async {
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await tester.pump();
        if (i >= 3 &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
    }

    testWidgets('même écran de connexion : admin ouvre AdminScreen, utilisateur ouvre HomeShell', (tester) async {
      late PanierMalinApp app;
      late UserRepository userRepo;
      await tester.runAsync(() async {
        (app, _, _, userRepo) = await buildApp();
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpSettled(tester);
      });

      // Connexion utilisateur normal -> HomeShell.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adresse e-mail'),
        'claire@panier.fr',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mot de passe'),
        'ClairePassword1!',
      );
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Se connecter'));
        await pumpSettled(tester);
      });

      await waitFor(tester, find.text('Foyer'));
      expect(find.text('Foyer'), findsOneWidget);
      expect(find.text('Administration'), findsNothing);

      // Déconnexion puis connexion admin sur le même écran -> AdminScreen.
      await tester.tap(find.byTooltip('Se déconnecter'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Se déconnecter'));
        await pumpSettled(tester);
      });

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adresse e-mail'),
        'admin@panier.fr',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mot de passe'),
        'AdminPassword1!',
      );
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Se connecter'));
        await pumpSettled(tester);
      });

      await waitFor(tester, find.text('Claire Demo'));
      expect(find.text('Administration'), findsOneWidget);
      expect(find.text('Claire Demo'), findsOneWidget);
      expect(find.text('Admin Chef (vous)'), findsOneWidget);

      // Les données de démo de Claire s'écrivent en arrière-plan : les laisser finir
      // avant que la base soit fermée.
      await tester.runAsync(() async {
        final claire = await userRepo.findByEmail('claire@panier.fr');
        final key = 'demo.history_seeded.${claire!.id}';
        for (var i = 0; i < 200 && await app.service.repository.getSetting(key) == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      });
    });

    testWidgets('recherche, confirmation de désactivation, suppression et révocation des sessions', (tester) async {
      late PanierMalinApp app;
      late HouseholdRepository householdRepo;
      late UserRepository userRepo;
      await tester.runAsync(() async {
        (app, _, householdRepo, userRepo) = await buildApp();
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpSettled(tester);
      });

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adresse e-mail'),
        'admin@panier.fr',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mot de passe'),
        'AdminPassword1!',
      );
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Se connecter'));
        await pumpSettled(tester);
      });

      await waitFor(tester, find.text('Claire Demo'));

      // Recherche filtrante.
      await tester.runAsync(() async {
        await tester.enterText(
          find.widgetWithText(TextField, 'Rechercher un utilisateur'),
          'claire',
        );
        await pumpSettled(tester);
      });
      await waitFor(tester, find.text('Admin Chef (vous)'), gone: true);
      expect(find.text('Claire Demo'), findsOneWidget);
      expect(find.text('Admin Chef (vous)'), findsNothing);

      // Désactivation avec dialogue de confirmation (annuler puis confirmer).
      await tester.tap(find.widgetWithText(TextButton, 'Désactiver'));
      await tester.pumpAndSettle();
      expect(find.text('Désactiver ce compte ?'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Annuler'));
      await tester.pumpAndSettle();
      expect(find.text('Actif'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Désactiver'));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Désactiver'));
        await pumpSettled(tester);
      });
      await waitFor(tester, find.text('Désactivé'));
      expect(find.text('Désactivé'), findsOneWidget);

      // Réactivation directe.
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(TextButton, 'Réactiver'));
        await pumpSettled(tester);
      });
      await waitFor(tester, find.text('Actif'));
      expect(find.text('Actif'), findsOneWidget);

      // Suppression avec dialogue de confirmation et suppression du foyer.
      final claireBefore = await tester.runAsync(
        () => userRepo.findByEmail('claire@panier.fr'),
      );
      expect(claireBefore, isNotNull);

      await tester.tap(find.widgetWithText(TextButton, 'Supprimer'));
      await tester.pumpAndSettle();
      expect(find.text('Supprimer cet utilisateur ?'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Supprimer'));
        await pumpSettled(tester);
      });

      await waitFor(tester, find.text('Claire Demo'), gone: true);
      expect(find.text('Claire Demo'), findsNothing);
      final claireAfter = await tester.runAsync(
        () => userRepo.findByEmail('claire@panier.fr'),
      );
      final claireHousehold = await tester.runAsync(
        () => householdRepo.listMembers(claireBefore!.id!),
      );
      expect(claireAfter, isNull);
      expect(claireHousehold, isEmpty);

      // Effacer la recherche : il ne reste que le dernier admin, boutons désactivés.
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Effacer la recherche'));
        await pumpSettled(tester);
      });
      expect(
        find.text('Dernier administrateur : désactivation et suppression impossibles.'),
        findsOneWidget,
      );

      // Révocation globale des sessions avec dialogue de confirmation.
      await tester.tap(find.text('Révoquer toutes les sessions'));
      await tester.pumpAndSettle();
      expect(find.text('Révoquer toutes les sessions ?'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Révoquer'));
        await pumpSettled(tester);
      });

      // Retour à l'écran de connexion.
      await waitFor(tester, find.widgetWithText(FilledButton, 'Se connecter'));
      await tester.runAsync(() => pumpSettled(tester));
      expect(find.widgetWithText(FilledButton, 'Se connecter'), findsOneWidget);
      expect(find.text('Administration'), findsNothing);
    });
  });
}
