import 'package:flutter/foundation.dart';

import '../models/user.dart';

/// État partagé de l'utilisateur courant, utilisé pour exposer [currentUserId]
/// de façon synchrone à `HouseholdGateway`.
class UserSession extends ChangeNotifier {
  UserSession({AppUser? initialUser, this.fallbackUserId = 1})
      : _currentUser = initialUser;

  AppUser? _currentUser;
  final int fallbackUserId;

  AppUser? get currentUser => _currentUser;

  int get currentUserId => _currentUser?.id ?? fallbackUserId;

  void setUser(AppUser? user) {
    _currentUser = user;
    notifyListeners();
  }
}
