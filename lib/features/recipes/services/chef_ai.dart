import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/recipe_repository.dart';
import '../logic/chef_prompts.dart';

/// Erreur affichable telle quelle à l'utilisateur.
class ChefAiException implements Exception {
  const ChefAiException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Réglages du Chef IA, modifiables dans l'application.
class ChefAiSettings {
  ChefAiSettings({this.enabled = true, String? baseUrl, this.model = defaultModel})
      : baseUrl = baseUrl ?? defaultBaseUrl;

  static const defaultModel = 'qwen2.5';

  /// Sur l'émulateur Android, 10.0.2.2 est l'adresse du PC qui le fait tourner.
  /// Sur un vrai téléphone, il faut mettre l'adresse IP du PC sur le Wi-Fi.
  static String get defaultBaseUrl =>
      defaultTargetPlatform == TargetPlatform.android ? 'http://10.0.2.2:11434' : 'http://localhost:11434';

  final bool enabled;

  /// Adresse du serveur Ollama, ex. http://192.168.1.20:11434
  final String baseUrl;

  /// Nom du modèle Ollama, ex. qwen2.5, qwen2.5:3b, mistral.
  final String model;

  ChefAiSettings copyWith({bool? enabled, String? baseUrl, String? model}) => ChefAiSettings(
        enabled: enabled ?? this.enabled,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
      );
}

/// Enregistre les réglages (clés « ai.enabled », « ai.baseUrl », « ai.model »).
///
/// Par défaut dans la table `recipe_settings`. Dans l'application intégrée,
/// [ChefAiSettingsStore.shared] lit et écrit au même endroit que le Conseiller
/// Malin de la gestion 5 (mêmes clés, mêmes valeurs) : Ollama ne se règle
/// qu'une fois pour les deux IA.
class ChefAiSettingsStore {
  ChefAiSettingsStore(RecipeRepository repo)
      : _read = repo.getSetting,
        _write = repo.setSetting;

  ChefAiSettingsStore.shared({required this._read, required this._write});

  final Future<String?> Function(String key) _read;
  final Future<void> Function(String key, String value) _write;

  Future<ChefAiSettings> load() async {
    final enabled = await _read('ai.enabled');
    final url = await _read('ai.baseUrl');
    final model = await _read('ai.model');
    return ChefAiSettings(
      enabled: enabled == null ? true : enabled == '1',
      baseUrl: (url == null || url.trim().isEmpty) ? null : url.trim(),
      model: (model == null || model.trim().isEmpty) ? ChefAiSettings.defaultModel : model.trim(),
    );
  }

  Future<void> save(ChefAiSettings s) async {
    await _write('ai.enabled', s.enabled ? '1' : '0');
    await _write('ai.baseUrl', s.baseUrl.trim());
    await _write('ai.model', s.model.trim());
  }
}

/// Le modèle d'IA vu par l'application. Interface : en test, on la remplace
/// par une fausse implémentation ; on pourrait aussi brancher un autre moteur.
abstract interface class ChefAi {
  Future<ChefAiSettings> settings();
  Future<void> saveSettings(ChefAiSettings s);

  /// Modèles installés sur le serveur (sert aussi de test de connexion).
  Future<List<String>> availableModels();

  /// Demande une recette au format JSON imposé et la convertit.
  /// [onProgress] reçoit le nombre de caractères déjà générés.
  Future<ChefDraft> suggestRecipe(
    List<ChefMessage> messages, {
    required int userId,
    required int fallbackServings,
    void Function(int chars)? onProgress,
  });

  /// Réponse libre et courte (question pendant la cuisine).
  Future<String> chat(List<ChefMessage> messages);
}

/// Implémentation avec Ollama, qui tourne en local sur le PC : aucune donnée ne
/// part sur internet. API utilisée : `POST /api/chat` (réponse en flux NDJSON)
/// et `GET /api/tags` (liste des modèles).
class OllamaChefAi implements ChefAi {
  OllamaChefAi(this.store, {http.Client? client}) : _client = client ?? http.Client();

  final ChefAiSettingsStore store;
  final http.Client _client;

  /// Délai pour joindre le serveur.
  static const connectTimeout = Duration(seconds: 15);

  /// Délai maximum sans recevoir de morceau de réponse (le chargement du
  /// modèle en mémoire peut prendre du temps la première fois).
  static const idleTimeout = Duration(seconds: 150);

  @override
  Future<ChefAiSettings> settings() => store.load();

  @override
  Future<void> saveSettings(ChefAiSettings s) => store.save(s);

  Uri _uri(ChefAiSettings s, String path) {
    final base = s.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse('$base$path');
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw ChefAiException('Adresse du serveur invalide : « ${s.baseUrl} » (ex. http://192.168.1.20:11434).');
    }
    return uri;
  }

  ChefAiException _unreachable(ChefAiSettings s) => ChefAiException(
        'Impossible de joindre Ollama à ${s.baseUrl}. Vérifiez qu\'Ollama est lancé sur le PC '
        'et que l\'adresse est correcte dans les réglages du Chef IA (⚙). '
        '${s.baseUrl.contains('10.0.2.2') ? 'Sur un vrai téléphone, 10.0.2.2 ne marche pas : choisissez « Téléphone par câble USB ».' : ''}'
            .trim(),
      );

  @override
  Future<List<String>> availableModels() async {
    final s = await settings();
    final http.Response res;
    try {
      res = await _client.get(_uri(s, '/api/tags')).timeout(connectTimeout);
    } on ChefAiException {
      rethrow;
    } catch (_) {
      throw _unreachable(s);
    }
    if (res.statusCode != 200) throw ChefAiException('Ollama a répondu ${res.statusCode}.');
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final models = body is Map && body['models'] is List ? body['models'] as List : const [];
    return [for (final m in models) if (m is Map && m['name'] is String) m['name'] as String];
  }

  /// Envoie la conversation et assemble la réponse reçue morceau par morceau.
  Future<String> _chat(
    List<ChefMessage> messages, {
    Map<String, Object>? format,
    required int maxTokens,
    required double temperature,
    void Function(int chars)? onProgress,
  }) async {
    final s = await settings();
    if (!s.enabled) throw const ChefAiException('Le Chef IA est désactivé dans ses réglages.');
    final request = http.Request('POST', _uri(s, '/api/chat'))
      ..headers['Content-Type'] = 'application/json; charset=utf-8'
      ..body = jsonEncode({
        'model': s.model,
        'messages': [for (final m in messages) m.toJson()],
        'stream': true,
        'format': ?format,
        'keep_alive': '15m',
        'options': {'temperature': temperature, 'num_predict': maxTokens},
      });

    final http.StreamedResponse res;
    try {
      res = await _client.send(request).timeout(connectTimeout);
    } catch (_) {
      throw _unreachable(s);
    }
    if (res.statusCode != 200) {
      final text = await res.stream.bytesToString().catchError((_) => '');
      if (res.statusCode == 404 && text.contains('not found')) {
        throw ChefAiException('Le modèle « ${s.model} » n\'est pas installé. Sur le PC : ollama pull ${s.model}');
      }
      throw ChefAiException('Ollama a répondu ${res.statusCode} : $text');
    }

    final out = StringBuffer();
    try {
      await for (final line in res.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(idleTimeout)) {
        if (line.trim().isEmpty) continue;
        final chunk = jsonDecode(line);
        if (chunk is! Map) continue;
        if (chunk['error'] != null) throw ChefAiException('Erreur d\'Ollama : ${chunk['error']}');
        final content = chunk['message'] is Map ? chunk['message']['content'] : null;
        if (content is String && content.isNotEmpty) {
          out.write(content);
          onProgress?.call(out.length);
        }
        if (chunk['done'] == true) break;
      }
    } on ChefAiException {
      rethrow;
    } on TimeoutException {
      throw const ChefAiException('Le Chef IA met trop de temps à répondre. Essayez un modèle plus léger (ex. qwen2.5:3b).');
    } on FormatException {
      throw const ChefAiException('Réponse d\'Ollama illisible.');
    } catch (_) {
      throw _unreachable(s);
    }
    return out.toString();
  }

  @override
  Future<ChefDraft> suggestRecipe(
    List<ChefMessage> messages, {
    required int userId,
    required int fallbackServings,
    void Function(int chars)? onProgress,
  }) async {
    final text = await _chat(messages, format: chefRecipeSchema, maxTokens: 1200, temperature: 0.6, onProgress: onProgress);
    try {
      return parseChefDraft(jsonDecode(text), userId: userId, fallbackServings: fallbackServings);
    } on FormatException catch (e) {
      throw ChefAiException(e.message.isEmpty ? 'Recette proposée illisible, réessayez.' : e.message);
    }
  }

  @override
  Future<String> chat(List<ChefMessage> messages) async {
    final text = cleanSpokenAnswer(await _chat(messages, maxTokens: 220, temperature: 0.4));
    if (text.isEmpty) throw const ChefAiException('Le Chef n\'a pas répondu, reformulez la question.');
    return text;
  }
}
