import 'package:flutter/foundation.dart';

import '../models/user.dart';
import '../services/admin_service.dart';

/// État et actions de l'espace d'administration des comptes.
class AdminViewModel extends ChangeNotifier {
  AdminViewModel(this.service);

  final AdminService service;

  List<AppUser> users = const [];
  String query = '';
  bool loading = false;
  String? error;
  int totalUsersCount = 0;
  int activeUsersCount = 0;
  int totalAdminsCount = 0;
  int activeAdminsCount = 0;

  void clearError() {
    if (error == null) return;
    error = null;
    notifyListeners();
  }

  bool canDisable(AppUser user) {
    if (!user.active) return true;
    if (!user.isAdmin) return true;
    return activeAdminsCount > 1;
  }

  bool canDelete(AppUser user) {
    if (!user.isAdmin) return true;
    return totalAdminsCount > 1 && (!user.active || activeAdminsCount > 1);
  }

  Future<void> load({String? query}) async {
    if (query != null) {
      this.query = query;
    }
    loading = true;
    error = null;
    notifyListeners();
    try {
      await _reloadUsers();
    } on AdminException catch (e) {
      error = e.message;
      users = const [];
    } catch (e) {
      error = 'Opération impossible : $e';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> search(String nextQuery) => load(query: nextQuery);

  Future<bool> setUserActive({
    required int userId,
    required bool active,
  }) =>
      _runMutation(() => service.setUserActive(userId: userId, active: active));

  Future<bool> deleteUser(int userId) =>
      _runMutation(() => service.deleteUser(userId));

  Future<bool> revokeAllSessions() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await service.revokeAllSessions();
      users = const [];
      query = '';
      totalUsersCount = 0;
      activeUsersCount = 0;
      totalAdminsCount = 0;
      activeAdminsCount = 0;
      return true;
    } on AdminException catch (e) {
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

  void reset() {
    users = const [];
    query = '';
    loading = false;
    error = null;
    totalUsersCount = 0;
    activeUsersCount = 0;
    totalAdminsCount = 0;
    activeAdminsCount = 0;
    notifyListeners();
  }

  Future<void> _reloadUsers() async {
    final trimmed = query.trim();
    final filtered = await service.listUsers(query: trimmed);
    final all = trimmed.isEmpty ? filtered : await service.listUsers();
    users = filtered;
    totalUsersCount = all.length;
    activeUsersCount = all.where((u) => u.active).length;
    totalAdminsCount = all.where((u) => u.isAdmin).length;
    activeAdminsCount = all.where((u) => u.isAdmin && u.active).length;
  }

  Future<bool> _runMutation(Future<void> Function() action) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      await action();
      if (service.userSession.currentUser != null) {
        await _reloadUsers();
      } else {
        users = const [];
      }
      return true;
    } on AdminException catch (e) {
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
}
