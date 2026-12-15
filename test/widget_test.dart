import 'package:flutter_test/flutter_test.dart';
import 'package:panier_malin/features/activite/models/activity.dart';

void main() {
  test('convertit une activité en map SQLite puis la restaure', () {
    final debut = DateTime.parse('2026-11-28T10:00:00.000');
    final activite = Activity(
      id: 7,
      memberId: 1,
      type: 'marche',
      debut: debut,
      fin: debut.add(const Duration(minutes: 30)),
      pas: 3200,
      calories: 140,
    );

    final restauree = Activity.fromMap(activite.toMap());

    expect(restauree.id, 7);
    expect(restauree.memberId, 1);
    expect(restauree.type, 'marche');
    expect(restauree.debut, debut);
    expect(restauree.duree, const Duration(minutes: 30));
    expect(restauree.pas, 3200);
    expect(restauree.calories, 140);
    expect(restauree.source, 'manuel');
  });
}
