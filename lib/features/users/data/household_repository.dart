import 'package:sqflite/sqflite.dart';

import '../models/household_member.dart';

/// Accès à la base locale pour les membres du foyer (`household_members`).
class HouseholdRepository {
  HouseholdRepository(this.db);

  final Database db;

  Future<List<HouseholdMember>> listMembers(int userId) async {
    final rows = await db.query(
      'household_members',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'id ASC',
    );
    return [for (final r in rows) HouseholdMember.fromMap(r)];
  }

  Future<HouseholdMember?> findById(int id) async {
    final rows = await db.query(
      'household_members',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return HouseholdMember.fromMap(rows.first);
  }

  Future<int> insertMember(HouseholdMember member) {
    final map = member.toMap()..remove('id');
    return db.insert('household_members', map);
  }

  Future<void> updateMember(HouseholdMember member) async {
    final id = member.id;
    if (id == null) throw ArgumentError('Membre du foyer sans id');
    final map = member.toMap()..remove('id');
    await db.update(
      'household_members',
      map,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteMember(int id) =>
      db.delete('household_members', where: 'id = ?', whereArgs: [id]);
}
