import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/activite/models/activity.dart';
import 'package:panier_malin/features/activite/models/activity_type.dart';
import 'package:panier_malin/features/activite/models/member.dart';
import 'package:panier_malin/features/activite/repositories/activity_repository.dart';
import 'package:panier_malin/features/activite/repositories/member_reader.dart';
import 'package:panier_malin/features/activite/viewmodels/activity_viewmodel.dart';

/// Faux dépôt en mémoire : pas besoin de vraie base SQLite pour tester.
class FauxActivityRepository extends ActivityRepository {
  final List<Activity> donnees = [];
  int _prochainId = 1;

  @override
  Future<int> create(Activity activity) async {
    final id = _prochainId++;
    donnees.add(Activity.fromMap({...activity.toMap(), 'id': id}));
    return id;
  }

  @override
  Future<List<Activity>> getAll({int? memberId, Iterable<int>? memberIds}) async =>
      List.of(donnees);

  @override
  Future<int> update(Activity activity) async {
    final index = donnees.indexWhere((a) => a.id == activity.id);
    donnees[index] = activity;
    return 1;
  }

  @override
  Future<int> delete(int id) async {
    donnees.removeWhere((a) => a.id == id);
    return 1;
  }
}

class FauxMemberReader extends MemberReader {
  @override
  Future<List<Member>> getMembers() async => const [
    Member(id: 1, prenom: 'Amel'),
    Member(id: 2, prenom: 'Sami'),
  ];
}

Activity _activite(
  int membre,
  String type,
  int minutes,
  double kcal,
  int jour,
) {
  final debut = DateTime(2026, 11, jour, 10);
  return Activity(
    memberId: membre,
    type: type,
    debut: debut,
    fin: debut.add(Duration(minutes: minutes)),
    calories: kcal,
  );
}

void main() {
  late FauxActivityRepository repo;
  late ActivityViewModel vm;

  setUp(() async {
    repo = FauxActivityRepository();
    await repo.create(_activite(1, 'marche', 30, 120, 1));
    await repo.create(_activite(2, 'course', 20, 250, 3));
    await repo.create(_activite(1, 'velo', 60, 400, 2));
    vm = ActivityViewModel(repository: repo, memberReader: FauxMemberReader());
    await vm.charger();
  });

  test('charge les membres et les activités', () {
    expect(vm.isLoading, isFalse);
    expect(vm.errorMessage, isNull);
    expect(vm.membres.length, 2);
    expect(vm.activities.length, 3);
    expect(vm.nomMembre(2), 'Sami');
  });

  test('tri par date décroissante par défaut', () {
    expect(vm.activities.map((a) => a.type), ['course', 'velo', 'marche']);
  });

  test('tri par durée croissante et calories décroissantes', () {
    vm.changerTri(CritereTri.duree, croissant: true);
    expect(vm.activities.map((a) => a.type), ['course', 'marche', 'velo']);

    vm.changerTri(CritereTri.calories, croissant: false);
    expect(vm.activities.map((a) => a.type), ['velo', 'course', 'marche']);
  });

  test('recherche par type (libellé avec accent) et filtre membre', () {
    vm.changerRecherche('vél');
    expect(vm.activities.single.type, 'velo');

    vm.changerRecherche('');
    vm.changerMembreFiltre(1);
    expect(vm.activities.length, 2);
  });

  test('ajouter, modifier, supprimer puis annuler', () async {
    await vm.ajouter(_activite(2, 'natation', 45, 300, 4));
    expect(vm.nombreTotal, 4);

    final natation = vm.activities.firstWhere((a) => a.type == 'natation');
    await vm.modifier(Activity.fromMap({...natation.toMap(), 'pas': 10}));
    expect(vm.activities.firstWhere((a) => a.type == 'natation').pas, 10);

    await vm.supprimer(natation);
    expect(vm.nombreTotal, 3);

    await vm.annulerSuppression(natation);
    expect(vm.nombreTotal, 4);
  });

  test('filtre par catégorie', () {
    vm.changerCategorieFiltre(CategorieActivite.cardio);
    expect(vm.activities.length, 3); // marche, course et vélo sont du cardio

    vm.changerCategorieFiltre(CategorieActivite.raquette);
    expect(vm.activities, isEmpty);
  });

  test(
    '4 dernières activités différentes, la plus récente en premier',
    () async {
      await vm.ajouter(_activite(1, 'yoga', 30, 80, 10));
      await vm.ajouter(
        _activite(1, 'marche', 30, 80, 9),
      ); // marche déjà présente
      await vm.ajouter(_activite(1, 'boxe', 30, 80, 8));
      expect(vm.activitesRecentes.map((t) => t.cle), [
        'yoga',
        'marche',
        'boxe',
        'course',
      ]);
    },
  );
}
