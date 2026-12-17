import 'dart:math';

import '../data/user_repository.dart';
import '../logic/panier_captcha.dart';

/// État persistant des échecs et du délai d'attente de PanierCaptcha.
class CaptchaPersistedState {
  const CaptchaPersistedState({
    this.failures = 0,
    this.cooldownUntil,
  });

  final int failures;
  final DateTime? cooldownUntil;
}

/// Stockage persistant pour conserver le blocage de 30 s après redémarrage.
abstract interface class CaptchaStateStore {
  Future<CaptchaPersistedState> readState();
  Future<void> saveState(CaptchaPersistedState state);
}

/// Stockage en mémoire utilisé par les tests unitaires sans SQLite.
class InMemoryCaptchaStateStore implements CaptchaStateStore {
  InMemoryCaptchaStateStore({CaptchaPersistedState? initial})
      : _state = initial ?? const CaptchaPersistedState();

  CaptchaPersistedState _state;

  @override
  Future<CaptchaPersistedState> readState() async => _state;

  @override
  Future<void> saveState(CaptchaPersistedState state) async {
    _state = state;
  }
}

/// Stockage SQLite adossé à `auth_security_state` (table locale unique).
class SqliteCaptchaStateStore implements CaptchaStateStore {
  SqliteCaptchaStateStore(this.repository);

  final UserRepository repository;

  @override
  Future<CaptchaPersistedState> readState() async {
    final security = await repository.readSecurityState();
    return CaptchaPersistedState(
      failures: security.captchaFailures,
      cooldownUntil: security.captchaCooldownUntil,
    );
  }

  @override
  Future<void> saveState(CaptchaPersistedState state) async {
    final current = await repository.readSecurityState();
    await repository.saveSecurityState(
      current.copyWith(
        captchaFailures: state.failures,
        captchaCooldownUntil: state.cooldownUntil,
        clearCooldown: state.cooldownUntil == null,
      ),
    );
  }
}

/// Statut de vérification d'une tentative PanierCaptcha.
enum CaptchaCheckStatus {
  verified,
  wrongSelection,
  expired,
  cooldownActive,
  challengeNotFound,
}

/// Résultat d'une vérification PanierCaptcha.
class CaptchaCheckResult {
  const CaptchaCheckResult({
    required this.status,
    required this.message,
    this.token,
    this.cooldownUntil,
    this.remainingAttemptsBeforeCooldown = 0,
  });

  final CaptchaCheckStatus status;
  final String message;
  final String? token;
  final DateTime? cooldownUntil;
  final int remainingAttemptsBeforeCooldown;

  bool get isVerified => status == CaptchaCheckStatus.verified && token != null;
}

/// Interface de vérification locale PanierCaptcha.
///
/// NOTE : PanierCaptcha est une démo locale hors ligne (sans reCAPTCHA ni appel
/// réseau). Ce n'est pas une véritable protection anti-bot de production.
abstract interface class CaptchaVerifier {
  Future<Duration?> remainingCooldown();
  Future<int> failureCount();
  Future<CaptchaChallenge> generateChallenge();
  Future<CaptchaCheckResult> verifySelection({
    required String challengeId,
    required List<String> selectedItemIds,
  });
  Future<bool> consumeToken(String token);
}

/// Implémentation locale de [CaptchaVerifier] (démo uniquement, pas anti-bot réel).
class LocalPanierCaptchaVerifier implements CaptchaVerifier {
  LocalPanierCaptchaVerifier({
    Random? random,
    DateTime Function()? clock,
    CaptchaStateStore? stateStore,
    this.challengeTtl = const Duration(seconds: 30),
    this.cooldownDuration = const Duration(seconds: 30),
    this.maxFailures = 3,
  })  : _random = random ?? Random.secure(),
        _clock = clock ?? DateTime.now,
        _stateStore = stateStore ?? InMemoryCaptchaStateStore(),
        _generator = PanierCaptchaGenerator(
          random: random ?? Random.secure(),
          clock: clock ?? DateTime.now,
          challengeTtl: challengeTtl,
        );

  final Random _random;
  final DateTime Function() _clock;
  final CaptchaStateStore _stateStore;
  final Duration challengeTtl;
  final Duration cooldownDuration;
  final int maxFailures;
  final PanierCaptchaGenerator _generator;

  final Map<String, CaptchaChallenge> _activeChallenges = {};
  final Set<String> _validTokens = {};

  @override
  Future<Duration?> remainingCooldown() async {
    final state = await _stateStore.readState();
    final until = state.cooldownUntil;
    if (until == null) return null;
    final now = _clock();
    if (!now.isBefore(until)) {
      await _stateStore.saveState(const CaptchaPersistedState());
      return null;
    }
    return until.difference(now);
  }

  @override
  Future<int> failureCount() async {
    final cooldown = await remainingCooldown();
    if (cooldown != null) return maxFailures;
    final state = await _stateStore.readState();
    return state.failures;
  }

  @override
  Future<CaptchaChallenge> generateChallenge() async {
    final challenge = _generator.generate();
    _activeChallenges[challenge.id] = challenge;
    return challenge;
  }

  @override
  Future<CaptchaCheckResult> verifySelection({
    required String challengeId,
    required List<String> selectedItemIds,
  }) async {
    final now = _clock();
    final existingCooldown = await remainingCooldown();
    if (existingCooldown != null) {
      final state = await _stateStore.readState();
      final seconds = existingCooldown.inSeconds.clamp(1, 999);
      return CaptchaCheckResult(
        status: CaptchaCheckStatus.cooldownActive,
        cooldownUntil: state.cooldownUntil,
        message:
            'Trop d\'échecs. Patientez encore $seconds s avant de réessayer.',
      );
    }

    final challenge = _activeChallenges.remove(challengeId);
    if (challenge == null) {
      return const CaptchaCheckResult(
        status: CaptchaCheckStatus.challengeNotFound,
        message: 'Défi expiré ou introuvable. Un nouveau défi est prêt.',
      );
    }

    if (!now.isBefore(challenge.expiresAt)) {
      return _recordFailure(
        now: now,
        status: CaptchaCheckStatus.expired,
        baseMessage: 'Temps écoulé (30 s). Un nouveau défi est généré.',
      );
    }

    if (!challenge.matchesSelection(selectedItemIds)) {
      return _recordFailure(
        now: now,
        status: CaptchaCheckStatus.wrongSelection,
        baseMessage: 'Sélection incorrecte. Un nouveau défi est généré.',
      );
    }

    await _stateStore.saveState(const CaptchaPersistedState());
    final token = _generateToken();
    _validTokens.add(token);
    return CaptchaCheckResult(
      status: CaptchaCheckStatus.verified,
      token: token,
      message: 'Vérification réussie.',
      remainingAttemptsBeforeCooldown: maxFailures,
    );
  }

  Future<CaptchaCheckResult> _recordFailure({
    required DateTime now,
    required CaptchaCheckStatus status,
    required String baseMessage,
  }) async {
    final prev = await _stateStore.readState();
    final nextFailures = prev.failures + 1;
    if (nextFailures >= maxFailures) {
      final until = now.add(cooldownDuration);
      await _stateStore.saveState(
        CaptchaPersistedState(failures: 0, cooldownUntil: until),
      );
      return CaptchaCheckResult(
        status: status,
        cooldownUntil: until,
        remainingAttemptsBeforeCooldown: 0,
        message:
            '3 échecs consécutifs. Veuillez patienter ${cooldownDuration.inSeconds} s.',
      );
    }

    await _stateStore.saveState(
      CaptchaPersistedState(failures: nextFailures),
    );
    final remaining = maxFailures - nextFailures;
    return CaptchaCheckResult(
      status: status,
      remainingAttemptsBeforeCooldown: remaining,
      message: '$baseMessage ($remaining essai(s) restant(s) avant pause).',
    );
  }

  @override
  Future<bool> consumeToken(String token) async {
    if (token.isEmpty) return false;
    return _validTokens.remove(token);
  }

  String _generateToken() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
