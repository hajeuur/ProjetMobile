import 'package:flutter/foundation.dart';

import '../models/user.dart';
import '../services/auth_service.dart';
import '../services/biometric_authenticator.dart';
import '../services/captcha_verifier.dart';
import '../services/social_auth_client.dart';

/// État d'authentification et de session pour l'interface utilisateur.
class AuthViewModel extends ChangeNotifier {
  AuthViewModel(this.service);

  final AuthService service;

  AppUser? currentUser;
  AppUser? biometricPendingUser;
  bool biometricEnabled = false;
  BiometricAvailability biometricAvailability = BiometricAvailability.available;
  List<AuthProvider> linkedProviders = const [];
  SocialAccountInfo? pendingSocialAccount;
  SocialEmailConflict? pendingSocialConflict;
  bool initializing = false;
  bool loading = false;
  bool loginCaptchaRequired = false;
  String? error;

  CaptchaVerifier get captchaVerifier => service.captchaVerifier;
  bool get isPasswordResetEmailConfigured =>
      service.isPasswordResetEmailConfigured;
  String? get missingPasswordResetEmailConfigMessage =>
      service.missingPasswordResetEmailConfigMessage;
  bool get isAuthenticated => currentUser != null;
  bool get canUnlockWithBiometrics =>
      !isAuthenticated && biometricPendingUser != null;
  bool isSocialConfigured(AuthProvider provider) =>
      service.isSocialConfigured(provider);
  String? missingSocialConfigMessage(AuthProvider provider) =>
      service.missingSocialConfigMessage(provider);

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  void clearPendingSocialState() {
    if (pendingSocialAccount == null && pendingSocialConflict == null) return;
    pendingSocialAccount = null;
    pendingSocialConflict = null;
    notifyListeners();
  }

  Future<void> restoreSession() async {
    initializing = true;
    error = null;
    notifyListeners();
    try {
      currentUser = await service.restoreSession();
      if (currentUser != null && currentUser!.id != null) {
        biometricPendingUser = null;
        biometricEnabled = await service.isBiometricEnabledForUser(
          currentUser!.id!,
        );
        linkedProviders = await service.listLinkedProviders(currentUser!.id!);
      } else {
        biometricPendingUser = await service.getPendingBiometricUser();
        biometricEnabled = biometricPendingUser != null;
        linkedProviders = const [];
      }
      loginCaptchaRequired = await service.isLoginCaptchaRequired();
    } catch (_) {
      currentUser = null;
      biometricPendingUser = null;
      biometricEnabled = false;
      linkedProviders = const [];
    } finally {
      initializing = false;
      notifyListeners();
    }
  }

  Future<void> refreshLoginSecurityState() async {
    try {
      loginCaptchaRequired = await service.isLoginCaptchaRequired();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> refreshLinkedProviders() async {
    final userId = currentUser?.id;
    if (userId == null) {
      linkedProviders = const [];
      notifyListeners();
      return;
    }
    try {
      linkedProviders = await service.listLinkedProviders(userId);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> refreshBiometricState() async {
    try {
      biometricAvailability = await service.checkBiometricAvailability();
      final userId = currentUser?.id;
      if (userId != null) {
        biometricEnabled = await service.isBiometricEnabledForUser(userId);
      } else {
        biometricPendingUser = await service.getPendingBiometricUser();
        biometricEnabled = biometricPendingUser != null;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<bool> signUp({
    required String name,
    required String email,
    required String password,
    String? captchaToken,
    bool requireCaptcha = false,
  }) =>
      _runAuthAction(
        () => service.signUp(
          name: name,
          email: email,
          password: password,
          captchaToken: captchaToken,
          requireCaptcha: requireCaptcha,
        ),
      );

  Future<bool> login({
    required String email,
    required String password,
    String? captchaToken,
  }) async {
    final ok = await _runAuthAction(
      () => service.login(
        email: email,
        password: password,
        captchaToken: captchaToken,
      ),
    );
    await refreshLoginSecurityState();
    return ok;
  }

  Future<PasswordResetRequestInfo?> requestPasswordReset(String email) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      return await service.requestPasswordReset(email);
    } on AuthException catch (e) {
      error = e.message;
      return null;
    } catch (e) {
      error = 'Opération impossible : $e';
      return null;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> confirmPasswordReset({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await service.confirmPasswordReset(
        email: email,
        code: code,
        newPassword: newPassword,
      );
      loginCaptchaRequired = await service.isLoginCaptchaRequired();
      return true;
    } on AuthException catch (e) {
      error = e.message;
      return false;
    } catch (e) {
      error = 'Opération impossible : $e';
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> unlockWithBiometrics() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      currentUser = await service.unlockWithBiometrics();
      biometricPendingUser = null;
      biometricEnabled = true;
      linkedProviders = currentUser?.id != null
          ? await service.listLinkedProviders(currentUser!.id!)
          : const [];
      return true;
    } on AuthException catch (e) {
      error = e.message;
      biometricPendingUser = await service.getPendingBiometricUser();
      biometricAvailability = await service.checkBiometricAvailability();
      if (biometricPendingUser == null) {
        biometricEnabled = false;
      }
      return false;
    } catch (e) {
      error = 'Opération impossible : $e';
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> enableBiometricUnlock() async {
    final userId = currentUser?.id;
    if (userId == null) {
      error = 'Aucun utilisateur connecté.';
      notifyListeners();
      return false;
    }
    loading = true;
    error = null;
    notifyListeners();
    try {
      await service.enableBiometricUnlock(userId: userId);
      biometricEnabled = true;
      biometricAvailability = await service.checkBiometricAvailability();
      return true;
    } on AuthException catch (e) {
      error = e.message;
      biometricAvailability = await service.checkBiometricAvailability();
      return false;
    } catch (e) {
      error = 'Opération impossible : $e';
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> disableBiometricUnlock() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await service.disableBiometricUnlock();
      biometricEnabled = false;
      biometricPendingUser = null;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> updateProfile({
    required String name,
    required String email,
    String? photoPath,
    bool clearPhoto = false,
  }) {
    final userId = currentUser?.id;
    if (userId == null) {
      error = 'Aucun utilisateur connecté.';
      notifyListeners();
      return Future.value(false);
    }
    return _runAuthAction(
      () => service.updateProfile(
        userId: userId,
        name: name,
        email: email,
        photoPath: photoPath,
        clearPhoto: clearPhoto,
      ),
    );
  }

  Future<bool> changePassword({
    String? currentPassword,
    required String newPassword,
  }) {
    final userId = currentUser?.id;
    if (userId == null) {
      error = 'Aucun utilisateur connecté.';
      notifyListeners();
      return Future.value(false);
    }
    return _runAuthAction(
      () => service.changePassword(
        userId: userId,
        currentPassword: currentPassword,
        newPassword: newPassword,
      ),
    );
  }

  Future<SocialLoginOutcome?> signInWithSocial(AuthProvider provider) async {
    loading = true;
    error = null;
    pendingSocialAccount = null;
    pendingSocialConflict = null;
    notifyListeners();
    try {
      final outcome = await service.signInWithSocial(provider);
      await _applySocialOutcome(outcome);
      return outcome;
    } on AuthException catch (e) {
      error = e.message;
      return null;
    } catch (e) {
      error = 'Opération impossible : $e';
      return null;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<SocialLoginOutcome?> submitMissingSocialEmail(String email) async {
    final pending = pendingSocialAccount;
    if (pending == null) {
      error = 'Aucune connexion sociale en attente.';
      notifyListeners();
      return null;
    }
    loading = true;
    error = null;
    notifyListeners();
    try {
      final outcome = await service.submitMissingSocialEmail(
        pendingAccount: pending,
        email: email,
      );
      await _applySocialOutcome(outcome);
      return outcome;
    } on AuthException catch (e) {
      error = e.message;
      return null;
    } catch (e) {
      error = 'Opération impossible : $e';
      return null;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> confirmSocialLinkWithPassword(String password) async {
    final conflict = pendingSocialConflict;
    if (conflict == null) {
      error = 'Aucun conflit de liaison en attente.';
      notifyListeners();
      return false;
    }
    return _runAuthAction(
      () => service.confirmSocialLinkWithPassword(
        pendingAccount: conflict.pendingAccount,
        password: password,
      ),
    );
  }

  Future<bool> confirmSocialLinkWithExistingProvider(
    AuthProvider existingProvider,
  ) async {
    final conflict = pendingSocialConflict;
    if (conflict == null) {
      error = 'Aucun conflit de liaison en attente.';
      notifyListeners();
      return false;
    }
    return _runAuthAction(
      () => service.confirmSocialLinkWithExistingProvider(
        pendingAccount: conflict.pendingAccount,
        existingProvider: existingProvider,
      ),
    );
  }

  Future<bool> linkSocialAccount(AuthProvider provider) async {
    final userId = currentUser?.id;
    if (userId == null) {
      error = 'Aucun utilisateur connecté.';
      notifyListeners();
      return false;
    }
    loading = true;
    error = null;
    notifyListeners();
    try {
      linkedProviders = await service.linkSocialAccount(
        userId: userId,
        provider: provider,
      );
      return true;
    } on AuthException catch (e) {
      error = e.message;
      return false;
    } catch (e) {
      error = 'Opération impossible : $e';
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> _applySocialOutcome(SocialLoginOutcome outcome) async {
    switch (outcome.status) {
      case SocialLoginStatus.authenticated:
        currentUser = outcome.user;
        biometricPendingUser = null;
        pendingSocialAccount = null;
        pendingSocialConflict = null;
        final id = currentUser?.id;
        biometricEnabled =
            id != null ? await service.isBiometricEnabledForUser(id) : false;
        linkedProviders =
            id != null ? await service.listLinkedProviders(id) : const [];
      case SocialLoginStatus.needsEmail:
        pendingSocialAccount = outcome.pendingAccount;
        pendingSocialConflict = null;
      case SocialLoginStatus.emailConflict:
        pendingSocialAccount = outcome.pendingAccount;
        pendingSocialConflict = outcome.conflict;
    }
  }

  Future<bool> _runAuthAction(Future<AppUser> Function() action) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      currentUser = await action();
      biometricPendingUser = null;
      pendingSocialAccount = null;
      pendingSocialConflict = null;
      final id = currentUser?.id;
      biometricEnabled =
          id != null ? await service.isBiometricEnabledForUser(id) : false;
      linkedProviders =
          id != null ? await service.listLinkedProviders(id) : const [];
      return true;
    } on AuthException catch (e) {
      error = e.message;
      return false;
    } catch (e) {
      error = 'Opération impossible : $e';
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await service.logout();
      currentUser = null;
      biometricPendingUser = null;
      biometricEnabled = false;
      linkedProviders = const [];
      pendingSocialAccount = null;
      pendingSocialConflict = null;
      loginCaptchaRequired = await service.isLoginCaptchaRequired();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Synchronise l'état après une révocation ou invalidation de session côté service.
  Future<void> syncSessionCleared() async {
    currentUser = null;
    biometricPendingUser = null;
    biometricEnabled = false;
    linkedProviders = const [];
    pendingSocialAccount = null;
    pendingSocialConflict = null;
    error = null;
    loginCaptchaRequired = await service.isLoginCaptchaRequired();
    notifyListeners();
  }
}
