import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:panier_malin/core/database/app_database.dart';
import 'package:panier_malin/features/shopping/data/demo_shopping.dart';
import 'package:panier_malin/features/shopping/data/open_prices_api.dart';
import 'package:panier_malin/features/shopping/data/shopping_repository.dart';
import 'package:panier_malin/features/shopping/integration/demo_gateways.dart';
import 'package:panier_malin/features/shopping/logic/advisor_prompts.dart';
import 'package:panier_malin/features/shopping/logic/pack_format.dart';
import 'package:panier_malin/features/shopping/models/receipt.dart';
import 'package:panier_malin/features/shopping/services/advisor_ai.dart';
import 'package:panier_malin/features/shopping/services/shopping_advisor.dart';
import 'package:panier_malin/features/shopping/services/shopping_devices.dart';
import 'package:panier_malin/features/shopping/services/shopping_service.dart';
import 'package:panier_malin/features/shopping/shopping_module.dart';
import 'package:panier_malin/features/shopping/ui/advisor_widgets.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fausse IA : renvoie les réponses prévues, dans l'ordre.
class FakeAdvisorAi implements AdvisorAi {
  FakeAdvisorAi([List<Object>? answers]) : answers = [...?answers];

  /// Une String (réponse), une fonction qui lit la demande, ou une Exception.
  final List<Object> answers;
  final calls = <List<AdvisorMessage>>[];
  AdvisorAiSettings current = AdvisorAiSettings(baseUrl: 'http://localhost:11434');

  @override
  Future<AdvisorAiSettings> settings() async => current;

  @override
  Future<void> saveSettings(AdvisorAiSettings s) async => current = s;

  @override
  Future<AdvisorConnection> testConnection() async => const AdvisorConnection(models: ['qwen2.5:latest'], model: 'qwen2.5');

  @override
  Future<String> complete(
    List<AdvisorMessage> messages, {
    Map<String, Object>? format,
    int maxTokens = 600,
    double temperature = 0.3,
    void Function(int chars)? onProgress,
  }) async {
    calls.add(messages);
    if (answers.isEmpty) throw const AdvisorAiException('Plus de réponse prévue.');
    final a = answers.removeAt(0);
    if (a is Exception) throw a;
    final text = a is String Function(List<AdvisorMessage>) ? a(messages) : a as String;
    onProgress?.call(text.length);
    return text;
  }
}

void main() {
  sqfliteFfiInit();
  final today = DateTime(2026, 11, 24, 12);

  // ============================================================ Client Ollama
  group('client Ollama', () {
    late Database db;
    late ShoppingRepository repo;
    setUp(() async {
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      repo = ShoppingRepository(db);
    });
    tearDown(() => db.close());

    OllamaAdvisorAi client(MockClientHandler handler) =>
        OllamaAdvisorAi(AdvisorSettingsStore(repo), client: MockClient(handler));

    test('réglages : valeurs par défaut, enregistrement, mêmes clés que le Chef IA', () async {
      final store = AdvisorSettingsStore(repo);
      var s = await store.load();
      expect(s.enabled, isTrue);
      expect(s.model, 'qwen2.5');
      expect([s.tickets, s.budget, s.cheaper], [true, true, true]);
      await store.save(s.copyWith(baseUrl: 'http://localhost:11434', model: 'qwen2.5:3b', budget: false));
      s = await store.load();
      expect(s.baseUrl, 'http://localhost:11434');
      expect(s.model, 'qwen2.5:3b');
      expect(s.budget, isFalse);
      expect(await repo.setting('ai.model'), 'qwen2.5:3b');
      expect(AdvisorAddress.of('http://localhost:11434'), AdvisorAddress.usb);
      expect(AdvisorAddress.of('http://192.168.1.20:11434'), AdvisorAddress.wifi);
    });

    test('test de connexion : modèles installés, « qwen2.5 » = « qwen2.5:latest »', () async {
      final ai = client((req) async {
        expect(req.url.path, '/api/tags');
        return http.Response('{"models":[{"name":"qwen2.5:latest"},{"name":"llama3.2:3b"}]}', 200);
      });
      final c = await ai.testConnection();
      expect(c.models, ['qwen2.5:latest', 'llama3.2:3b']);
      expect(c.modelInstalled, isTrue);
      await ai.saveSettings((await ai.settings()).copyWith(model: 'mistral'));
      expect((await ai.testConnection()).modelInstalled, isFalse);
    });

    test('Ollama injoignable : message clair avec la commande adb pour le câble USB', () async {
      final ai = client((_) async => throw http.ClientException('Connection refused'));
      await ai.saveSettings((await ai.settings()).copyWith(baseUrl: 'http://localhost:11434'));
      await expectLater(
        ai.testConnection(),
        throwsA(isA<AdvisorAiException>().having((e) => e.message, 'message', contains('adb reverse tcp:11434'))),
      );
    });

    test('réponse en flux : morceaux assemblés, modèle et schéma envoyés', () async {
      Map<String, dynamic>? sent;
      final ai = client((req) async {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return http.Response(
          '{"message":{"role":"assistant","content":"{\\"sum"},"done":false}\n'
          '{"message":{"role":"assistant","content":"mary\\":1}"},"done":false}\n'
          '{"message":{"role":"assistant","content":""},"done":true}\n',
          200,
        );
      });
      var progress = 0;
      final text = await ai.complete(const [AdvisorMessage.user('Bonjour')], format: budgetSchema, onProgress: (n) => progress = n);
      expect(text, '{"summary":1}');
      expect(progress, text.length);
      expect(sent!['model'], 'qwen2.5');
      expect(sent!['stream'], isTrue);
      expect(sent!['format'], isA<Map<String, dynamic>>());
      expect(sent!['messages'], [
        {'role': 'user', 'content': 'Bonjour'},
      ]);
    });

    test('erreurs : modèle absent, erreur dans le flux, Conseiller désactivé', () async {
      var ai = client((_) async => http.Response('{"error":"model \\"qwen2.5\\" not found, try pulling it first"}', 404));
      await expectLater(ai.complete(const [AdvisorMessage.user('x')]),
          throwsA(isA<AdvisorAiException>().having((e) => e.message, 'message', contains('ollama pull qwen2.5'))));

      ai = client((_) async => http.Response('{"error":"out of memory"}\n', 200));
      await expectLater(ai.complete(const [AdvisorMessage.user('x')]),
          throwsA(isA<AdvisorAiException>().having((e) => e.message, 'message', contains('out of memory'))));

      await ai.saveSettings((await ai.settings()).copyWith(enabled: false));
      await expectLater(ai.complete(const [AdvisorMessage.user('x')]), throwsA(isA<AdvisorAiException>()));
    });
  });

  // ============================================================ Vérifications
  group('vérifications sans IA', () {
    test('tickets : nom clair, format vérifié sur le ticket, catégorie imposée', () {
      final raws = ['YAOURT DEL 4X125', 'LAIT DEMI ECR 1L', 'PDT', 'CAFE MOULU 250G'];
      final s = parseTicketAnswer(
        jsonEncode({
          'lines': [
            // Format écrit sur le ticket (4 et 125) : accepté, à vérifier.
            {'i': 0, 'name': 'YAOURT DÉLICE NATURE', 'category': 'Produits laitiers', 'pack_count': 4, 'pack_size': 125, 'pack_unit': 'g'},
            // Format lu par l'app (1L) prioritaire sur l'IA (qui dit 500 ml).
            {'i': 1, 'name': 'Lait demi-écrémé', 'category': 'Produits laitiers', 'pack_size': 500, 'pack_unit': 'ml'},
            // Format inventé (rien d'écrit) : ignoré. Catégorie hors liste : devinée.
            {'i': 2, 'name': 'Pommes de terre', 'category': 'Légumes', 'pack_size': 1000, 'pack_unit': 'g'},
            // Index hors du ticket et doublon : ignorés.
            {'i': 9, 'name': 'Fantôme', 'category': 'Autre'},
            {'i': 0, 'name': 'Doublon', 'category': 'Autre'},
          ],
        }),
        raws,
      );
      expect(s.map((x) => x.name), ['Yaourt délice nature', 'Lait demi-écrémé', 'Pommes de terre']);
      expect(s[0].pack, const PackFormat(amount: 500, measure: Measure.mass, count: 4));
      expect(s[0].packFromAi, isTrue);
      expect(s[1].pack!.amount, 1000);
      expect(s[1].packFromAi, isFalse);
      expect(s[2].pack, isNull);
      expect(s[2].category, 'Fruits et légumes');
      expect(() => parseTicketAnswer('pas du json', raws), throwsFormatException);
    });

    test('budget : seuls les chiffres des faits sont acceptés', () {
      const facts = [
        BudgetFact('Budget du mois : 300,000 DT ; dépensé : 245,500 DT, soit 82 % du budget, au jour 24 sur 30.'),
        BudgetFact('Poste n°1 : Produits laitiers, 80,000 DT (33 % des dépenses).'),
      ];
      final ok = parseBudgetAnswer(
        jsonEncode({
          'summary': 'Tu as dépensé 245,5 DT, soit 82 % du budget. Les produits laitiers pèsent 80 DT.',
          'tips': ['Compare 3 magasins pour le lait.', 'Prévois les menus.', 'Évite les achats en double.', 'En trop'],
        }),
        facts,
      );
      expect(ok.byAi, isTrue);
      expect(ok.tips.length, 3);
      expect(
        () => parseBudgetAnswer(jsonEncode({'summary': 'Tu peux économiser 45 DT par mois.', 'tips': ['Ok']}), facts),
        throwsA(isA<InventedNumbersException>().having((e) => e.numbers, 'numbers', ['45'])),
      );
    });

    test('moins cher : produits de la liste seulement, jamais plus chers', () {
      final ref = KnownProduct(label: 'Yaourt Délice x4', unitPrice: 2.4, pack: const PackFormat(amount: 500, measure: Measure.mass));
      final candidates = [
        KnownProduct(label: 'Yaourt nature MDD x4', unitPrice: 1.9, pack: const PackFormat(amount: 500, measure: Measure.mass)),
        KnownProduct(label: 'Yaourt grec', unitPrice: 2.0, pack: const PackFormat(amount: 300, measure: Measure.mass)),
        KnownProduct(label: 'Yaourt seau 1kg', unitPrice: 4.0, pack: const PackFormat(amount: 1000, measure: Measure.mass)),
      ];
      final r = parseCheaperAnswer(
        jsonEncode({
          'choices': [
            {'n': 1, 'reason': 'Plus cher au kilo : refusé'},
            {'n': 2, 'reason': 'Grand format'},
            {'n': 0, 'reason': 'Marque distributeur'},
            {'n': 7, 'reason': 'Inventé'},
          ],
        }),
        candidates,
        ref,
      );
      // Grec : 6,667 DT/kg > 4,8 : refusé. Seau : 4 DT/kg ; MDD : 3,8 DT/kg.
      expect(r.map((c) => c.product.label), ['Yaourt nature MDD x4', 'Yaourt seau 1kg']);
      expect(r.first.perBig, isTrue);
      expect(r.first.saving, closeTo(1.0, 1e-9));
    });
  });

  // ============================================================ Service
  group('Conseiller sur les données de démo', () {
    late Database db;
    late ShoppingService service;

    setUp(() async {
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      service = ShoppingModule.createService(
        db: db,
        users: DemoUserGateway(),
        products: DemoProductGateway(today: today),
        stores: DemoStoreGateway(),
        vibrator: SilentVibrator(),
        tokens: MemoryTokenStore(),
        api: OpenPricesApi(client: MockClient((_) async => http.Response('{}', 404)), cache: ShoppingApiCache(db)),
        clock: () => today,
      );
      await seedDemoShoppingIfEmpty(service.repository, 1, today);
    });
    tearDown(() => db.close());

    Future<Receipt> receiptWith(String label) async {
      for (final r in await service.receipts()) {
        final full = (await service.receipt(r.id!))!;
        if (full.lines.any((l) => l.label == label)) return full;
      }
      throw StateError('Ticket de démo introuvable : $label');
    }

    test('tickets : appliquer garde les prix, puis la mémoire évite l\'IA', () async {
      final r = await receiptWith('LAIT DEMI ECR 1L');
      final i = r.lines.indexWhere((l) => l.label == 'LAIT DEMI ECR 1L');
      final price = r.lines[i].price;
      final total = r.total;
      final ai = FakeAdvisorAi([
        jsonEncode({
          'lines': [
            for (var k = 0; k < r.lines.length; k++)
              {'i': k, 'name': k == i ? 'Lait demi-écrémé' : '${r.lines[k].label} clair', 'category': 'Autre'},
          ],
        }),
      ]);
      final advisor = ShoppingAdvisor(service, ai);
      final res = await advisor.understandReceipt(r);
      expect(res.error, isNull);
      final milk = res.suggestions.firstWhere((s) => s.index == i);
      expect(milk.name, 'Lait demi-écrémé');
      expect(milk.pack!.amount, 1000); // lu par l'app dans « 1L »

      expect(await advisor.applyLabels(r, [milk]), 1);
      final after = (await service.receipt(r.id!))!;
      expect(after.lines[i].label, 'Lait demi-écrémé');
      expect(after.lines[i].price, price);
      expect(after.total, total);
      expect(after.lines[i].packSize, 1000);

      // Un autre ticket avec le même libellé : repris de la mémoire, sans IA.
      final other = (await service.receipts()).where((x) => x.id != r.id);
      for (final o in other) {
        final full = (await service.receipt(o.id!))!;
        if (!full.lines.any((l) => l.label == 'LAIT DEMI ECR 1L')) continue;
        final again = await ShoppingAdvisor(service, FakeAdvisorAi([jsonEncode({'lines': []})])).understandReceipt(full);
        final hit = again.suggestions.firstWhere((s) => s.raw == 'LAIT DEMI ECR 1L');
        expect(hit.fromMemory, isTrue);
        expect(hit.name, 'Lait demi-écrémé');
        return;
      }
      fail('Pas de second ticket de démo avec du lait');
    });

    test('tickets : IA injoignable → message, rien n\'est modifié', () async {
      final r = await receiptWith('LAIT DEMI ECR 1L');
      final res = await ShoppingAdvisor(service, FakeAdvisorAi([const AdvisorAiException('Impossible de joindre Ollama.')]))
          .understandReceipt(r);
      expect(res.error, contains('Impossible de joindre Ollama'));
      expect(res.suggestions, isEmpty);
    });

    test('budget : chiffre inventé → redemandé une fois, puis accepté', () async {
      final ai = FakeAdvisorAi([
        jsonEncode({'summary': 'Tu as dépensé 999 DT.', 'tips': ['a']}),
        jsonEncode({'summary': 'Ton mois est sous contrôle.', 'tips': ['Continue ainsi.', 'Compare les prix.', 'Fais une liste.']}),
      ]);
      final r = await ShoppingAdvisor(service, ai).explainBudget(today);
      expect(r.explanation.byAi, isTrue);
      expect(r.note, isNull);
      expect(ai.calls.length, 2);
      expect(ai.calls.last.last.content, contains('999'));
      // Les faits envoyés viennent des données de démo.
      expect(ai.calls.first.last.content, contains('Budget du mois : 140,000 DT'));
    });

    test('budget : deux réponses inventées ou IA absente → résumé automatique', () async {
      var r = await ShoppingAdvisor(service, FakeAdvisorAi([
        jsonEncode({'summary': '999 DT', 'tips': ['a']}),
        jsonEncode({'summary': '888 DT', 'tips': ['a']}),
      ])).explainBudget(today);
      expect(r.explanation.byAi, isFalse);
      expect(r.note, contains('chiffres'));
      expect(r.explanation.summary, contains('140,000 DT'));
      expect(r.explanation.tips, isNotEmpty);

      r = await ShoppingAdvisor(service, FakeAdvisorAi([const AdvisorAiException('Impossible de joindre Ollama.')]))
          .explainBudget(today);
      expect(r.explanation.byAi, isFalse);
      expect(r.note, contains('Impossible de joindre Ollama'));
    });

    test('moins cher : candidats = vos achats, remplacement dans la liste', () async {
      final listId = await service.createList('Test');
      await service.addItem(listId, label: 'Café en grains');
      final item = (await service.items(listId)).single;
      final ai = FakeAdvisorAi();
      final advisor = ShoppingAdvisor(service, ai);
      final known = await advisor.knownProducts();
      expect(known.map((k) => k.label), containsAll(['Cafe moulu 250g', 'Cafe en grains 250g']));

      // L'IA choisit le café moulu dans la liste numérotée qu'elle reçoit.
      ai.answers.add((List<AdvisorMessage> m) {
        final line = m.last.content.split('\n').firstWhere((l) => l.contains('Cafe moulu'));
        return jsonEncode({
          'choices': [
            {'n': int.parse(line.split('.').first), 'reason': 'Même café, déjà moulu'},
          ],
        });
      });
      final res = await advisor.cheaperFor(item);
      final sent = ai.calls.single.last.content;
      expect(sent, contains('Article : Café en grains'));
      expect(sent, isNot(contains('Cafe en grains'))); // l'article lui-même n'est pas candidat
      expect(res.reference?.label, 'Cafe en grains 250g');
      expect(res.reference!.unitPrice, 9.8);
      final c = res.choices.single; // moulu, même format 250 g, au dernier prix payé
      expect(c.product.label, 'Cafe moulu 250g');
      expect(c.perBig, isTrue);
      expect(c.saving, closeTo((9.8 - c.product.unitPrice) / 0.25, 1e-9)); // économie au kilo
      expect(c.saving, greaterThan(0));
      await advisor.replaceItem(item, c);
      expect((await service.items(listId)).single.label, 'Cafe moulu 250g');
    });
  });

  // ============================================================ Écran
  testWidgets('écran ticket : propositions cochées puis appliquées', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    late Database db;
    late ShoppingService service;
    late Receipt r;
    late FakeAdvisorAi ai;
    await tester.runAsync(() async {
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      service = ShoppingModule.createService(
        db: db,
        users: DemoUserGateway(),
        products: DemoProductGateway(today: today),
        stores: DemoStoreGateway(),
        vibrator: SilentVibrator(),
        tokens: MemoryTokenStore(),
        clock: () => today,
      );
      await seedDemoShoppingIfEmpty(service.repository, 1, today);
      for (final x in await service.receipts()) {
        final full = (await service.receipt(x.id!))!;
        if (full.lines.any((l) => l.label == 'LESSIVE 3KG')) r = full;
      }
      final i = r.lines.indexWhere((l) => l.label == 'LESSIVE 3KG');
      ai = FakeAdvisorAi([
        jsonEncode({
          'lines': [
            {'i': i, 'name': 'Lessive en poudre', 'category': 'Hygiène et entretien'},
          ],
        }),
      ]);
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        Provider<ShoppingService>.value(value: service),
        Provider<ShoppingAdvisor>.value(value: ShoppingAdvisor(service, ai)),
      ],
      child: MaterialApp(home: AdvisorTicketScreen(receipt: r)),
    ));
    for (var k = 0; k < 6; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
    }
    expect(find.text('Lessive en poudre'), findsOneWidget);
    expect(find.textContaining('Ticket : LESSIVE 3KG'), findsOneWidget);
    expect(find.text('3 kg'), findsOneWidget); // format lu par l'app
    await tester.tap(find.text('Appliquer (1)'));
    for (var k = 0; k < 6; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump();
    }
    final after = (await tester.runAsync(() => service.receipt(r.id!)))!;
    expect(after.lines.any((l) => l.label == 'Lessive en poudre' && l.category == 'Hygiène et entretien'), isTrue);
    await tester.runAsync(db.close);
  });
}
