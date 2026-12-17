import '../data/user_repository.dart';
import '../models/user.dart';
import 'session_storage.dart';
import 'social_auth_client.dart';
import 'user_session.dart';

/// Erreur métier d'administration destinée à l'affichage utilisateur.
class AdminException implements Exception {
  const AdminException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Service d'administration des comptes locaux avec contrôle strict du rôle.
class AdminService {
  AdminService({
    required this.repository,
    required this.userSession,
    required this.sessionStorage,
    SocialAuthClient? socialAuthClient,
    DateTime Function()? clock,
  })  : _socialAuth = socialAuthClient,
        _clock = clock ?? DateTime.now;

  final UserRepository repository;
  final UserSession userSession;
  final SessionStorage sessionStorage;
  final SocialAuthClient? _socialAuth;
  final DateTime Function() _clock;

  Future<AppUser> _requireAdmin() async {
    final current = userSession.currentUser;
    if (current == null || current.id == null) {
      throw const AdminException(
        'Accès refusé : authentification administrateur requise.',
      );
    }
    if (!current.isAdmin) {
      throw const AdminException(
        'Accès refusé : droits administrateur requis.',
      );
    }
    final persisted = await repository.findById(current.id!);
    if (persisted == null || !persisted.active || !persisted.isAdmin) {
      throw const AdminException(
        'Accès refusé : compte administrateur invalide ou désactivé.',
      );
    }
    return persisted;
  }

  /// Liste les comptes locaux, filtrés optionnellement par nom ou e-mail.
  Future<List<AppUser>> listUsers({String query = ''}) async {
    await _requireAdmin();
    return repository.listUsers(query: query);
  }

  /// Désactive ou réactive un compte utilisateur.
  ///
  /// Refuse de désactiver le dernier administrateur actif.
  Future<AppUser> setUserActive({
    required int userId,
    required bool active,
  }) async {
    await _requireAdmin();
    final target = await repository.findById(userId);
    if (target == null) {
      throw const AdminException('Utilisateur introuvable.');
    }

    if (!active && target.isAdmin) {
      final activeAdmins = await repository.countAdmins(activeOnly: true);
      if (target.active && activeAdmins <= 1) {
        throw const AdminException(
          'Impossible de désactiver le dernier administrateur actif.',
        );
      }
    }

    final updated = target.copyWith(
      active: active,
      updatedAt: _clock(),
    );
    await repository.updateUser(updated);

    if (!active) {
      final biometricUserId = await sessionStorage.readBiometricUserId();
      if (biometricUserId == userId) {
        await sessionStorage.clearBiometricUserId();
      }
      if (userSession.currentUser?.id == userId) {
        await sessionStorage.clear();
        userSession.setUser(null);
      }
    }

    return updated;
  }

  /// Supprime un utilisateur et toutes ses données de foyer (gestion 1).
  ///
  /// Refuse de supprimer le dernier administrateur.
  Future<void> deleteUser(int userId) async {
    await _requireAdmin();
    final target = await repository.findById(userId);
    if (target == null) {
      throw const AdminException('Utilisateur introuvable.');
    }

    if (target.isAdmin) {
      final totalAdmins = await repository.countAdmins();
      final activeAdmins = await repository.countAdmins(activeOnly: true);
      if (totalAdmins <= 1 || (target.active && activeAdmins <= 1)) {
        throw const AdminException(
          'Impossible de supprimer le dernier administrateur.',
        );
      }
    }

    await repository.deleteUserWithHouseholdData(userId);

    final biometricUserId = await sessionStorage.readBiometricUserId();
    if (biometricUserId == userId) {
      await sessionStorage.clearBiometricUserId();
    }
    if (userSession.currentUser?.id == userId) {
      await sessionStorage.clear();
      userSession.setUser(null);
    }
  }

  /// Révoque toutes les sessions actives et le déverrouillage biométrique.
  Future<void> revokeAllSessions() async {
    await _requireAdmin();
    await repository.incrementSessionEpoch();
    await sessionStorage.clear();
    await sessionStorage.clearBiometricUserId();
    userSession.setUser(null);
    await _socialAuth?.signOut(AuthProvider.google);
    await _socialAuth?.signOut(AuthProvider.facebook);
  }
}
