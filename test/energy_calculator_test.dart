import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/activite/services/energy_calculator.dart';

void main() {
  group('calculerAge', () {
    final naissance = DateTime(2004, 6, 15);

    test('anniversaire déjà passé', () {
      expect(calculerAge(naissance, DateTime(2026, 12, 15)), 22);
    });
    test('le jour de l’anniversaire', () {
      expect(calculerAge(naissance, DateTime(2026, 6, 15)), 22);
    });
    test('la veille de l’anniversaire', () {
      expect(calculerAge(naissance, DateTime(2026, 6, 14)), 21);
    });
    test('membre Test : née le 01/01/2004 → 22 ans le 15/12/2026', () {
      expect(calculerAge(DateTime(2004, 1, 1), DateTime(2026, 12, 15)), 22);
    });
  });

  group('calculerBmr (Mifflin-St Jeor)', () {
    test('femme : 10×60 + 6,25×165 − 5×22 − 161 = 1360,25', () {
      expect(
        calculerBmr(poidsKg: 60, tailleCm: 165, age: 22, sexe: 'femme'),
        closeTo(1360.25, 1e-9),
      );
    });
    test('homme : 10×80 + 6,25×180 − 5×30 + 5 = 1780', () {
      expect(
        calculerBmr(poidsKg: 80, tailleCm: 180, age: 30, sexe: 'homme'),
        closeTo(1780, 1e-9),
      );
    });
    test('sexe insensible à la casse et aux espaces', () {
      expect(
        calculerBmr(poidsKg: 80, tailleCm: 180, age: 30, sexe: ' Homme '),
        closeTo(1780, 1e-9),
      );
    });
  });

  group('calories dépensées et écart', () {
    test('BMR + somme des activités', () {
      expect(calculerCaloriesDepensees(1360.25, [105, 200]), 1665.25);
    });
    test('sans activité = BMR', () {
      expect(calculerCaloriesDepensees(1360.25, []), 1360.25);
    });
    test('écart = consommées − dépensées', () {
      expect(calculerEcart(consommees: 2000, depensees: 1465.25), 534.75);
      expect(calculerEcart(consommees: 1000, depensees: 1500), -500);
    });
  });

  group('calculerObjectifDuJour', () {
    test('premier jour = BMR × niveau d’activité', () {
      expect(
        calculerObjectifDuJour(bmr: 1360.25, niveauActivite: 1.375),
        closeTo(1870.34375, 1e-9),
      );
    });
    test('ensuite = objectif − écart (dans la limite de ±10 %)', () {
      expect(
        calculerObjectifDuJour(
          bmr: 1360.25,
          niveauActivite: 1.375,
          objectifPrecedent: 2000,
          ecartPrecedent: 100,
        ),
        1900,
      );
    });
    test('baisse limitée à −10 %', () {
      // 2000 − 534,75 = 1465,25, mais minimum = 2000 × 0,9 = 1800
      expect(
        calculerObjectifDuJour(
          bmr: 1360.25,
          niveauActivite: 1.375,
          objectifPrecedent: 2000,
          ecartPrecedent: 534.75,
        ),
        closeTo(1800, 1e-9),
      );
    });
    test('hausse limitée à +10 %', () {
      // 2000 + 600 = 2600, mais maximum = 2000 × 1,1 = 2200
      expect(
        calculerObjectifDuJour(
          bmr: 1360.25,
          niveauActivite: 1.375,
          objectifPrecedent: 2000,
          ecartPrecedent: -600,
        ),
        closeTo(2200, 1e-9),
      );
    });
  });

  group('calculerRecommandations', () {
    List<String> recos({
      List<int?> pas = const [5000, 5000, 5000],
      double ecart = 0,
      int pasVises = 8000,
    }) => calculerRecommandations(
      pasTroisDerniersJours: pas,
      ecart: ecart,
      pasDuJour: pas.first ?? 0,
      pasVises: pasVises,
    );

    test('3 jours sous 4 000 pas → marche de 20 minutes', () {
      expect(recos(pas: [3999, 0, 1200]).join(), contains('marche de 20'));
    });
    test('un seul jour à 4 000 pas ou plus → pas de conseil marche', () {
      expect(recos(pas: [3000, 4000, 1000]).join(), isNot(contains('marche')));
    });
    test('un jour sans données (null) → pas de conseil marche', () {
      expect(recos(pas: [3000, null, 1000]).join(), isNot(contains('marche')));
    });
    test('moins de 3 jours dans la liste → pas de conseil marche', () {
      expect(recos(pas: [3000, 1000]).join(), isNot(contains('marche')));
    });
    test('3 jours avec données, dont un à 0 pas → conseil marche', () {
      // 0 pas avec un bilan enregistré = une vraie donnée, pas une absence.
      expect(recos(pas: [3000, 0, 1000]).join(), contains('marche de 20'));
    });
    test('écart > +400 → dîner léger', () {
      expect(recos(ecart: 401).join(), contains('dîner léger'));
    });
    test('écart = +400 → rien (strictement supérieur)', () {
      expect(recos(ecart: 400), ['Journée équilibrée, continuez comme ça !']);
    });
    test('écart < −400 → bien manger', () {
      expect(recos(ecart: -401).join(), contains('bien manger'));
    });
    test('objectif de pas atteint → bravo', () {
      expect(
        recos(pas: [8000, 0, 0], pasVises: 8000).join(),
        contains('Bravo'),
      );
    });
    test('plusieurs règles en même temps', () {
      final liste = recos(pas: [3000, 0, 0], ecart: 534.75);
      expect(liste.length, 2);
      expect(liste[0], contains('marche de 20'));
      expect(liste[1], contains('535 kcal'));
    });
  });
}
