/// Entités de la gestion 1 — Utilisateurs et Foyer.
library;

enum UserRole {
  user('user', 'Utilisateur'),
  admin('admin', 'Administrateur');

  const UserRole(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static UserRole fromDb(String value) =>
      values.firstWhere((r) => r.dbValue == value, orElse: () => user);
}

enum AuthProvider {
  email('email', 'E-mail'),
  google('google', 'Google'),
  facebook('facebook', 'Facebook');

  const AuthProvider(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static AuthProvider fromDb(String value) =>
      values.firstWhere((p) => p.dbValue == value, orElse: () => email);
}

/// Compte utilisateur stocké en base locale.
class AppUser {
  AppUser({
    this.id,
    required this.name,
    required this.email,
    this.passwordHash,
    this.passwordSalt,
    this.provider = AuthProvider.email,
    this.providerId,
    this.role = UserRole.user,
    this.active = true,
    this.photoPath,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final int? id;
  final String name;
  final String email;

  /// Nullables pour les comptes sociaux (Google, Facebook).
  final String? passwordHash;
  final String? passwordSalt;

  final AuthProvider provider;
  final String? providerId;
  final UserRole role;
  final bool active;
  final String? photoPath;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isAdmin => role == UserRole.admin;

  AppUser copyWith({
    int? id,
    String? name,
    String? email,
    String? passwordHash,
    String? passwordSalt,
    bool clearPassword = false,
    AuthProvider? provider,
    String? providerId,
    UserRole? role,
    bool? active,
    String? photoPath,
    bool clearPhoto = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) =>
      AppUser(
        id: id ?? this.id,
        name: name ?? this.name,
        email: email ?? this.email,
        passwordHash: clearPassword ? null : (passwordHash ?? this.passwordHash),
        passwordSalt: clearPassword ? null : (passwordSalt ?? this.passwordSalt),
        provider: provider ?? this.provider,
        providerId: providerId ?? this.providerId,
        role: role ?? this.role,
        active: active ?? this.active,
        photoPath: clearPhoto ? null : (photoPath ?? this.photoPath),
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'email': email,
        'password_hash': passwordHash,
        'password_salt': passwordSalt,
        'provider': provider.dbValue,
        'provider_id': providerId,
        'role': role.dbValue,
        'active': active ? 1 : 0,
        'photo_path': photoPath,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory AppUser.fromMap(Map<String, Object?> m) => AppUser(
        id: m['id'] as int?,
        name: m['name'] as String,
        email: m['email'] as String,
        passwordHash: m['password_hash'] as String?,
        passwordSalt: m['password_salt'] as String?,
        provider: AuthProvider.fromDb((m['provider'] as String?) ?? 'email'),
        providerId: m['provider_id'] as String?,
        role: UserRole.fromDb((m['role'] as String?) ?? 'user'),
        active: ((m['active'] as int?) ?? 1) != 0,
        photoPath: m['photo_path'] as String?,
        createdAt: DateTime.parse(m['created_at'] as String),
        updatedAt: DateTime.parse(m['updated_at'] as String),
      );

  @override
  String toString() => 'AppUser(id: $id, name: $name, email: $email, role: ${role.dbValue}, active: $active)';
}
