import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Empreinte salée issue d'un algorithme lent de dérivation de clé.
class PasswordDigest {
  const PasswordDigest({required this.hash, required this.salt});

  final String hash;
  final String salt;
}

/// Hachage de mots de passe via PBKDF2-HMAC-SHA256 avec sel aléatoire unique.
class PasswordHasher {
  PasswordHasher({
    this.iterations = defaultIterations,
    this.saltBytes = 16,
    this.bits = 256,
    Random? random,
  })  : _random = random ?? Random.secure(),
        _algorithm = Pbkdf2(
          macAlgorithm: Hmac.sha256(),
          iterations: iterations,
          bits: bits,
        );

  static const int defaultIterations = 100000;

  final int iterations;
  final int saltBytes;
  final int bits;
  final Random _random;
  final Pbkdf2 _algorithm;

  Future<PasswordDigest> hash(String password) async {
    final salt = List<int>.generate(saltBytes, (_) => _random.nextInt(256));
    final key = await _algorithm.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    final bytes = await key.extractBytes();
    return PasswordDigest(
      hash: base64Encode(bytes),
      salt: base64Encode(salt),
    );
  }

  Future<bool> verify(
    String password, {
    required String hash,
    required String salt,
  }) async {
    final List<int> expected;
    final List<int> saltData;
    try {
      expected = base64Decode(hash);
      saltData = base64Decode(salt);
    } catch (_) {
      return false;
    }
    if (expected.isEmpty || saltData.isEmpty) return false;
    final key = await _algorithm.deriveKeyFromPassword(
      password: password,
      nonce: saltData,
    );
    final actual = await key.extractBytes();
    return _constantTimeEquals(actual, expected);
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
