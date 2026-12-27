import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/activite/models/activity_type.dart';
import 'package:panier_malin/features/activite/services/sensor_calculs.dart';

/// Simule [secondes] de mesures de l'accéléromètre à 50 Hz :
/// norme = 9,81 + amplitude × sin(2π × fréquence × t).
List<(DateTime, double)> simulerNorme({
  required double amplitude,
  required double frequenceHz,
  int secondes = 10,
}) {
  final depart = DateTime(2026, 12, 20, 10);
  return [
    for (var i = 0; i < secondes * 50; i++)
      (
        depart.add(Duration(milliseconds: i * 20)),
        gravite + amplitude * sin(2 * pi * frequenceHz * i * 0.02),
      ),
  ];
}

void main() {
  group('Norme de l’accélération', () {
    test('√(x² + y² + z²)', () {
      expect(normeAcceleration(3, 4, 0), 5);
      expect(normeAcceleration(0, 0, 9.81), closeTo(9.81, 1e-9));
    });
  });

  group('Distance (pas × taille × coefficient)', () {
    test('marche : 1 000 pas × 1,65 m × 0,415 = 0,68475 km', () {
      expect(
        distanceKm(pas: 1000, tailleCm: 165, course: false),
        closeTo(0.68475, 1e-9),
      );
    });
    test('course : 1 000 pas × 1,65 m × 0,65 = 1,0725 km', () {
      expect(
        distanceKm(pas: 1000, tailleCm: 165, course: true),
        closeTo(1.0725, 1e-9),
      );
    });
    test('taille inconnue → 170 cm', () {
      expect(
        distanceKm(pas: 1000, tailleCm: null, course: false),
        closeTo(0.7055, 1e-9),
      );
    });
    test('0 pas → 0 km', () {
      expect(distanceKm(pas: 0, tailleCm: 165, course: false), 0);
    });
  });

  group('Rythme', () {
    test('30 min pour 3 km = 10 min/km', () {
      expect(rythmeMinParKm(const Duration(minutes: 30), 3), 10);
    });
    test('distance trop petite → pas de rythme', () {
      expect(rythmeMinParKm(const Duration(minutes: 1), 0.005), isNull);
    });
    test('formatage', () {
      expect(formaterRythme(9.5), "9'30\" /km");
      expect(formaterRythme(null), '—');
    });
  });

  group('Intensité (variation de la norme)', () {
    Intensite estimer(double amplitude) {
      final estimateur = EstimateurIntensite();
      for (final (instant, norme) in simulerNorme(
        amplitude: amplitude,
        frequenceHz: 2,
      )) {
        estimateur.ajouter(norme, instant);
      }
      return estimateur.intensite;
    }

    test('téléphone immobile → faible', () {
      expect(estimer(0), Intensite.faible);
    });
    test('petits mouvements (écart-type ≈ 0,35) → faible', () {
      expect(estimer(0.5), Intensite.faible);
    });
    test('marche (écart-type ≈ 1,4) → moyenne', () {
      expect(estimer(2), Intensite.moyenne);
    });
    test('course (écart-type ≈ 4,2) → forte', () {
      expect(estimer(6), Intensite.forte);
    });
    test('fenêtre glissante : on oublie les anciennes mesures', () {
      final estimateur = EstimateurIntensite();
      // 10 s de course, puis 10 s immobile.
      final course = simulerNorme(amplitude: 6, frequenceHz: 2);
      for (final (instant, norme) in course) {
        estimateur.ajouter(norme, instant);
      }
      final fin = course.last.$1;
      for (var i = 1; i <= 500; i++) {
        estimateur.ajouter(gravite, fin.add(Duration(milliseconds: i * 20)));
      }
      expect(estimateur.intensite, Intensite.faible);
    });
    test('écart-type exact', () {
      final estimateur = EstimateurIntensite();
      final t = DateTime(2026);
      estimateur.ajouter(8, t);
      estimateur.ajouter(12, t.add(const Duration(milliseconds: 20)));
      expect(estimateur.ecartType, closeTo(2, 1e-9));
    });
  });

  group('Détection de pas (accéléromètre)', () {
    int compter(double amplitude, double frequenceHz) {
      final detecteur = DetecteurDePas();
      var pas = 0;
      for (final (instant, norme) in simulerNorme(
        amplitude: amplitude,
        frequenceHz: frequenceHz,
      )) {
        if (detecteur.ajouter(norme, instant)) pas++;
      }
      return pas;
    }

    test('marche : 2 pas par seconde pendant 10 s → environ 20 pas', () {
      expect(compter(3, 2), inInclusiveRange(19, 21));
    });
    test('téléphone immobile → 0 pas', () {
      expect(compter(0, 2), 0);
    });
    test('tremblements trop faibles → 0 pas', () {
      expect(compter(0.5, 2), 0);
    });
    test('vibrations trop rapides : au plus 1 pas toutes les 0,3 s', () {
      expect(compter(4, 8), lessThanOrEqualTo(34));
    });
  });

  group('Étages (baromètre)', () {
    test('montée de 3 étages (−1,08 hPa) → 3 étages', () {
      final compteur = CompteurEtages();
      // Montée progressive, puis on reste en haut (le lissage rattrape).
      for (var i = 0; i <= 300; i++) {
        compteur.ajouter(1013.0 - 1.08 * i / 300);
      }
      for (var i = 0; i < 100; i++) {
        compteur.ajouter(1011.92);
      }
      expect(compteur.etages, 3);
    });
    test('descente → aucun étage compté', () {
      final compteur = CompteurEtages();
      for (var i = 0; i <= 300; i++) {
        compteur.ajouter(1013.0 + 1.08 * i / 300);
      }
      expect(compteur.etages, 0);
    });
    test('bruit de ±0,05 hPa → aucun étage', () {
      final compteur = CompteurEtages();
      for (var i = 0; i < 500; i++) {
        compteur.ajouter(1013.0 + (i.isEven ? 0.05 : -0.05));
      }
      expect(compteur.etages, 0);
    });
    test('descendre puis remonter au même niveau → 0 étage net compté', () {
      final compteur = CompteurEtages();
      for (var i = 0; i < 200; i++) {
        compteur.ajouter(1013.72); // 2 étages plus bas
      }
      // (la référence de départ est la 1re mesure : rien n'a été monté)
      expect(compteur.etages, 0);
    });
    test('pause : la montée pendant la pause ne compte pas', () {
      final compteur = CompteurEtages();
      for (var i = 0; i < 100; i++) {
        compteur.ajouter(1013.0);
      }
      // Pendant la pause, on monte 2 étages (−0,72 hPa) sans compter.
      for (var i = 0; i < 200; i++) {
        compteur.ajouter(1012.28, compter: false);
      }
      // Reprise : on reste au même niveau.
      for (var i = 0; i < 100; i++) {
        compteur.ajouter(1012.28);
      }
      expect(compteur.etages, 0);
      // Puis on monte vraiment 1 étage.
      for (var i = 0; i < 200; i++) {
        compteur.ajouter(1011.92);
      }
      expect(compteur.etages, 1);
    });
  });
}
