import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../data/user_repository.dart';
import '../logic/auth_validators.dart';
import '../logic/password_hasher.dart';
import '../models/user.dart';
import 'admin_seed_config.dart';
import 'biometric_authenticator.dart';
import 'captcha_verifier.dart';
import 'password_reset_email_sender.dart';
import 'session_storage.dart';
import 'social_auth_client.dart';
import 'user_session.dart';

/// Erreur métier d'authentification destinée à l'affichage utilisateur.
class AuthException implements Exception {
  const AuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Statut d'une tentative de connexion sociale.
enum SocialLoginStatus {
  authenticated,
  needsEmail,
  emailConflict,
}

/// Détails d'un conflit d'adresse e-mail lors d'une connexion sociale.
class SocialEmailConflict {
  const SocialEmailConflict({
    required this.pendingAccount,
    required this.email,
    required this.hasPassword,
    required this.existingProviders,
  });

  final SocialAccountInfo pendingAccount;
  final String email;
  final bool hasPassword;
  final List<AuthProvider> existingProviders;
}

/// Résultat structuré d'une connexion Google ou Facebook.
class SocialLoginOutcome {
  const SocialLoginOutcome._({
    required this.status,
    this.user,
    this.pendingAccount,
    this.conflict,
  });

  const SocialLoginOutcome.authenticated(AppUser user)
      : this._(status: SocialLoginStatus.authenticated, user: user);

  const SocialLoginOutcome.needsEmail(SocialAccountInfo pendingAccount)
      : this._(status: SocialLoginStatus.needsEmail, pendingAccount: pendingAccount);

  SocialLoginOutcome.emailConflict(SocialEmailConflict conflict)
      : this._(
          status: SocialLoginStatus.emailConflict,
          pendingAccount: conflict.pendingAccount,
          conflict: conflict,
        );

  final SocialLoginStatus status;
  final AppUser? user;
  final SocialAccountInfo? pendingAccount;
  final SocialEmailConflict? conflict;
}

/// Informations retournées après l'envoi d'un code de réinitialisation.
class PasswordResetRequestInfo {
  const PasswordResetRequestInfo({
    required this.email,
    required this.expiresAt,
    required this.resendAvailableAt,
    required this.remainingSendsInWindow,
  });

  final String email;
  final DateTime expiresAt;
  final DateTime resendAvailableAt;
  final int remainingSendsInWindow;
}

/// Service d'authentification locale, biométrique et sociale avec gestion de session.
class AuthService {
  AuthService({
    required this.repository,
    required this.sessionStorage,
    UserSession? userSession,
    PasswordHasher? hasher,
    BiometricAuthenticator? biometricAuthenticator,
    SocialAuthClient? socialAuthClient,
    CaptchaVerifier? captchaVerifier,
    PasswordResetEmailSender? resetEmailSender,
    Random? random,
    DateTime Function()? clock,
  })  : userSession = userSession ?? UserSession(),
        _hasher = hasher ?? PasswordHasher(),
        _biometric = biometricAuthenticator ?? LocalBiometricAuthenticator(),
        _socialAuth = socialAuthClient ?? DeviceSocialAuthClient(),
        _clock = clock ?? DateTime.now,
        _random = random ?? Random.secure(),
        _resetEmailSender = resetEmailSender ?? EmailJsPasswordResetSender() {
    _captchaVerifier = captchaVerifier ??
        LocalPanierCaptchaVerifier(
          random: _random,
          clock: _clock,
          stateStore: SqliteCaptchaStateStore(repository),
        );
  }

  static const int failedLoginsBeforeCaptcha = 3;
  static const Duration resetCodeTtl = Duration(minutes: 10);
  static const Duration resetResendCooldown = Duration(seconds: 60);
  static const Duration resetResendWindow = Duration(minutes: 30);
  static const int maxResetVerifyAttempts = 5;
  static const int maxResetSendsPerWindow = 3;

  final UserRepository repository;
  final SessionStorage sessionStorage;
  final UserSession userSession;
  final PasswordHasher _hasher;
  final BiometricAuthenticator _biometric;
  final SocialAuthClient _socialAuth;
  final PasswordResetEmailSender _resetEmailSender;
  final Random _random;
  final DateTime Function() _clock;
  late final CaptchaVerifier _captchaVerifier;

  CaptchaVerifier get captchaVerifier => _captchaVerifier;
  bool get isPasswordResetEmailConfigured => _resetEmailSender.isConfigured;
  String? get missingPasswordResetEmailConfigMessage =>
      _resetEmailSender.missingConfigMessage;

  Future<int> getFailedLoginAttempts() async {
    final state = await repository.readSecurityState();
    return state.failedLoginAttempts;
  }

  Future<bool> isLoginCaptchaRequired() async =>
      (await getFailedLoginAttempts()) >= failedLoginsBeforeCaptcha;

  /// Crée le premier administrateur à partir de `env.json` si configuré et si
  /// aucun compte administrateur n'existe encore.
  Future<AppUser?> seedAdminIfConfigured([AdminSeedConfig? config]) =>
      seedInitialAdmin(config ?? AdminSeedConfig.fromEnvironment());

  Future<AppUser?> seedInitialAdmin(AdminSeedConfig config) async {
    if (!config.isConfigured) return null;

    final nameError = AuthValidators.name(config.effectiveName);
    if (nameError != null) throw AuthException(nameError);
    final emailError = AuthValidators.email(config.email);
    if (emailError != null) throw AuthException(emailError);
    final passwordError = AuthValidators.newPassword(config.password);
    if (passwordError != null) throw AuthException(passwordError);

    final adminCount = await repository.countAdmins();
    if (adminCount > 0) return null;

    final normalizedEmail = AuthValidators.normalizeEmail(config.email);
    final existing = await repository.findByEmail(normalizedEmail);
    if (existing != null) return null;

    final digest = await _hasher.hash(config.password);
    final now = _clock();
    final admin = AppUser(
      name: config.effectiveName,
      email: normalizedEmail,
      passwordHash: digest.hash,
      passwordSalt: digest.salt,
      provider: AuthProvider.email,
      role: UserRole.admin,
      active: true,
      createdAt: now,
      updatedAt: now,
    );

    try {
      final id = await repository.insertUser(admin);
      return admin.copyWith(id: id);
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) return null;
      rethrow;
    }
  }

  Future<AppUser> signUp({
    required String name,
    required String email,
    required String password,
    String? captchaToken,
    bool requireCaptcha = false,
  }) async {
    if (requireCaptcha || captchaToken != null) {
      final verified =
          captchaToken != null && await _captchaVerifier.consumeToken(captchaToken);
      if (!verified) {
        throw const AuthException('Veuillez valider le contrôle anti-robot.');
      }
    }

    final nameError = AuthValidators.name(name);
    if (nameError != null) throw AuthException(nameError);
    final emailError = AuthValidators.email(email);
    if (emailError != null) throw AuthException(emailError);
    final passwordError = AuthValidators.newPassword(password);
    if (passwordError != null) throw AuthException(passwordError);

    final normalizedEmail = AuthValidators.normalizeEmail(email);
    final existing = await repository.findByEmail(normalizedEmail);
    if (existing != null) {
      throw const AuthException('Un compte existe déjà avec cet e-mail.');
    }

    final digest = await _hasher.hash(password);
    final now = _clock();
    final user = AppUser(
      name: name.trim(),
      email: normalizedEmail,
      passwordHash: digest.hash,
      passwordSalt: digest.salt,
      provider: AuthProvider.email,
      role: UserRole.user,
      active: true,
      createdAt: now,
      updatedAt: now,
    );

    final int id;
    try {
      id = await repository.insertUser(user);
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const AuthException('Un compte existe déjà avec cet e-mail.');
      }
      rethrow;
    }

    final previousBiometricId = await sessionStorage.readBiometricUserId();
    if (previousBiometricId != null && previousBiometricId != id) {
      await sessionStorage.clearBiometricUserId();
    }
    final security = await repository.readSecurityState();
    await sessionStorage.writeUserId(id);
    await sessionStorage.writeSessionEpoch(security.sessionEpoch);
    final created = user.copyWith(id: id);
    userSession.setUser(created);
    return created;
  }

  Future<AppUser> login({
    required String email,
    required String password,
    String? captchaToken,
  }) async {
    final emailError = AuthValidators.email(email);
    if (emailError != null) throw AuthException(emailError);
    final passwordError = AuthValidators.passwordRequired(password);
    if (passwordError != null) throw AuthException(passwordError);

    final security = await repository.readSecurityState();
    if (security.failedLoginAttempts >= failedLoginsBeforeCaptcha) {
      final verified =
          captchaToken != null && await _captchaVerifier.consumeToken(captchaToken);
      if (!verified) {
        throw const AuthException('Veuillez valider le contrôle anti-robot.');
      }
    }

    final normalizedEmail = AuthValidators.normalizeEmail(email);
    final user = await repository.findByEmail(normalizedEmail);
    if (user == null) {
      await _recordFailedLogin();
      throw const AuthException('E-mail ou mot de passe incorrect.');
    }

    if (user.passwordHash == null || user.passwordSalt == null) {
      await _recordFailedLogin();
      throw const AuthException(
        'Ce compte utilise une connexion externe sans mot de passe.',
      );
    }

    final valid = await _hasher.verify(
      password,
      hash: user.passwordHash!,
      salt: user.passwordSalt!,
    );
    if (!valid) {
      await _recordFailedLogin();
      throw const AuthException('E-mail ou mot de passe incorrect.');
    }

    if (!user.active) {
      throw const AuthException(
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    }

    await _resetFailedLogins();
    await _activateSession(user);
    return user;
  }

  Future<void> _recordFailedLogin() async {
    final current = await repository.readSecurityState();
    await repository.saveSecurityState(
      current.copyWith(failedLoginAttempts: current.failedLoginAttempts + 1),
    );
  }

  Future<void> _resetFailedLogins() async {
    final current = await repository.readSecurityState();
    if (current.failedLoginAttempts == 0) return;
    await repository.saveSecurityState(
      current.copyWith(failedLoginAttempts: 0),
    );
  }

  Future<void> _activateSession(AppUser user) async {
    final userId = user.id!;
    final previousBiometricId = await sessionStorage.readBiometricUserId();
    if (previousBiometricId != null && previousBiometricId != userId) {
      await sessionStorage.clearBiometricUserId();
    }
    final security = await repository.readSecurityState();
    await sessionStorage.writeUserId(userId);
    await sessionStorage.writeSessionEpoch(security.sessionEpoch);
    userSession.setUser(user);
  }

  bool isSocialConfigured(AuthProvider provider) =>
      _socialAuth.isConfigured(provider);

  String? missingSocialConfigMessage(AuthProvider provider) =>
      _socialAuth.missingConfigMessage(provider);

  Future<List<AuthProvider>> listLinkedProviders(int userId) =>
      repository.listLinkedProviders(userId);

  /// Lance la connexion via Google ou Facebook.
  ///
  /// Retourne :
  /// - [SocialLoginStatus.authenticated] si le couple `(provider, provider_id)`
  ///   est déjà lié ou si un nouveau compte local est créé ;
  /// - [SocialLoginStatus.needsEmail] si Facebook ne renvoie pas d'adresse e-mail ;
  /// - [SocialLoginStatus.emailConflict] si l'e-mail appartient déjà à un compte
  ///   local (la liaison automatique est refusée tant que l'utilisateur n'a pas
  ///   confirmé son identité sur le compte existant).
  Future<SocialLoginOutcome> signInWithSocial(AuthProvider provider) async {
    if (provider == AuthProvider.email) {
      throw ArgumentError('Un fournisseur social est requis.');
    }

    final result = await _socialAuth.authenticate(provider);
    if (result.status != SocialAuthStatus.success || result.account == null) {
      throw AuthException(
        result.message ?? 'Connexion ${provider.label} impossible.',
      );
    }

    final account = result.account!;
    final existingByProvider = await repository.findByProvider(
      account.provider,
      account.providerId,
    );
    if (existingByProvider != null) {
      if (!existingByProvider.active) {
        throw const AuthException(
          'Ce compte est désactivé. Contactez un administrateur.',
        );
      }
      await _activateSession(existingByProvider);
      return SocialLoginOutcome.authenticated(existingByProvider);
    }

    final rawEmail = account.email?.trim();
    if (rawEmail == null || rawEmail.isEmpty) {
      return SocialLoginOutcome.needsEmail(account);
    }

    return _resolveSocialAccountWithEmail(account, rawEmail);
  }

  /// Poursuit une connexion Facebook lorsque l'e-mail n'a pas été fourni par Meta.
  Future<SocialLoginOutcome> submitMissingSocialEmail({
    required SocialAccountInfo pendingAccount,
    required String email,
  }) async {
    final emailError = AuthValidators.email(email);
    if (emailError != null) throw AuthException(emailError);

    final normalizedEmail = AuthValidators.normalizeEmail(email);
    return _resolveSocialAccountWithEmail(
      pendingAccount.copyWith(email: normalizedEmail),
      normalizedEmail,
    );
  }

  Future<SocialLoginOutcome> _resolveSocialAccountWithEmail(
    SocialAccountInfo account,
    String rawEmail,
  ) async {
    final emailError = AuthValidators.email(rawEmail);
    if (emailError != null) throw AuthException(emailError);
    final normalizedEmail = AuthValidators.normalizeEmail(rawEmail);
    final accountWithEmail = account.copyWith(email: normalizedEmail);

    final existingByEmail = await repository.findByEmail(normalizedEmail);
    if (existingByEmail != null) {
      final linked = await repository.listLinkedProviders(existingByEmail.id!);
      final hasPassword = existingByEmail.passwordHash != null &&
          existingByEmail.passwordSalt != null;
      return SocialLoginOutcome.emailConflict(
        SocialEmailConflict(
          pendingAccount: accountWithEmail,
          email: normalizedEmail,
          hasPassword: hasPassword,
          existingProviders: linked,
        ),
      );
    }

    final now = _clock();
    final name = _resolveSocialDisplayName(accountWithEmail, normalizedEmail);
    final user = AppUser(
      name: name,
      email: normalizedEmail,
      provider: accountWithEmail.provider,
      providerId: accountWithEmail.providerId,
      role: UserRole.user,
      active: true,
      createdAt: now,
      updatedAt: now,
    );

    final int id;
    try {
      id = await repository.insertSocialUser(user);
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const AuthException('Un compte existe déjà avec cet e-mail.');
      }
      rethrow;
    }

    final created = user.copyWith(id: id);
    await _activateSession(created);
    return SocialLoginOutcome.authenticated(created);
  }

  /// Confirme l'identité d'un compte existant par mot de passe avant de lui
  /// lier le compte social en attente.
  Future<AppUser> confirmSocialLinkWithPassword({
    required SocialAccountInfo pendingAccount,
    required String password,
  }) async {
    final passwordError = AuthValidators.passwordRequired(password);
    if (passwordError != null) throw AuthException(passwordError);

    final rawEmail = pendingAccount.email?.trim() ?? '';
    final emailError = AuthValidators.email(rawEmail);
    if (emailError != null) throw AuthException(emailError);

    final normalizedEmail = AuthValidators.normalizeEmail(rawEmail);
    final existingUser = await repository.findByEmail(normalizedEmail);
    if (existingUser == null) {
      throw const AuthException('Compte introuvable.');
    }

    if (existingUser.passwordHash == null ||
        existingUser.passwordSalt == null) {
      throw const AuthException(
        'Ce compte utilise une connexion externe sans mot de passe.',
      );
    }

    final valid = await _hasher.verify(
      password,
      hash: existingUser.passwordHash!,
      salt: existingUser.passwordSalt!,
    );
    if (!valid) {
      throw const AuthException('E-mail ou mot de passe incorrect.');
    }

    if (!existingUser.active) {
      throw const AuthException(
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    }

    await _linkPendingAccountToUser(
      userId: existingUser.id!,
      account: pendingAccount,
    );
    await _activateSession(existingUser);
    return existingUser;
  }

  /// Confirme l'identité d'un compte existant via un fournisseur social déjà lié
  /// avant de lui associer le nouveau compte social.
  Future<AppUser> confirmSocialLinkWithExistingProvider({
    required SocialAccountInfo pendingAccount,
    required AuthProvider existingProvider,
  }) async {
    if (existingProvider == AuthProvider.email) {
      throw ArgumentError('Un fournisseur social déjà lié est requis.');
    }

    final rawEmail = pendingAccount.email?.trim() ?? '';
    final emailError = AuthValidators.email(rawEmail);
    if (emailError != null) throw AuthException(emailError);

    final normalizedEmail = AuthValidators.normalizeEmail(rawEmail);
    final existingUser = await repository.findByEmail(normalizedEmail);
    if (existingUser == null) {
      throw const AuthException('Compte introuvable.');
    }

    final verification = await _socialAuth.authenticate(existingProvider);
    if (verification.status != SocialAuthStatus.success ||
        verification.account == null) {
      throw AuthException(
        verification.message ??
            'Vérification ${existingProvider.label} annulée.',
      );
    }

    final verifiedOwner = await repository.findByProvider(
      existingProvider,
      verification.account!.providerId,
    );
    if (verifiedOwner == null || verifiedOwner.id != existingUser.id) {
      throw AuthException(
        'Le compte ${existingProvider.label} sélectionné ne correspond pas à ce profil.',
      );
    }

    if (!existingUser.active) {
      throw const AuthException(
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    }

    await _linkPendingAccountToUser(
      userId: existingUser.id!,
      account: pendingAccount,
    );
    await _activateSession(existingUser);
    return existingUser;
  }

  /// Lie explicitement Google ou Facebook à un utilisateur déjà connecté.
  Future<List<AuthProvider>> linkSocialAccount({
    required int userId,
    required AuthProvider provider,
  }) async {
    if (provider == AuthProvider.email) {
      throw ArgumentError('Un fournisseur social est requis.');
    }

    final user = await repository.findById(userId);
    if (user == null) {
      throw const AuthException('Compte introuvable.');
    }
    if (!user.active) {
      throw const AuthException(
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    }

    final currentLinks = await repository.listLinkedProviders(userId);
    if (currentLinks.contains(provider)) {
      throw AuthException(
        'Un compte ${provider.label} est déjà lié à ce profil.',
      );
    }

    final result = await _socialAuth.authenticate(provider);
    if (result.status != SocialAuthStatus.success || result.account == null) {
      throw AuthException(
        result.message ?? 'Liaison ${provider.label} annulée.',
      );
    }

    await _linkPendingAccountToUser(userId: userId, account: result.account!);
    return repository.listLinkedProviders(userId);
  }

  Future<void> _linkPendingAccountToUser({
    required int userId,
    required SocialAccountInfo account,
  }) async {
    final alreadyOwnedBy = await repository.findByProvider(
      account.provider,
      account.providerId,
    );
    if (alreadyOwnedBy != null) {
      if (alreadyOwnedBy.id == userId) {
        return;
      }
      throw AuthException(
        'Ce compte ${account.provider.label} est déjà associé à un autre utilisateur.',
      );
    }

    final currentLinks = await repository.listLinkedProviders(userId);
    if (currentLinks.contains(account.provider)) {
      throw AuthException(
        'Un autre compte ${account.provider.label} est déjà lié à ce profil.',
      );
    }

    try {
      await repository.linkSocialAccount(
        userId: userId,
        provider: account.provider,
        providerId: account.providerId,
        createdAt: _clock(),
      );
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw AuthException(
          'Ce compte ${account.provider.label} est déjà lié.',
        );
      }
      rethrow;
    }
  }

  String _resolveSocialDisplayName(
    SocialAccountInfo account,
    String normalizedEmail,
  ) {
    final candidate = account.name?.trim() ?? '';
    if (AuthValidators.name(candidate) == null) {
      return candidate;
    }
    final localPart = normalizedEmail.split('@').first.trim();
    if (AuthValidators.name(localPart) == null) {
      return localPart;
    }
    return 'Utilisateur ${account.provider.label}';
  }

  Future<bool> _isSessionEpochValid() async {
    final security = await repository.readSecurityState();
    final storedEpoch = await sessionStorage.readSessionEpoch();
    if (security.sessionEpoch > 1 && storedEpoch != security.sessionEpoch) {
      return false;
    }
    if (storedEpoch != null && storedEpoch < security.sessionEpoch) {
      return false;
    }
    return true;
  }

  /// Restaure la session depuis le stockage sécurisé si le compte existe et reste actif.
  ///
  /// Si l'utilisateur a activé le déverrouillage biométrique sur cet appareil,
  /// la session reste verrouillée jusqu'à confirmation biométrique ou mot de passe.
  Future<AppUser?> restoreSession() async {
    final userId = await sessionStorage.readUserId();
    if (userId == null) {
      userSession.setUser(null);
      return null;
    }

    if (!await _isSessionEpochValid()) {
      await sessionStorage.clear();
      await sessionStorage.clearBiometricUserId();
      userSession.setUser(null);
      return null;
    }

    final user = await repository.findById(userId);
    if (user == null || !user.active) {
      await sessionStorage.clear();
      await sessionStorage.clearBiometricUserId();
      userSession.setUser(null);
      return null;
    }

    final biometricUserId = await sessionStorage.readBiometricUserId();
    if (biometricUserId != null && biometricUserId == userId) {
      userSession.setUser(null);
      return null;
    }

    userSession.setUser(user);
    return user;
  }

  /// Retourne le compte en attente de déverrouillage biométrique s'il existe et reste actif.
  Future<AppUser?> getPendingBiometricUser() async {
    final biometricUserId = await sessionStorage.readBiometricUserId();
    final sessionUserId = await sessionStorage.readUserId();
    if (biometricUserId == null || sessionUserId != biometricUserId) {
      return null;
    }
    if (!await _isSessionEpochValid()) {
      await sessionStorage.clear();
      await sessionStorage.clearBiometricUserId();
      return null;
    }
    final user = await repository.findById(biometricUserId);
    if (user == null || !user.active) {
      await sessionStorage.clear();
      await sessionStorage.clearBiometricUserId();
      return null;
    }
    return user;
  }

  Future<bool> isBiometricEnabledForUser(int userId) async =>
      (await sessionStorage.readBiometricUserId()) == userId;

  Future<BiometricAvailability> checkBiometricAvailability() =>
      _biometric.checkAvailability();

  /// Active le déverrouillage biométrique pour le compte connecté après vérification locale.
  Future<void> enableBiometricUnlock({required int userId}) async {
    final user = await repository.findById(userId);
    if (user == null) {
      throw const AuthException('Compte introuvable.');
    }
    if (!user.active) {
      throw const AuthException(
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    }

    final outcome = await _biometric.authenticate(
      reason: 'Confirmez votre identité pour activer Empreinte / reconnaissance faciale.',
    );
    if (outcome != BiometricAuthOutcome.success) {
      throw AuthException(_biometricErrorMessage(outcome, enrolling: true));
    }

    await sessionStorage.writeBiometricUserId(userId);
  }

  /// Désactive le déverrouillage biométrique sur cet appareil.
  Future<void> disableBiometricUnlock() => sessionStorage.clearBiometricUserId();

  /// Déverrouille le compte opt-in via la biométrie après vérification en base.
  Future<AppUser> unlockWithBiometrics() async {
    final biometricUserId = await sessionStorage.readBiometricUserId();
    if (biometricUserId == null) {
      throw const AuthException(
        'Le déverrouillage biométrique n\'est pas activé sur cet appareil.',
      );
    }

    await _requireActiveBiometricUser(biometricUserId);

    final outcome = await _biometric.authenticate(
      reason: 'Déverrouillez votre compte PanierMalin.',
    );
    if (outcome != BiometricAuthOutcome.success) {
      throw AuthException(_biometricErrorMessage(outcome, enrolling: false));
    }

    final verifiedUser = await _requireActiveBiometricUser(biometricUserId);
    final security = await repository.readSecurityState();
    await sessionStorage.writeUserId(verifiedUser.id!);
    await sessionStorage.writeSessionEpoch(security.sessionEpoch);
    userSession.setUser(verifiedUser);
    return verifiedUser;
  }

  Future<AppUser> _requireActiveBiometricUser(int biometricUserId) async {
    if (!await _isSessionEpochValid()) {
      await sessionStorage.clear();
      await sessionStorage.clearBiometricUserId();
      userSession.setUser(null);
      throw const AuthException(
        'Votre session a été révoquée. Veuillez vous reconnecter.',
      );
    }
    final user = await repository.findById(biometricUserId);
    if (user == null) {
      await sessionStorage.clear();
      await sessionStorage.clearBiometricUserId();
      userSession.setUser(null);
      throw const AuthException(
        'Ce compte a été supprimé. Veuillez vous reconnecter avec un autre compte.',
      );
    }
    if (!user.active) {
      await sessionStorage.clear();
      await sessionStorage.clearBiometricUserId();
      userSession.setUser(null);
      throw const AuthException(
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    }
    return user;
  }

  String _biometricErrorMessage(
    BiometricAuthOutcome outcome, {
    required bool enrolling,
  }) {
    switch (outcome) {
      case BiometricAuthOutcome.noSensor:
        return 'Aucun capteur biométrique détecté sur cet appareil.';
      case BiometricAuthOutcome.nothingEnrolled:
        return 'Aucune empreinte ni reconnaissance faciale enregistrée sur cet appareil.';
      case BiometricAuthOutcome.lockedOut:
        return 'Biométrie temporairement bloquée après plusieurs échecs. Utilisez votre mot de passe.';
      case BiometricAuthOutcome.canceled:
        return enrolling
            ? 'Activation biométrique annulée.'
            : 'Vérification biométrique annulée. Vous pouvez utiliser votre mot de passe.';
      case BiometricAuthOutcome.unavailable:
        return 'La biométrie est temporairement indisponible. Utilisez votre mot de passe.';
      case BiometricAuthOutcome.failed:
        return 'Échec de la vérification biométrique. Utilisez votre mot de passe.';
      case BiometricAuthOutcome.success:
        return '';
    }
  }

  Future<void> logout() async {
    await sessionStorage.clear();
    await sessionStorage.clearBiometricUserId();
    userSession.setUser(null);
    await _socialAuth.signOut(AuthProvider.google);
    await _socialAuth.signOut(AuthProvider.facebook);
  }

  /// Met à jour le nom, l'adresse e-mail et/ou la photo du profil utilisateur.
  Future<AppUser> updateProfile({
    required int userId,
    required String name,
    required String email,
    String? photoPath,
    bool clearPhoto = false,
  }) async {
    final nameError = AuthValidators.name(name);
    if (nameError != null) throw AuthException(nameError);
    final emailError = AuthValidators.email(email);
    if (emailError != null) throw AuthException(emailError);

    final current = await repository.findById(userId);
    if (current == null) {
      throw const AuthException('Compte introuvable.');
    }

    final normalizedEmail = AuthValidators.normalizeEmail(email);
    final existing = await repository.findByEmail(normalizedEmail);
    if (existing != null && existing.id != userId) {
      throw const AuthException('Un compte existe déjà avec cet e-mail.');
    }

    final updated = current.copyWith(
      name: name.trim(),
      email: normalizedEmail,
      photoPath: photoPath,
      clearPhoto: clearPhoto,
      updatedAt: _clock(),
    );

    try {
      await repository.updateUser(updated);
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const AuthException('Un compte existe déjà avec cet e-mail.');
      }
      rethrow;
    }

    if (userSession.currentUser?.id == userId) {
      userSession.setUser(updated);
    }
    return updated;
  }

  /// Modifie le mot de passe après vérification du mot de passe actuel (pour les comptes locaux).
  Future<AppUser> changePassword({
    required int userId,
    String? currentPassword,
    required String newPassword,
  }) async {
    final passwordError = AuthValidators.newPassword(newPassword);
    if (passwordError != null) throw AuthException(passwordError);

    final current = await repository.findById(userId);
    if (current == null) {
      throw const AuthException('Compte introuvable.');
    }

    if (current.passwordHash != null && current.passwordSalt != null) {
      if (currentPassword == null || currentPassword.isEmpty) {
        throw const AuthException('Le mot de passe actuel est obligatoire.');
      }
      final valid = await _hasher.verify(
        currentPassword,
        hash: current.passwordHash!,
        salt: current.passwordSalt!,
      );
      if (!valid) {
        throw const AuthException('Le mot de passe actuel est incorrect.');
      }
    }

    final digest = await _hasher.hash(newPassword);
    final updated = current.copyWith(
      passwordHash: digest.hash,
      passwordSalt: digest.salt,
      updatedAt: _clock(),
    );
    await repository.updateUser(updated);

    if (userSession.currentUser?.id == userId) {
      userSession.setUser(updated);
    }
    return updated;
  }

  /// Génère et envoie un code de réinitialisation à 6 chiffres via EmailJS.
  ///
  /// Le code est haché avant stockage SQLite, valable 10 minutes et à usage unique.
  Future<PasswordResetRequestInfo> requestPasswordReset(String email) async {
    final emailError = AuthValidators.email(email);
    if (emailError != null) throw AuthException(emailError);

    final normalizedEmail = AuthValidators.normalizeEmail(email);
    final user = await repository.findByEmail(normalizedEmail);
    if (user == null) {
      throw const AuthException('Aucun compte trouvé avec cet e-mail.');
    }
    if (!user.active) {
      throw const AuthException(
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    }
    if (user.passwordHash == null || user.passwordSalt == null) {
      throw const AuthException(
        'Ce compte utilise une connexion externe sans mot de passe.',
      );
    }

    final now = _clock();
    final userId = user.id!;
    final latest = await repository.findLatestPasswordReset(userId);
    if (latest != null) {
      final elapsed = now.difference(latest.createdAt);
      if (elapsed < resetResendCooldown) {
        final remaining = (resetResendCooldown - elapsed).inSeconds.clamp(1, 60);
        throw AuthException(
          'Veuillez patienter $remaining s avant de renvoyer un code.',
        );
      }
    }

    final recentCount = await repository.countRecentPasswordResets(
      userId: userId,
      since: now.subtract(resetResendWindow),
    );
    if (recentCount >= maxResetSendsPerWindow) {
      throw const AuthException(
        'Nombre maximal de renvois atteint. Réessayez plus tard.',
      );
    }

    final code = _random.nextInt(1000000).toString().padLeft(6, '0');
    try {
      await _resetEmailSender.sendResetCode(
        toEmail: user.email,
        toName: user.name,
        code: code,
        expiresInMinutes: resetCodeTtl.inMinutes,
      );
    } on PasswordResetEmailException catch (e) {
      throw AuthException(e.message);
    }

    final digest = await _hasher.hash(code);
    final expiresAt = now.add(resetCodeTtl);
    await repository.createPasswordResetCode(
      userId: userId,
      codeHash: digest.hash,
      codeSalt: digest.salt,
      createdAt: now,
      expiresAt: expiresAt,
    );

    return PasswordResetRequestInfo(
      email: user.email,
      expiresAt: expiresAt,
      resendAvailableAt: now.add(resetResendCooldown),
      remainingSendsInWindow: (maxResetSendsPerWindow - (recentCount + 1))
          .clamp(0, maxResetSendsPerWindow),
    );
  }

  /// Vérifie le code à 6 chiffres (haché, non expiré, essais limités) et met à jour le mot de passe.
  Future<void> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final emailError = AuthValidators.email(email);
    if (emailError != null) throw AuthException(emailError);

    final cleanCode = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(cleanCode)) {
      throw const AuthException('Le code doit contenir 6 chiffres.');
    }

    final passwordError = AuthValidators.newPassword(newPassword);
    if (passwordError != null) throw AuthException(passwordError);

    final normalizedEmail = AuthValidators.normalizeEmail(email);
    final user = await repository.findByEmail(normalizedEmail);
    if (user == null) {
      throw const AuthException('Aucun compte trouvé avec cet e-mail.');
    }
    if (!user.active) {
      throw const AuthException(
        'Ce compte est désactivé. Contactez un administrateur.',
      );
    }

    final record = await repository.findLatestPasswordReset(user.id!);
    if (record == null || record.usedAt != null) {
      throw const AuthException(
        'Aucun code actif. Demandez un nouveau code.',
      );
    }

    final now = _clock();
    if (!now.isBefore(record.expiresAt)) {
      throw const AuthException(
        'Ce code de vérification a expiré. Demandez un nouveau code.',
      );
    }

    if (record.attempts >= maxResetVerifyAttempts) {
      throw const AuthException(
        'Trop de tentatives erronées. Demandez un nouveau code.',
      );
    }

    final valid = await _hasher.verify(
      cleanCode,
      hash: record.codeHash,
      salt: record.codeSalt,
    );
    if (!valid) {
      await repository.incrementPasswordResetAttempts(record.id);
      final nextAttempts = record.attempts + 1;
      if (nextAttempts >= maxResetVerifyAttempts) {
        await repository.markPasswordResetUsed(record.id, now);
        throw const AuthException(
          'Trop de tentatives erronées. Demandez un nouveau code.',
        );
      }
      final remaining = maxResetVerifyAttempts - nextAttempts;
      throw AuthException('Code incorrect. $remaining essai(s) restant(s).');
    }

    final digest = await _hasher.hash(newPassword);
    final updated = user.copyWith(
      passwordHash: digest.hash,
      passwordSalt: digest.salt,
      updatedAt: now,
    );
    await repository.updateUser(updated);
    await repository.markPasswordResetUsed(record.id, now);
    await _resetFailedLogins();
  }
}
