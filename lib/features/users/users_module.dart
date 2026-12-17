import 'dart:math';

import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:sqflite/sqflite.dart';

import '../recipes/integration/gateways.dart';
import 'data/household_repository.dart';
import 'data/user_repository.dart';
import 'logic/password_hasher.dart';
import 'services/admin_service.dart';
import 'services/auth_service.dart';
import 'services/biometric_authenticator.dart';
import 'services/captcha_verifier.dart';
import 'services/household_service.dart';
import 'services/password_reset_email_sender.dart';
import 'services/profile_photo_picker.dart';
import 'services/session_storage.dart';
import 'services/social_auth_client.dart';
import 'services/user_sensor_settings.dart';
import 'services/user_sensor_devices.dart';
import 'services/user_session.dart';
import 'viewmodels/admin_view_model.dart';
import 'viewmodels/auth_view_model.dart';
import 'viewmodels/household_view_model.dart';
import 'viewmodels/user_sensor_view_model.dart';

/// Branchement de la gestion 1 (Utilisateurs et Foyer) dans l'application.
class UsersModule {
  UsersModule._();

  static AuthService createAuthService({
    required Database db,
    SessionStorage? sessionStorage,
    UserSession? userSession,
    PasswordHasher? hasher,
    BiometricAuthenticator? biometricAuthenticator,
    SocialAuthClient? socialAuthClient,
    CaptchaVerifier? captchaVerifier,
    PasswordResetEmailSender? resetEmailSender,
    Random? random,
    DateTime Function()? clock,
  }) =>
      AuthService(
        repository: UserRepository(db),
        sessionStorage: sessionStorage ?? SecureSessionStorage(),
        userSession: userSession,
        hasher: hasher,
        biometricAuthenticator: biometricAuthenticator,
        socialAuthClient: socialAuthClient,
        captchaVerifier: captchaVerifier,
        resetEmailSender: resetEmailSender,
        random: random,
        clock: clock,
      );

  static HouseholdService createHouseholdService({
    required Database db,
    required UserSession userSession,
    DateTime Function()? clock,
  }) =>
      HouseholdService(
        repository: HouseholdRepository(db),
        userSession: userSession,
        clock: clock,
      );

  static HouseholdGateway createHouseholdGateway(
    HouseholdService householdService,
  ) =>
      LocalHouseholdGateway(householdService);

  /// Réglages des capteurs persistés dans la base locale (défaut : tous actifs).
  static UserSensorSettingsStore createUserSensorSettingsStore(
    UserRepository repository,
  ) =>
      SqliteUserSensorSettingsStore(repository);

  static AdminService createAdminService({
    required Database db,
    required UserSession userSession,
    SessionStorage? sessionStorage,
    SocialAuthClient? socialAuthClient,
    DateTime Function()? clock,
  }) =>
      AdminService(
        repository: UserRepository(db),
        userSession: userSession,
        sessionStorage: sessionStorage ?? SecureSessionStorage(),
        socialAuthClient: socialAuthClient,
        clock: clock,
      );

  static List<SingleChildWidget> providers(
    AuthService authService, {
    HouseholdService? householdService,
    AdminService? adminService,
    ProfilePhotoPicker? photoPicker,
    UserSensorDevices? sensorDevices,
    UserSensorSettingsStore? sensorSettings,
    bool restoreOnStart = true,
  }) {
    final household = householdService ??
        createHouseholdService(
          db: authService.repository.db,
          userSession: authService.userSession,
        );
    final admin = adminService ??
        createAdminService(
          db: authService.repository.db,
          userSession: authService.userSession,
          sessionStorage: authService.sessionStorage,
        );
    final picker = photoPicker ?? DeviceProfilePhotoPicker();
    final sensors =
        sensorSettings ?? createUserSensorSettingsStore(authService.repository);
    final devices = sensorDevices ?? UserSensorDevices.device();

    return [
      Provider<AuthService>.value(value: authService),
      Provider<HouseholdService>.value(value: household),
      Provider<AdminService>.value(value: admin),
      Provider<ProfilePhotoPicker>.value(value: picker),
      Provider<UserSensorDevices>.value(value: devices),
      ChangeNotifierProvider<AuthViewModel>(
        create: (_) {
          final vm = AuthViewModel(authService);
          if (restoreOnStart) vm.restoreSession();
          return vm;
        },
      ),
      ChangeNotifierProvider<HouseholdViewModel>(
        create: (_) => HouseholdViewModel(household)..load(),
      ),
      ChangeNotifierProvider<AdminViewModel>(
        create: (_) => AdminViewModel(admin),
      ),
      ChangeNotifierProvider<UserSensorViewModel>(
        create: (_) => UserSensorViewModel(
          store: sensors,
          accelerometer: devices.accelerometer,
          gyroscope: devices.gyroscope,
          faces: devices.faces,
        ),
      ),
    ];
  }
}
