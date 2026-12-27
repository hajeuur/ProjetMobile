import 'package:flutter_test/flutter_test.dart';

/// Laisse SQLite répondre jusqu'à ce que [finder] trouve un widget (ou n'en
/// trouve plus, avec [gone]), au plus ~10 s réelles. Ne vérifie rien : le test
/// garde son `expect`, qui échoue si l'attente n'a pas suffi.
Future<void> waitFor(WidgetTester tester, Finder finder, {bool gone = false}) async {
  for (var i = 0; i < 200 && finder.evaluate().isEmpty != gone; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}
