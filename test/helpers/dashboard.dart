import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/core/ui/app_home_screen.dart';

/// Depuis le tableau de bord (accueil de l'application intégrée), fait défiler
/// jusqu'à la carte de la gestion [title], l'ouvre et laisse ses écrans
/// charger leurs données depuis SQLite.
Future<void> openGestion(WidgetTester tester, String title) async {
  final card = find.descendant(of: find.byType(ListTile), matching: find.text(title));
  final list = find.descendant(of: find.byType(AppHomeScreen), matching: find.byType(Scrollable)).first;
  await tester.scrollUntilVisible(card, 200, scrollable: list);
  await tester.tap(card);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.runAsync(() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
    }
  });
}

/// L'accueil connecté est le tableau de bord commun aux gestions.
Finder get dashboard => find.byType(AppHomeScreen);
