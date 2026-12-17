import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/dashboard.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/recipes/data/demo_recipes.dart';
import 'package:panier_malin/features/recipes/data/recipe_repository.dart';
import 'package:panier_malin/features/recipes/data/themealdb_api.dart';
import 'package:panier_malin/features/recipes/integration/demo_gateways.dart';
import 'package:panier_malin/features/recipes/recipes_module.dart';
import 'package:panier_malin/features/recipes/services/recipe_service.dart';
import 'package:panier_malin/features/recipes/viewmodels/recipe_list_view_model.dart';
import 'package:panier_malin/features/users/logic/password_hasher.dart';
import 'package:panier_malin/features/users/models/household_member.dart';
import 'package:panier_malin/features/users/services/auth_service.dart';
import 'package:panier_malin/features/users/services/household_service.dart';
import 'package:panier_malin/features/users/services/profile_photo_picker.dart';
import 'package:panier_malin/features/users/services/session_storage.dart';
import 'package:panier_malin/features/users/services/user_session.dart';
import 'package:panier_malin/features/users/users_module.dart';
import 'package:panier_malin/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('Profil utilisateur et mot de passe', () {
    late Database db;
    late UserSession userSession;
    late AuthService auth;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      userSession = UserSession();
      auth = UsersModule.createAuthService(
        db: db,
        sessionStorage: InMemorySessionStorage(),
        userSession: userSession,
        hasher: PasswordHasher(iterations: 1000),
      );
    });

    tearDown(() => db.close());

    test('mise à jour nom, e-mail, photo et refus d\'un e-mail déjà pris', () async {
      final alice = await auth.signUp(
        name: 'Alice',
        email: 'alice@example.com',
        password: 'Password123!',
      );
      await auth.signUp(
        name: 'Bob',
        email: 'bob@example.com',
        password: 'Password123!',
      );

      final updated = await auth.updateProfile(
        userId: alice.id!,
        name: 'Alice Martin',
        email: 'Alice.Martin@Example.com',
        photoPath: '/tmp/avatar_alice.jpg',
      );
      expect(updated.name, 'Alice Martin');
      expect(updated.email, 'alice.martin@example.com');
      expect(updated.photoPath, '/tmp/avatar_alice.jpg');

      final cleared = await auth.updateProfile(
        userId: alice.id!,
        name: 'Alice Martin',
        email: 'alice.martin@example.com',
        clearPhoto: true,
      );
      expect(cleared.photoPath, isNull);

      expect(
        () => auth.updateProfile(
          userId: alice.id!,
          name: 'Alice Martin',
          email: 'BOB@example.com',
        ),
        throwsA(isA<AuthException>()),
      );
    });

    test('changement de mot de passe vérifie l\'ancien mot de passe', () async {
      final user = await auth.signUp(
        name: 'Sami',
        email: 'sami@example.com',
        password: 'OldPassword1!',
      );

      await expectLater(
        () => auth.changePassword(
          userId: user.id!,
          currentPassword: 'WrongPassword!',
          newPassword: 'NewPassword1!',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            'Le mot de passe actuel est incorrect.',
          ),
        ),
      );

      await auth.changePassword(
        userId: user.id!,
        currentPassword: 'OldPassword1!',
        newPassword: 'NewPassword1!',
      );

      await auth.logout();
      await expectLater(
        () => auth.login(email: 'sami@example.com', password: 'OldPassword1!'),
        throwsA(isA<AuthException>()),
      );
      final loggedIn = await auth.login(
        email: 'sami@example.com',
        password: 'NewPassword1!',
      );
      expect(loggedIn.id, user.id);
    });
  });

  group('Foyer et HouseholdGateway', () {
    late Database db;
    late UserSession userSession;
    late AuthService auth;
    late HouseholdService householdService;
    late LocalHouseholdGateway gateway;

    setUp(() async {
      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      userSession = UserSession();
      auth = UsersModule.createAuthService(
        db: db,
        sessionStorage: InMemorySessionStorage(),
        userSession: userSession,
        hasher: PasswordHasher(iterations: 1000),
      );
      householdService = UsersModule.createHouseholdService(
        db: db,
        userSession: userSession,
      );
      gateway = LocalHouseholdGateway(householdService);
    });

    tearDown(() => db.close());

    test('foyer vide : allergies vides, régimes vides, 2000 kcal et 0 membre', () async {
      await auth.signUp(
        name: 'Nadia',
        email: 'nadia@example.com',
        password: 'Password123!',
      );

      final profile = await gateway.commonProfile();
      expect(profile.allergies, isEmpty);
      expect(profile.diets, isEmpty);
      expect(profile.dailyCaloriesPerPerson, HouseholdMember.defaultCalorieTarget);
      expect(profile.memberCount, 0);
    });

    test('union des allergies, intersection des régimes et moyenne calorique', () async {
      final user = await auth.signUp(
        name: 'Nadia',
        email: 'nadia@example.com',
        password: 'Password123!',
      );
      expect(gateway.currentUserId, user.id);

      await householdService.addMember(
        name: 'Nadia',
        allergies: ['arachide', 'lactose'],
        diets: ['halal', 'sans gluten'],
        calorieTarget: 1900,
      );
      await householdService.addMember(
        name: 'Karim',
        allergies: ['gluten', 'arachide'],
        diets: ['halal', 'vegetarien'],
        calorieTarget: 2500,
      );

      final profile = await gateway.commonProfile();
      expect(profile.allergies, {'arachide', 'lactose', 'gluten'});
      expect(profile.diets, {'halal'});
      expect(profile.dailyCaloriesPerPerson, 2200);
      expect(profile.memberCount, 2);

      // Si un troisième membre n'a pas 'halal', l'intersection devient vide.
      final third = await householdService.addMember(
        name: 'Ines',
        allergies: ['sesame'],
        diets: ['vegetarien'],
        calorieTarget: 1600,
      );
      final updatedProfile = await gateway.commonProfile();
      expect(updatedProfile.allergies, {'arachide', 'lactose', 'gluten', 'sesame'});
      expect(updatedProfile.diets, isEmpty);
      expect(updatedProfile.dailyCaloriesPerPerson, 2000);
      expect(updatedProfile.memberCount, 3);

      // Suppression du troisième membre.
      await householdService.deleteMember(third.id!);
      final afterDelete = await gateway.commonProfile();
      expect(afterDelete.diets, {'halal'});
      expect(afterDelete.memberCount, 2);
    });

    test('modifier une allergie du foyer change les suggestions de recettes', () async {
      final user = await auth.signUp(
        name: 'Yanis',
        email: 'yanis@example.com',
        password: 'Password123!',
      );
      final recipeService = RecipeService(
        repository: RecipeRepository(db),
        api: TheMealDbApi(
          client: MockClient((_) async => http.Response('{"meals":null}', 200)),
          cache: ApiCache(db),
        ),
        stock: DemoStockGateway(),
        household: gateway,
        shopping: DemoShoppingGateway(),
      );
      await seedDemoRecipesIfEmpty(recipeService.repository, user.id!);

      final listVm = RecipeListViewModel(recipeService);

      // Sans allergie : Poulet sauce cacahuète est autorisé.
      final member = await householdService.addMember(
        name: 'Yanis',
        allergies: const [],
        diets: const ['halal'],
        calorieTarget: 2200,
      );
      await listVm.load();
      expect(
        listVm.items.any((i) => i.recipe.title == 'Poulet sauce cacahuète'),
        isTrue,
      );
      expect(listVm.hiddenCount, 0);

      // Ajout de l'allergie 'arachide' : Poulet sauce cacahuète est masqué.
      await householdService.updateMember(
        member.copyWith(allergies: const ['arachide']),
      );
      await listVm.load();
      expect(
        listVm.items.any((i) => i.recipe.title == 'Poulet sauce cacahuète'),
        isFalse,
      );
      expect(listVm.hiddenCount, greaterThanOrEqualTo(1));

      // Retrait de l'allergie : la recette réapparaît.
      await householdService.updateMember(
        member.copyWith(allergies: const []),
      );
      await listVm.load();
      expect(
        listVm.items.any((i) => i.recipe.title == 'Poulet sauce cacahuète'),
        isTrue,
      );
    });
  });

  group('Écrans Profil et Foyer', () {
    Future<void> pumpUntilSettled(WidgetTester tester) async {
      for (var i = 0; i < 15; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    }

    Future<(PanierMalinApp, AuthService, FakeProfilePhotoPicker)> buildApp() async {
      await initializeDateFormatting('fr_FR');
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(db.close);

      final userSession = UserSession();
      final sessionStorage = InMemorySessionStorage();
      final authService = UsersModule.createAuthService(
        db: db,
        sessionStorage: sessionStorage,
        userSession: userSession,
        hasher: PasswordHasher(iterations: 1000),
      );
      final user = await authService.signUp(
        name: 'Claire Dupont',
        email: 'claire@example.com',
        password: 'Password123!',
      );
      final householdService = UsersModule.createHouseholdService(
        db: db,
        userSession: userSession,
      );
      final gateway = UsersModule.createHouseholdGateway(householdService);
      final recipeService = RecipesModule.createService(
        db: db,
        stock: DemoStockGateway(),
        household: gateway,
        shopping: DemoShoppingGateway(),
      );
      await seedDemoRecipesIfEmpty(recipeService.repository, user.id!);

      final photoPicker = FakeProfilePhotoPicker(
        nextPath: '/fake/front_camera_photo.jpg',
      );
      final app = PanierMalinApp(
        service: recipeService,
        authService: authService,
        householdService: householdService,
        photoPicker: photoPicker,
      );
      return (app, authService, photoPicker);
    }

    testWidgets('édition profil (nom, photo caméra frontale) et ajout membre avec allergie filtre les recettes', (tester) async {
      late PanierMalinApp app;
      late AuthService authService;
      late FakeProfilePhotoPicker photoPicker;

      await tester.runAsync(() async {
        (app, authService, photoPicker) = await buildApp();
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(app);
        await pumpUntilSettled(tester);
      });

      // Au départ aucune allergie : Poulet sauce cacahuète est visible dans la liste.
      expect(find.text('Claire Dupont'), findsOneWidget);

      // Ouvre Mon compte -> Modifier le profil.
      await tester.tap(find.text('Mon compte'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Modifier le profil'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Changer la photo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Prendre une photo (caméra frontale)'));
      await tester.pumpAndSettle();
      expect(photoPicker.lastSource, ProfilePhotoSource.frontCamera);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nom complet'),
        'Claire Martin',
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Enregistrer'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Claire Martin'), findsOneWidget);
      expect(
        authService.userSession.currentUser?.photoPath,
        '/fake/front_camera_photo.jpg',
      );

      // Ouvre Gérer le foyer et ajoute un membre allergique à l'arachide.
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Gérer le foyer'));
      await tester.tap(find.text('Gérer le foyer'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ajouter un membre'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nom du membre'),
        'Léo',
      );
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'Arachide'));
      await tester.tap(find.widgetWithText(FilterChip, 'Arachide'));
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'Halal'));
      await tester.tap(find.widgetWithText(FilterChip, 'Halal'));

      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Ajouter'));
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Ajouter'));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();

      expect(find.text('Léo'), findsOneWidget);
      expect(find.text('Allergies (union)'), findsOneWidget);

      // Retourne à l'accueil (tableau de bord), puis ouvre la gestion Recettes :
      // le filtre foyer masque Poulet sauce cacahuète.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byType(BackButton));
        await pumpUntilSettled(tester);
      });
      await tester.pumpAndSettle();
      expect(dashboard, findsOneWidget);
      await openGestion(tester, 'Recettes');

      expect(find.textContaining('1 masquées'), findsOneWidget);
      expect(find.text('Poulet sauce cacahuète'), findsNothing);
    });
  });
}
