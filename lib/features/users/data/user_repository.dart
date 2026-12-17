import 'package:sqflite/sqflite.dart';

import '../logic/auth_validators.dart';
import '../models/user.dart';

/// État local de sécurité persisté en base (échecs de connexion, blocage captcha et époque de session).
class AuthSecurityState {
  const AuthSecurityState({
    this.failedLoginAttempts = 0,
    this.captchaFailures = 0,
    this.captchaCooldownUntil,
    this.sessionEpoch = 1,
  });

  final int failedLoginAttempts;
  final int captchaFailures;
  final DateTime? captchaCooldownUntil;
  final int sessionEpoch;

  AuthSecurityState copyWith({
    int? failedLoginAttempts,
    int? captchaFailures,
    DateTime? captchaCooldownUntil,
    bool clearCooldown = false,
    int? sessionEpoch,
  }) =>
      AuthSecurityState(
        failedLoginAttempts: failedLoginAttempts ?? this.failedLoginAttempts,
        captchaFailures: captchaFailures ?? this.captchaFailures,
        captchaCooldownUntil: clearCooldown
            ? null
            : (captchaCooldownUntil ?? this.captchaCooldownUntil),
        sessionEpoch: sessionEpoch ?? this.sessionEpoch,
      );
}

/// Enregistrement d'un code de réinitialisation de mot de passe (haché uniquement).
class PasswordResetRecord {
  const PasswordResetRecord({
    required this.id,
    required this.userId,
    required this.codeHash,
    required this.codeSalt,
    required this.attempts,
    required this.expiresAt,
    required this.createdAt,
    this.usedAt,
  });

  factory PasswordResetRecord.fromMap(Map<String, Object?> map) =>
      PasswordResetRecord(
        id: map['id'] as int,
        userId: map['user_id'] as int,
        codeHash: map['code_hash'] as String,
        codeSalt: map['code_salt'] as String,
        attempts: map['attempts'] as int,
        expiresAt: DateTime.parse(map['expires_at'] as String),
        createdAt: DateTime.parse(map['created_at'] as String),
        usedAt: map['used_at'] != null
            ? DateTime.parse(map['used_at'] as String)
            : null,
      );

  final int id;
  final int userId;
  final String codeHash;
  final String codeSalt;
  final int attempts;
  final DateTime expiresAt;
  final DateTime createdAt;
  final DateTime? usedAt;
}

/// Accès à la base locale pour les tables de la gestion 1.
class UserRepository {
  UserRepository(this.db);

  final Database db;

  Future<int> insertUser(AppUser user) {
    final map = user.toMap()..remove('id');
    return db.insert('users', map);
  }

  /// Insère un nouveau compte social et enregistre sa liaison `(provider, provider_id)`.
  Future<int> insertSocialUser(AppUser user) {
    final providerId = user.providerId?.trim() ?? '';
    if (user.provider == AuthProvider.email || providerId.isEmpty) {
      throw ArgumentError('Un compte social requiert un fournisseur et un identifiant.');
    }
    return db.transaction((txn) async {
      final map = user.toMap()..remove('id');
      final id = await txn.insert('users', map);
      await txn.insert('user_social_links', {
        'user_id': id,
        'provider': user.provider.dbValue,
        'provider_id': providerId,
        'created_at': user.createdAt.toIso8601String(),
      });
      return id;
    });
  }

  Future<AppUser?> findById(int id) async {
    final rows = await db.query('users', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return AppUser.fromMap(rows.first);
  }

  Future<AppUser?> findByEmail(String email) async {
    final normalized = AuthValidators.normalizeEmail(email);
    final rows = await db.query(
      'users',
      where: 'LOWER(email) = ?',
      whereArgs: [normalized],
    );
    if (rows.isEmpty) return null;
    return AppUser.fromMap(rows.first);
  }

  /// Recherche un utilisateur par couple `(provider, provider_id)`.
  Future<AppUser?> findByProvider(
    AuthProvider provider,
    String providerId,
  ) async {
    if (provider == AuthProvider.email) return null;
    final cleanId = providerId.trim();
    if (cleanId.isEmpty) return null;

    final rows = await db.rawQuery(
      '''
      SELECT u.*
      FROM users u
      INNER JOIN user_social_links l ON l.user_id = u.id
      WHERE l.provider = ? AND l.provider_id = ?
      LIMIT 1
      ''',
      [provider.dbValue, cleanId],
    );
    if (rows.isNotEmpty) {
      return AppUser.fromMap(rows.first);
    }

    final legacyRows = await db.query(
      'users',
      where: 'provider = ? AND provider_id = ?',
      whereArgs: [provider.dbValue, cleanId],
      limit: 1,
    );
    if (legacyRows.isEmpty) return null;
    return AppUser.fromMap(legacyRows.first);
  }

  /// Lie un compte social `(provider, provider_id)` à un utilisateur local existant.
  Future<void> linkSocialAccount({
    required int userId,
    required AuthProvider provider,
    required String providerId,
    DateTime? createdAt,
  }) async {
    if (provider == AuthProvider.email) {
      throw ArgumentError('Impossible de lier le fournisseur email comme compte social.');
    }
    final cleanId = providerId.trim();
    if (cleanId.isEmpty) {
      throw ArgumentError('Identifiant fournisseur manquant.');
    }
    await db.insert('user_social_links', {
      'user_id': userId,
      'provider': provider.dbValue,
      'provider_id': cleanId,
      'created_at': (createdAt ?? DateTime.now()).toIso8601String(),
    });
  }

  /// Liste les fournisseurs sociaux liés à un utilisateur.
  Future<List<AuthProvider>> listLinkedProviders(int userId) async {
    final rows = await db.query(
      'user_social_links',
      columns: ['provider'],
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'id ASC',
    );
    final result = <AuthProvider>[];
    for (final row in rows) {
      final p = AuthProvider.fromDb(row['provider'] as String);
      if (p != AuthProvider.email && !result.contains(p)) {
        result.add(p);
      }
    }

    final user = await findById(userId);
    if (user != null &&
        user.provider != AuthProvider.email &&
        user.providerId != null &&
        user.providerId!.trim().isNotEmpty &&
        !result.contains(user.provider)) {
      result.add(user.provider);
    }
    return result;
  }

  Future<void> updateUser(AppUser user) async {
    final id = user.id;
    if (id == null) throw ArgumentError('Utilisateur sans id');
    final map = user.toMap()..remove('id');
    await db.update('users', map, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<AppUser>> listUsers({String query = ''}) async {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) {
      final rows = await db.query('users', orderBy: 'name COLLATE NOCASE');
      return [for (final r in rows) AppUser.fromMap(r)];
    }
    final pattern = '%${_escapeLike(trimmed)}%';
    final rows = await db.query(
      'users',
      where: r"LOWER(name) LIKE ? ESCAPE '\' OR LOWER(email) LIKE ? ESCAPE '\'",
      whereArgs: [pattern, pattern],
      orderBy: 'name COLLATE NOCASE',
    );
    return [for (final r in rows) AppUser.fromMap(r)];
  }

  Future<int> countAdmins({bool activeOnly = false}) async {
    final rows = await db.rawQuery(
      activeOnly
          ? "SELECT COUNT(*) AS cnt FROM users WHERE role = 'admin' AND active = 1"
          : "SELECT COUNT(*) AS cnt FROM users WHERE role = 'admin'",
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  Future<void> deleteUser(int id) =>
      db.delete('users', where: 'id = ?', whereArgs: [id]);

  /// Supprime un utilisateur et toutes ses données locales de foyer (gestion 1 uniquement).
  Future<void> deleteUserWithHouseholdData(int id) => db.transaction((txn) async {
        await txn.delete(
          'household_members',
          where: 'user_id = ?',
          whereArgs: [id],
        );
        await txn.delete(
          'user_social_links',
          where: 'user_id = ?',
          whereArgs: [id],
        );
        await txn.delete(
          'password_reset_codes',
          where: 'user_id = ?',
          whereArgs: [id],
        );
        await txn.delete('users', where: 'id = ?', whereArgs: [id]);
      });

  String _escapeLike(String input) => input
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');

  Future<AuthSecurityState> readSecurityState() async {
    final rows = await db.query(
      'auth_security_state',
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) return const AuthSecurityState();
    final row = rows.first;
    final rawCooldown = row['captcha_cooldown_until'] as String?;
    return AuthSecurityState(
      failedLoginAttempts: (row['failed_login_attempts'] as int?) ?? 0,
      captchaFailures: (row['captcha_failures'] as int?) ?? 0,
      captchaCooldownUntil:
          rawCooldown != null && rawCooldown.isNotEmpty
              ? DateTime.tryParse(rawCooldown)
              : null,
      sessionEpoch: (row['session_epoch'] as int?) ?? 1,
    );
  }

  Future<void> saveSecurityState(AuthSecurityState state) => db.insert(
        'auth_security_state',
        {
          'id': 1,
          'failed_login_attempts': state.failedLoginAttempts,
          'captcha_failures': state.captchaFailures,
          'captcha_cooldown_until':
              state.captchaCooldownUntil?.toIso8601String(),
          'session_epoch': state.sessionEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// Incrémente l'époque de session pour invalider toute session persistée antérieure.
  Future<int> incrementSessionEpoch() => db.transaction((txn) async {
        final rows = await txn.query(
          'auth_security_state',
          where: 'id = 1',
          limit: 1,
        );
        final current = rows.isEmpty ? null : rows.first;
        final nextEpoch = ((current?['session_epoch'] as int?) ?? 1) + 1;
        await txn.insert(
          'auth_security_state',
          {
            'id': 1,
            'failed_login_attempts':
                (current?['failed_login_attempts'] as int?) ?? 0,
            'captcha_failures': (current?['captcha_failures'] as int?) ?? 0,
            'captcha_cooldown_until':
                current?['captcha_cooldown_until'] as String?,
            'session_epoch': nextEpoch,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return nextEpoch;
      });

  /// Crée un nouveau code haché et invalide les éventuels codes actifs précédents.
  Future<int> createPasswordResetCode({
    required int userId,
    required String codeHash,
    required String codeSalt,
    required DateTime createdAt,
    required DateTime expiresAt,
  }) =>
      db.transaction((txn) async {
        await txn.update(
          'password_reset_codes',
          {'used_at': createdAt.toIso8601String()},
          where: 'user_id = ? AND used_at IS NULL',
          whereArgs: [userId],
        );
        return txn.insert('password_reset_codes', {
          'user_id': userId,
          'code_hash': codeHash,
          'code_salt': codeSalt,
          'attempts': 0,
          'expires_at': expiresAt.toIso8601String(),
          'created_at': createdAt.toIso8601String(),
        });
      });

  Future<PasswordResetRecord?> findLatestPasswordReset(int userId) async {
    final rows = await db.query(
      'password_reset_codes',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PasswordResetRecord.fromMap(rows.first);
  }

  Future<int> countRecentPasswordResets({
    required int userId,
    required DateTime since,
  }) async {
    final rows = await db.rawQuery(
      '''
      SELECT COUNT(*) AS cnt
      FROM password_reset_codes
      WHERE user_id = ? AND created_at >= ?
      ''',
      [userId, since.toIso8601String()],
    );
    return (rows.first['cnt'] as int?) ?? 0;
  }

  Future<void> incrementPasswordResetAttempts(int id) => db.rawUpdate(
        'UPDATE password_reset_codes SET attempts = attempts + 1 WHERE id = ?',
        [id],
      );

  Future<String?> getSetting(String key) async {
    final rows = await db.query(
      'user_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) => db.insert(
        'user_settings',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> markPasswordResetUsed(int id, DateTime usedAt) => db.update(
        'password_reset_codes',
        {'used_at': usedAt.toIso8601String()},
        where: 'id = ?',
        whereArgs: [id],
      );
}
