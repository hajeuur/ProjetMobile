import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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
import 'package:panier_malin/features/users/users_module.dart';
import 'package:panier_malin/features/users/viewmodels/auth_view_model.dart';
import 'package:panier_malin/features/users/logic/panier_captcha.dart';
import 'package:panier_malin/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('Schéma et migration SQLite', () {
    test('AppDatabase crée users et household_members', () async {
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.close);

      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final names = {for (final r in tables) r['name'] as String};
      expect(names, containsAll(['recipes', 'users', 'household_members']));
    });

    test('migration v1 -> v2 ajoute users et household_members sans perte', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onConfigure: (d) => d.execute('PRAGMA foreign_keys = ON'),
          onCreate: (d, _) async {
            await RecipeSchema.create(d);
            await d.insert('recipes', {
              'user_id': 1,
              'title': 'Soupe v1',
              'base_servings': 2,
              'source': 'personal',
              'created_at': DateTime(2026, 1, 1).toIso8601String(),
            });
          },
        ),
      );
      addTearDown(db.close);

      await UsersSchema.upgrade(db, 1, AppDatabase.version);

      final recipes = await db.query('recipes');
      expect(recipes.length, 1);
      expect(recipes.first['title'], 'Soupe v1');

      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      );
      final names = {for (final r in tables) r['name'] as String};
      expect(names, containsAll(['users', 'household_members', 'auth_security_state', 'password_reset_codes']));
    });
  });

  group('Hachage PBKDF2 et stockage sécurisé', () {
    test('sel unique par hachage et vérification stricte', () async {
      final hasher = PasswordHasher();
      final d1 = await hasher.hash('Secret123!');
      final d2 = await hasher.hash('Secret123!');

      expect(d1.salt, isNot(d2.salt));
      expect(d1.hash, isNot(d2.hash));
      expect(d1.hash, isNot('Secret123!'));
      expect(
        await hasher.verify('Secret123!', hash: d1.hash, salt: d1.salt),
        isTrue,
      );
      expect(
        await hasher.verify('MauvaisMotDePasse', hash: d1.hash, salt: d1.salt),
        isFalse,
      );
    });

    test('SecureSessionStorage lit, écrit et efface avec FlutterSecureStorage mocké', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues({});
      final storage = SecureSessionStorage();

      expect(await storage.readUserId(), isNull);
      await storage.writeUserId(42);
      expect(await storage.readUserId(), 42);
      await storage.clear();
      expect(await storage.readUserId(), isNull);
    });
  });

  group('AuthService et AuthViewModel', () {
    late Database db;
    late InMemorySessionStorage session;
    late UserRepository repo;
    late AuthService auth;
    late AuthViewModel vm;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      session = InMemorySessionStorage();
      repo = UserRepository(db);
      auth = AuthService(
        repository: repo,
        sessionStorage: session,
        hasher: PasswordHasher(iterations: 1000),
      );
      vm = AuthViewModel(auth);
    });

    tearDown(() => db.close());

    test('inscription réussie : mot de passe haché et session enregistrée', () async {
      final ok = await vm.signUp(
        name: 'Alice Martin',
        email: 'Alice@Example.com',
        password: 'Password123!',
      );

      expect(ok, isTrue);
      expect(vm.error, isNull);
      expect(vm.isAuthenticated, isTrue);
      expect(vm.currentUser!.email, 'alice@example.com');
      expect(vm.currentUser!.role, UserRole.user);
      expect(vm.currentUser!.passwordHash, isNotNull);
      expect(vm.currentUser!.passwordHash, isNot('Password123!'));
      expect(vm.currentUser!.passwordSalt, isNotNull);
      expect(await session.readUserId(), vm.currentUser!.id);
    });

    test('e-mail en double refusé (insensible à la casse)', () async {
      await auth.signUp(
        name: 'Alice',
        email: 'alice@example.com',
        password: 'Password123!',
      );
      await session.clear();

      final ok = await vm.signUp(
        name: 'Alice 2',
        email: 'ALICE@example.com',
        password: 'AutrePassword1!',
      );

      expect(ok, isFalse);
      expect(vm.error, 'Un compte existe déjà avec cet e-mail.');
      expect(await session.readUserId(), isNull);
    });

    test('mauvais mot de passe refusé', () async {
      await auth.signUp(
        name: 'Bob',
        email: 'bob@example.com',
        password: 'Password123!',
      );
      await session.clear();

      final ok = await vm.login(
        email: 'bob@example.com',
        password: 'WrongPassword!',
      );

      expect(ok, isFalse);
      expect(vm.error, 'E-mail ou mot de passe incorrect.');
      expect(vm.isAuthenticated, isFalse);
      expect(await session.readUserId(), isNull);
    });

    test('compte désactivé refusé à la connexion et nettoyé à la restauration', () async {
      final user = await auth.signUp(
        name: 'Sam',
        email: 'sam@example.com',
        password: 'Password123!',
      );
      await repo.updateUser(user.copyWith(active: false));
      await session.clear();

      final loginOk = await vm.login(
        email: 'sam@example.com',
        password: 'Password123!',
      );
      expect(loginOk, isFalse);
      expect(
        vm.error,
        'Ce compte est désactivé. Contactez un administrateur.',
      );

      // Si une session existait avant la désactivation, elle est effacée.
      await session.writeUserId(user.id!);
      await vm.restoreSession();
      expect(vm.isAuthenticated, isFalse);
      expect(await session.readUserId(), isNull);
    });

    test('restauration de session et déconnexion', () async {
      final created = await auth.signUp(
        name: 'Nadia',
        email: 'nadia@example.com',
        password: 'Password123!',
      );

      final restoredVm = AuthViewModel(auth);
      await restoredVm.restoreSession();
      expect(restoredVm.isAuthenticated, isTrue);
      expect(restoredVm.currentUser!.id, created.id);
      expect(restoredVm.currentUser!.email, 'nadia@example.com');

      await restoredVm.logout();
      expect(restoredVm.isAuthenticated, isFalse);
      expect(restoredVm.currentUser, isNull);
      expect(await session.readUserId(), isNull);
    });
  });

  group('Écrans d\'authentification', () {
    Future<(PanierMalinApp, AuthService, InMemorySessionStorage)> buildApp({
      int? initialUserId,
      bool seedUser = false,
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
      final session = InMemorySessionStorage(initialUserId: initialUserId);
      final authService = UsersModule.createAuthService(
        db: db,
        sessionStorage: session,
        hasher: PasswordHasher(iterations: 1000),
      );
      if (seedUser) {
        final u = await authService.signUp(
          name: 'Claire Dupont',
          email: 'claire@example.com',
          password: 'Password123!',
        );
        if (initialUserId == null) {
          await session.clear();
        } else {
          await session.writeUserId(u.id!);
        }
      }
      final app = PanierMalinApp(
        service: recipeService,
        authService: authService,
      );
      return (app, authService, session);
    }

    Future<void> pumpUntilSettled(WidgetTester tester) async {
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await tester.pump();
        if (i >= 3 &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty) {
          break;
        }
      }
    }

    testWidgets('ouvre sur l\'écran de connexion quand déconnecté avec validations en français', (tester) async {
      late PanierMalinApp app;
      await tester.runAsync(() async {
        (app, _, _) = await buildApp();
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });

      expect(find.text('Se connecter'), findsOneWidget);
      expect(find.text('Créer un compte'), findsOneWidget);

      await tester.tap(find.text('Se connecter'));
      await tester.pump();

      expect(find.text("L'adresse e-mail est obligatoire."), findsOneWidget);
      expect(find.text('Le mot de passe est obligatoire.'), findsOneWidget);
    });

    testWidgets('inscription puis déconnexion revient à la connexion', (tester) async {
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
        'Yanis Ben Ali',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adresse e-mail'),
        'yanis@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mot de passe'),
        'Password123!',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirmer le mot de passe'),
        'Password123!',
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Je ne suis pas un robot'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();
      final instructionFinder = find.byWidgetPredicate(
        (w) => w is Text && (w.data?.startsWith('Mettez ') ?? false),
      );
      final instruction = tester.widget<Text>(instructionFinder).data!;
      for (final cat in CaptchaFoodCategory.values) {
        final match = RegExp(
          '(\\d+)\\s+(?:${RegExp.escape(cat.plural)}|${RegExp.escape(cat.singular)})',
        ).firstMatch(instruction);
        if (match == null) continue;
        var needed = int.parse(match.group(1)!);
        for (final item in PanierCaptchaGenerator.catalog.where((i) => i.category == cat)) {
          if (needed <= 0) break;
          final tile = find.text(item.name);
          if (tile.evaluate().isNotEmpty) {
            await tester.tap(tile.first);
            await tester.pump();
            needed--;
          }
        }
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

      await tester.runAsync(() async {
        await tester.tap(find.text('Créer mon compte'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Yanis Ben Ali'), findsOneWidget);
      expect(find.text('Mon compte'), findsOneWidget);
      expect(dashboard, findsOneWidget); // intégration : l'accueil connecté est le tableau de bord

      await tester.tap(find.text('Mon compte'));
      await tester.pumpAndSettle();
      expect(find.text('yanis@example.com'), findsOneWidget);

      await tester.tap(find.text('Se déconnecter'));
      await tester.pumpAndSettle();
      expect(find.text('Se déconnecter ?'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Se déconnecter'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Se connecter'), findsOneWidget);
    });

    testWidgets('restaure la session au démarrage et ouvre l\'accueil connecté', (tester) async {
      late PanierMalinApp app;
      await tester.runAsync(() async {
        (app, _, _) = await buildApp(initialUserId: 1, seedUser: true);
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });

      expect(find.text('Claire Dupont'), findsOneWidget);
      expect(dashboard, findsOneWidget); // intégration : l'accueil connecté est le tableau de bord
    });
  });
}
