import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/dashboard.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/recipes/data/demo_recipes.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/recipes_module.dart';
import 'package:panier_malin/features/users/data/user_repository.dart';
import 'package:panier_malin/features/users/logic/password_hasher.dart';
import 'package:panier_malin/features/users/services/auth_service.dart';
import 'package:panier_malin/features/users/services/biometric_authenticator.dart';
import 'package:panier_malin/features/users/services/session_storage.dart';
import 'package:panier_malin/features/users/users_module.dart';
import 'package:panier_malin/features/users/viewmodels/auth_view_model.dart';
import 'package:panier_malin/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('Stockage biométrique sans données biométriques', () {
    test('SecureSessionStorage stocke uniquement l\'identifiant du compte', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues({});
      final storage = SecureSessionStorage();

      expect(await storage.readBiometricUserId(), isNull);
      await storage.writeBiometricUserId(7);
      expect(await storage.readBiometricUserId(), 7);
      await storage.clearBiometricUserId();
      expect(await storage.readBiometricUserId(), isNull);
    });
  });

  group('AuthService et AuthViewModel — biométrie', () {
    late Database db;
    late InMemorySessionStorage session;
    late UserRepository repo;
    late FakeBiometricAuthenticator biometric;
    late AuthService auth;
    late AuthViewModel vm;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      session = InMemorySessionStorage();
      repo = UserRepository(db);
      biometric = FakeBiometricAuthenticator();
      auth = AuthService(
        repository: repo,
        sessionStorage: session,
        hasher: PasswordHasher(iterations: 1000),
        biometricAuthenticator: biometric,
      );
      vm = AuthViewModel(auth);
    });

    tearDown(() => db.close());

    test('opt-in puis déverrouillage au lancement suivant', () async {
      final user = await auth.signUp(
        name: 'Sonia Ben Salah',
        email: 'sonia@example.com',
        password: 'Password123!',
      );
      await vm.restoreSession();

      final enabled = await vm.enableBiometricUnlock();
      expect(enabled, isTrue);
      expect(vm.biometricEnabled, isTrue);
      expect(await session.readBiometricUserId(), user.id);

      // Lancement suivant : session non ouverte directement, déverrouillage proposé.
      final nextLaunchVm = AuthViewModel(auth);
      await nextLaunchVm.restoreSession();
      expect(nextLaunchVm.isAuthenticated, isFalse);
      expect(nextLaunchVm.canUnlockWithBiometrics, isTrue);
      expect(nextLaunchVm.biometricPendingUser?.id, user.id);

      final unlocked = await nextLaunchVm.unlockWithBiometrics();
      expect(unlocked, isTrue);
      expect(nextLaunchVm.isAuthenticated, isTrue);
      expect(nextLaunchVm.currentUser?.id, user.id);
      expect(nextLaunchVm.biometricPendingUser, isNull);
    });

    test('opt-out depuis le profil désactive le déverrouillage au lancement suivant', () async {
      await auth.signUp(
        name: 'Sonia',
        email: 'sonia@example.com',
        password: 'Password123!',
      );
      await vm.restoreSession();
      expect(await vm.enableBiometricUnlock(), isTrue);

      await vm.disableBiometricUnlock();
      expect(vm.biometricEnabled, isFalse);
      expect(await session.readBiometricUserId(), isNull);

      final nextLaunchVm = AuthViewModel(auth);
      await nextLaunchVm.restoreSession();
      expect(nextLaunchVm.isAuthenticated, isTrue);
      expect(nextLaunchVm.canUnlockWithBiometrics, isFalse);
    });

    test('activation refusée si capteur absent, rien d\'enregistré, verrouillé ou annulé', () async {
      await auth.signUp(
        name: 'Karim',
        email: 'karim@example.com',
        password: 'Password123!',
      );
      await vm.restoreSession();

      biometric.availability = BiometricAvailability.noSensor;
      expect(await vm.enableBiometricUnlock(), isFalse);
      expect(vm.error, 'Aucun capteur biométrique détecté sur cet appareil.');
      expect(await session.readBiometricUserId(), isNull);

      biometric.availability = BiometricAvailability.nothingEnrolled;
      expect(await vm.enableBiometricUnlock(), isFalse);
      expect(
        vm.error,
        'Aucune empreinte ni reconnaissance faciale enregistrée sur cet appareil.',
      );
      expect(await session.readBiometricUserId(), isNull);

      biometric.availability = BiometricAvailability.available;
      biometric.nextOutcome = BiometricAuthOutcome.lockedOut;
      expect(await vm.enableBiometricUnlock(), isFalse);
      expect(vm.error, contains('temporairement bloquée'));
      expect(await session.readBiometricUserId(), isNull);

      biometric.nextOutcome = BiometricAuthOutcome.canceled;
      expect(await vm.enableBiometricUnlock(), isFalse);
      expect(vm.error, 'Activation biométrique annulée.');
      expect(await session.readBiometricUserId(), isNull);
    });

    test('échecs au déverrouillage (noSensor, nothingEnrolled, lockout, cancel) avec repli mot de passe', () async {
      final user = await auth.signUp(
        name: 'Mehdi',
        email: 'mehdi@example.com',
        password: 'Password123!',
      );
      await auth.enableBiometricUnlock(userId: user.id!);

      final nextVm = AuthViewModel(auth);
      await nextVm.restoreSession();
      expect(nextVm.canUnlockWithBiometrics, isTrue);

      biometric.availability = BiometricAvailability.noSensor;
      expect(await nextVm.unlockWithBiometrics(), isFalse);
      expect(nextVm.error, 'Aucun capteur biométrique détecté sur cet appareil.');
      expect(nextVm.isAuthenticated, isFalse);

      biometric.availability = BiometricAvailability.nothingEnrolled;
      expect(await nextVm.unlockWithBiometrics(), isFalse);
      expect(
        nextVm.error,
        'Aucune empreinte ni reconnaissance faciale enregistrée sur cet appareil.',
      );
      expect(nextVm.isAuthenticated, isFalse);

      biometric.availability = BiometricAvailability.available;
      biometric.nextOutcome = BiometricAuthOutcome.lockedOut;
      expect(await nextVm.unlockWithBiometrics(), isFalse);
      expect(nextVm.error, contains('temporairement bloquée'));
      expect(nextVm.isAuthenticated, isFalse);

      biometric.nextOutcome = BiometricAuthOutcome.canceled;
      expect(await nextVm.unlockWithBiometrics(), isFalse);
      expect(nextVm.error, contains('annulée'));
      expect(nextVm.isAuthenticated, isFalse);

      // Repli mot de passe toujours disponible et fonctionnel.
      final loginOk = await nextVm.login(
        email: 'mehdi@example.com',
        password: 'Password123!',
      );
      expect(loginOk, isTrue);
      expect(nextVm.isAuthenticated, isTrue);
      expect(nextVm.currentUser?.id, user.id);
    });

    test('compte désactivé fait échouer le déverrouillage biométrique', () async {
      final user = await auth.signUp(
        name: 'Leila',
        email: 'leila@example.com',
        password: 'Password123!',
      );
      await auth.enableBiometricUnlock(userId: user.id!);

      final nextVm = AuthViewModel(auth);
      await nextVm.restoreSession();
      expect(nextVm.canUnlockWithBiometrics, isTrue);

      // Désactivation entre l'ouverture de l'écran et la tentative biométrique.
      await repo.updateUser(user.copyWith(active: false));
      biometric.nextOutcome = BiometricAuthOutcome.success;

      expect(await nextVm.unlockWithBiometrics(), isFalse);
      expect(
        nextVm.error,
        'Ce compte est désactivé. Contactez un administrateur.',
      );
      expect(nextVm.isAuthenticated, isFalse);
      expect(await session.readUserId(), isNull);
      expect(await session.readBiometricUserId(), isNull);

      // Au lancement suivant, aucune session biométrique ne subsiste.
      final relaunchVm = AuthViewModel(auth);
      await relaunchVm.restoreSession();
      expect(relaunchVm.isAuthenticated, isFalse);
      expect(relaunchVm.canUnlockWithBiometrics, isFalse);
    });

    test('compte supprimé fait échouer le déverrouillage biométrique', () async {
      final user = await auth.signUp(
        name: 'Tarek',
        email: 'tarek@example.com',
        password: 'Password123!',
      );
      await auth.enableBiometricUnlock(userId: user.id!);

      final nextVm = AuthViewModel(auth);
      await nextVm.restoreSession();
      expect(nextVm.canUnlockWithBiometrics, isTrue);

      await repo.deleteUser(user.id!);
      biometric.nextOutcome = BiometricAuthOutcome.success;

      expect(await nextVm.unlockWithBiometrics(), isFalse);
      expect(nextVm.error, contains('supprimé'));
      expect(nextVm.isAuthenticated, isFalse);
      expect(await session.readUserId(), isNull);
      expect(await session.readBiometricUserId(), isNull);
    });
  });

  group('Écrans Profil et Connexion — biométrie', () {
    Future<(PanierMalinApp, AuthService, InMemorySessionStorage, FakeBiometricAuthenticator)>
        buildApp() async {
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
      final biometric = FakeBiometricAuthenticator();
      final authService = UsersModule.createAuthService(
        db: db,
        sessionStorage: session,
        hasher: PasswordHasher(iterations: 1000),
        biometricAuthenticator: biometric,
      );
      final app = PanierMalinApp(
        service: recipeService,
        authService: authService,
      );
      return (app, authService, session, biometric);
    }

    Future<void> pumpUntilSettled(WidgetTester tester) async {
      for (var i = 0; i < 15; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    }

    testWidgets('activation dans Mon compte puis déverrouillage au lancement suivant avec repli mot de passe',
        (tester) async {
      late PanierMalinApp app;
      late AuthService auth;
      late InMemorySessionStorage session;
      late FakeBiometricAuthenticator biometric;
      await tester.runAsync(() async {
        (app, auth, session, biometric) = await buildApp();
        await auth.signUp(
          name: 'Claire Dupont',
          email: 'claire@example.com',
          password: 'Password123!',
        );
      });

      // Premier lancement : connectée, active "Empreinte / reconnaissance faciale".
      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });

      await tester.tap(find.text('Mon compte'));
      await tester.pumpAndSettle();

      expect(find.text('Empreinte / reconnaissance faciale'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Empreinte / reconnaissance faciale'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(await session.readBiometricUserId(), 1);
      expect(biometric.authenticateCalls, 1);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Deuxième lancement avec le même stockage sécurisé : propose le déverrouillage biométrique.
      final db = auth.repository.db;
      final recipeService2 = RecipesModule.createService(
        db: db,
        stock: DemoStockGateway(),
        household: DemoHouseholdGateway(),
        shopping: DemoShoppingGateway(),
      );
      final auth2 = UsersModule.createAuthService(
        db: db,
        sessionStorage: session,
        hasher: PasswordHasher(iterations: 1000),
        biometricAuthenticator: biometric,
      );
      final app2 = PanierMalinApp(
        key: UniqueKey(),
        service: recipeService2,
        authService: auth2,
      );

      await tester.runAsync(() async {
        await tester.pumpWidget(app2);
        await pumpUntilSettled(tester);
      });

      expect(find.text('Empreinte / reconnaissance faciale'), findsOneWidget);
      expect(find.text('Claire Dupont'), findsOneWidget);
      expect(find.text('Se connecter'), findsOneWidget);

      // Annulation : reste sur l'écran de connexion avec message et mot de passe disponible.
      biometric.nextOutcome = BiometricAuthOutcome.canceled;
      await tester.runAsync(() async {
        await tester.tap(find.text('Empreinte / reconnaissance faciale'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('annulée'), findsOneWidget);
      expect(find.text('Se connecter'), findsOneWidget);

      // Déverrouillage réussi : ouvre l'accueil connecté.
      biometric.nextOutcome = BiometricAuthOutcome.success;
      await tester.runAsync(() async {
        await tester.tap(find.text('Empreinte / reconnaissance faciale'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Claire Dupont'), findsOneWidget);
      expect(dashboard, findsOneWidget); // intégration : l'accueil connecté est le tableau de bord
    });

    testWidgets('opt-in refusé dans Mon compte si aucun capteur puis désactivation',
        (tester) async {
      late PanierMalinApp app;
      late AuthService auth;
      late InMemorySessionStorage session;
      late FakeBiometricAuthenticator biometric;
      await tester.runAsync(() async {
        (app, auth, session, biometric) = await buildApp();
        await auth.signUp(
          name: 'Claire Dupont',
          email: 'claire@example.com',
          password: 'Password123!',
        );
      });

      biometric.availability = BiometricAvailability.noSensor;
      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });

      await tester.tap(find.text('Mon compte'));
      await tester.pumpAndSettle();

      expect(
        find.text('Aucun capteur biométrique détecté sur cet appareil'),
        findsOneWidget,
      );

      await tester.runAsync(() async {
        await tester.tap(find.text('Empreinte / reconnaissance faciale'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(
        find.text('Aucun capteur biométrique détecté sur cet appareil.'),
        findsOneWidget,
      );
      expect(await session.readBiometricUserId(), isNull);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
          .clearSnackBars();
      await tester.pumpAndSettle();

      // Activation quand disponible, puis désactivation depuis Mon compte.
      biometric.availability = BiometricAvailability.available;
      await tester.runAsync(() async {
        await tester.tap(find.text('Empreinte / reconnaissance faciale'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();
      expect(await session.readBiometricUserId(), 1);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
          .clearSnackBars();
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.text('Empreinte / reconnaissance faciale'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();
      expect(await session.readBiometricUserId(), isNull);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last))
          .clearSnackBars();
      await tester.pumpAndSettle();
    });
  });
}
