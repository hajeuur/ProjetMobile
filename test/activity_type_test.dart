import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/activite/models/activity_type.dart';
import 'package:panier_malin/features/activite/services/calories_estimator.dart';

void main() {
  group('Catalogue', () {
    test('40 activités, clés uniques et sans accent', () {
      final cles = ActivityType.tous.map((t) => t.cle).toList();
      expect(cles.length, 40);
      expect(cles.toSet().length, 40, reason: 'clé en double');
      for (final cle in cles) {
        expect(RegExp(r'^[a-z_]+$').hasMatch(cle), isTrue, reason: cle);
      }
    });

    test('chaque catégorie contient au moins une activité', () {
      for (final categorie in CategorieActivite.values) {
        expect(
          ActivityType.rechercher('', categorie: categorie),
          isNotEmpty,
          reason: categorie.libelle,
        );
      }
    });

    test('clé inconnue → « Autre »', () {
      expect(ActivityType.depuisCle('trampoline').cle, 'autre');
    });

    test('champs utiles', () {
      final marche = ActivityType.depuisCle('marche');
      expect(marche.champs, [ChampActivite.pas, ChampActivite.distanceKm]);
      expect(ActivityType.depuisCle('escaliers').champs, [
        ChampActivite.etages,
        ChampActivite.pas,
      ]);
      expect(ActivityType.depuisCle('natation').champs, [
        ChampActivite.distanceM,
      ]);
      expect(ActivityType.depuisCle('tennis').champs, [
        ChampActivite.intensite,
      ]);
      expect(ActivityType.depuisCle('autre').champs, [
        ChampActivite.intensite,
        ChampActivite.description,
      ]);
    });
  });

  group('MET × intensité', () {
    test('coefficients 0.75 / 1 / 1.25', () {
      final tennis = ActivityType.depuisCle('tennis'); // MET 7.3
      expect(tennis.metAjuste(Intensite.faible), closeTo(5.475, 1e-9));
      expect(tennis.metAjuste(Intensite.moyenne), closeTo(7.3, 1e-9));
      expect(tennis.metAjuste(Intensite.forte), closeTo(9.125, 1e-9));
    });

    test('sans champ intensité, on garde le MET moyen', () {
      final course = ActivityType.depuisCle('course'); // MET 9.8
      expect(course.metAjuste(Intensite.forte), 9.8);
    });

    test('calories = MET × intensité × poids × heures', () {
      // Marche : 3.5 × 60 kg × 0.5 h = 105 kcal
      expect(
        CaloriesEstimator.estimer(
          type: ActivityType.depuisCle('marche'),
          intensite: Intensite.moyenne,
          poidsKg: 60,
          duree: const Duration(minutes: 30),
        ),
        105,
      );
      // Boxe forte : 7.8 × 1.25 × 80 kg × 1 h = 780 kcal
      expect(
        CaloriesEstimator.estimer(
          type: ActivityType.depuisCle('boxe'),
          intensite: Intensite.forte,
          poidsKg: 80,
          duree: const Duration(hours: 1),
        ),
        780,
      );
    });

    test('poids inconnu → 70 kg par défaut', () {
      // Yoga : 2.5 × 70 kg × 1 h = 175 kcal
      expect(
        CaloriesEstimator.estimer(
          type: ActivityType.depuisCle('yoga'),
          intensite: Intensite.moyenne,
          poidsKg: null,
          duree: const Duration(hours: 1),
        ),
        175,
      );
    });
  });

  group('Recherche dans le catalogue', () {
    List<String> libelles(String texte) =>
        ActivityType.rechercher(texte).map((t) => t.libelle).toList();

    test('sans accents ni majuscules', () {
      expect(libelles('velo'), ['Vélo', 'Vélo d’appartement']);
      expect(libelles('ETIRE'), ['Étirements']);
      expect(libelles('équi'), ['Équitation']);
    });

    test('triée par ordre alphabétique (É rangé avec E)', () {
      final tous = libelles('');
      expect(tous.length, 40);
      expect(tous.first, 'Aquagym');
      expect(
        tous.indexOf('Équitation'),
        greaterThan(tous.indexOf('Elliptique')),
      );
      expect(tous.indexOf('Équitation'), lessThan(tous.indexOf('Escalade')));
    });

    test('filtre par catégorie', () {
      final raquette = ActivityType.rechercher(
        '',
        categorie: CategorieActivite.raquette,
      ).map((t) => t.cle);
      expect(raquette, ['badminton', 'padel', 'tennis', 'tennis_de_table']);
    });

    test('aucun résultat', () {
      expect(libelles('zzz'), isEmpty);
    });
  });
}
