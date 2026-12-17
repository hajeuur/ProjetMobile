import '../data/user_repository.dart';

/// Réglages des capteurs de la gestion 1. Chaque capteur peut être coupé,
/// comme les capteurs du mode cuisine.
class UserSensorSettings {
  const UserSensorSettings({
    this.accelerometerEnabled = true,
    this.gyroscopeEnabled = true,
    this.faceCheckEnabled = true,
  });

  final bool accelerometerEnabled;
  final bool gyroscopeEnabled;
  final bool faceCheckEnabled;

  UserSensorSettings copyWith({
    bool? accelerometerEnabled,
    bool? gyroscopeEnabled,
    bool? faceCheckEnabled,
  }) =>
      UserSensorSettings(
        accelerometerEnabled: accelerometerEnabled ?? this.accelerometerEnabled,
        gyroscopeEnabled: gyroscopeEnabled ?? this.gyroscopeEnabled,
        faceCheckEnabled: faceCheckEnabled ?? this.faceCheckEnabled,
      );
}

abstract interface class UserSensorSettingsStore {
  Future<UserSensorSettings> load();
  Future<void> save(UserSensorSettings settings);
}

class SqliteUserSensorSettingsStore implements UserSensorSettingsStore {
  SqliteUserSensorSettingsStore(this.repository);

  final UserRepository repository;

  static const _prefix = 'sensors.';

  @override
  Future<UserSensorSettings> load() async {
    Future<bool> read(String key, bool fallback) async {
      final value = await repository.getSetting('$_prefix$key');
      return value == null ? fallback : value == '1';
    }

    const defaults = UserSensorSettings();
    return UserSensorSettings(
      accelerometerEnabled: await read('accelerometer', defaults.accelerometerEnabled),
      gyroscopeEnabled: await read('gyroscope', defaults.gyroscopeEnabled),
      faceCheckEnabled: await read('face', defaults.faceCheckEnabled),
    );
  }

  @override
  Future<void> save(UserSensorSettings settings) async {
    Future<void> write(String key, bool value) =>
        repository.setSetting('$_prefix$key', value ? '1' : '0');
    await write('accelerometer', settings.accelerometerEnabled);
    await write('gyroscope', settings.gyroscopeEnabled);
    await write('face', settings.faceCheckEnabled);
  }
}

/// Réglages en mémoire pour les tests sans base.
class MemoryUserSensorSettingsStore implements UserSensorSettingsStore {
  MemoryUserSensorSettingsStore([this.current = const UserSensorSettings()]);

  UserSensorSettings current;

  @override
  Future<UserSensorSettings> load() async => current;

  @override
  Future<void> save(UserSensorSettings settings) async {
    current = settings;
  }
}
