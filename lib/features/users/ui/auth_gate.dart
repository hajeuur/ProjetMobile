import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../viewmodels/auth_view_model.dart';
import 'admin_screen.dart';
import 'home_shell.dart';
import 'login_screen.dart';

/// Aiguille l'application selon l'état de session (chargement, connexion, admin ou accueil).
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AuthViewModel>();
    if (vm.initializing) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (!vm.isAuthenticated) {
      return const LoginScreen();
    }
    if (vm.currentUser!.isAdmin) {
      return const AdminScreen();
    }
    return const HomeShell();
  }
}
