import '../../users/services/user_session.dart';
import 'gateways.dart';

/// Implémentation réelle du `UserGateway` attendu par la gestion 5 : l'utilisateur
/// connecté vient de la gestion 1. Les listes, tickets et budgets sont donc ceux
/// du compte en cours (règle commune : données séparées par utilisateur).
class SessionUserGateway implements UserGateway {
  SessionUserGateway(this.session);
  final UserSession session;

  @override
  int get currentUserId => session.currentUserId;
}
