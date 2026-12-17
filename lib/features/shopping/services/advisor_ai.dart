import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/shopping_repository.dart';

/// Erreur affichable telle quelle à l'utilisateur.
class AdvisorAiException implements Exception {
  const AdvisorAiException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Où tourne Ollama, vu depuis l'appareil.
enum AdvisorAddress {
  emulator('Émulateur Android', 'http://10.0.2.2:11434'),
  usb('Téléphone en USB', 'http://localhost:11434'),
  wifi('Téléphone en Wi-Fi', null);

  const AdvisorAddress(this.label, this.url);
  final String label;

  /// Adresse fixe ; null pour le Wi-Fi (IP du PC à saisir).
  final String? url;

  static AdvisorAddress of(String url) {
    for (final a in values) {
      if (a.url == url) return a;
    }
    return wifi;
  }
}

/// Réglages du Conseiller Malin. Mêmes clés et mêmes valeurs par défaut que
/// le Chef IA de la gestion 3 (ai.enabled, ai.baseUrl, ai.model) : une seule
/// configuration Ollama une fois les gestions fusionnées.
class AdvisorAiSettings {
  AdvisorAiSettings({
    this.enabled = true,
    String? baseUrl,
    this.model = defaultModel,
    this.tickets = true,
    this.budget = true,
    this.cheaper = true,
  }) : baseUrl = baseUrl ?? defaultBaseUrl;

  static const defaultModel = 'qwen2.5';

  /// Émulateur Android : 10.0.2.2 est l'adresse du PC qui le fait tourner.
  static String get defaultBaseUrl =>
      defaultTargetPlatform == TargetPlatform.android ? AdvisorAddress.emulator.url! : 'http://localhost:11434';

  final bool enabled;

  /// Adresse du serveur Ollama, ex. http://192.168.1.20:11434
  final String baseUrl;

  /// Modèle Ollama, ex. qwen2.5, qwen2.5:3b.
  final String model;

  /// Volets du Conseiller (un interrupteur chacun) : comprendre les tickets,
  /// expliquer le budget, proposer moins cher.
  final bool tickets;
  final bool budget;
  final bool cheaper;

  AdvisorAiSettings copyWith({
    bool? enabled,
    String? baseUrl,
    String? model,
    bool? tickets,
    bool? budget,
    bool? cheaper,
  }) =>
      AdvisorAiSettings(
        enabled: enabled ?? this.enabled,
        baseUrl: baseUrl ?? this.baseUrl,
        model: model ?? this.model,
        tickets: tickets ?? this.tickets,
        budget: budget ?? this.budget,
        cheaper: cheaper ?? this.cheaper,
      );
}

/// Réglages enregistrés dans shopping_settings (tables de la gestion 5).
class AdvisorSettingsStore {
  AdvisorSettingsStore(this.repo);
  final ShoppingRepository repo;

  Future<AdvisorAiSettings> load() async {
    final enabled = await repo.setting('ai.enabled');
    final url = await repo.setting('ai.baseUrl');
    final model = await repo.setting('ai.model');
    Future<bool> on(String key) async => (await repo.setting(key)) != '0';
    return AdvisorAiSettings(
      tickets: await on('advisor.tickets'),
      budget: await on('advisor.budget'),
      cheaper: await on('advisor.cheaper'),
      enabled: enabled == null ? true : enabled == '1',
      baseUrl: (url == null || url.trim().isEmpty) ? null : url.trim(),
      model: (model == null || model.trim().isEmpty) ? AdvisorAiSettings.defaultModel : model.trim(),
    );
  }

  Future<void> save(AdvisorAiSettings s) async {
    await repo.setSetting('ai.enabled', s.enabled ? '1' : '0');
    await repo.setSetting('ai.baseUrl', s.baseUrl.trim());
    await repo.setSetting('ai.model', s.model.trim());
    await repo.setSetting('advisor.tickets', s.tickets ? '1' : '0');
    await repo.setSetting('advisor.budget', s.budget ? '1' : '0');
    await repo.setSetting('advisor.cheaper', s.cheaper ? '1' : '0');
  }
}

/// Message de la conversation envoyée au modèle.
class AdvisorMessage {
  const AdvisorMessage(this.role, this.content);
  const AdvisorMessage.system(this.content) : role = 'system';
  const AdvisorMessage.user(this.content) : role = 'user';
  const AdvisorMessage.assistant(this.content) : role = 'assistant';

  final String role;
  final String content;

  Map<String, Object> toJson() => {'role': role, 'content': content};
}

/// Résultat de « Tester la connexion ».
class AdvisorConnection {
  const AdvisorConnection({required this.models, required this.model});

  /// Modèles installés sur le serveur.
  final List<String> models;

  /// Modèle choisi dans les réglages.
  final String model;

  /// « qwen2.5 » est installé sous le nom « qwen2.5:latest ».
  bool get modelInstalled => models.any((m) => m == model || m == '$model:latest');
}

/// Le modèle d'IA vu par la gestion 5. Interface : remplacée par une fausse
/// implémentation dans les tests.
abstract interface class AdvisorAi {
  Future<AdvisorAiSettings> settings();
  Future<void> saveSettings(AdvisorAiSettings s);

  /// Joint le serveur et liste les modèles installés.
  Future<AdvisorConnection> testConnection();

  /// Envoie la conversation et renvoie le texte complet de la réponse.
  /// [format] : schéma JSON imposé à la réponse (sinon texte libre).
  /// [onProgress] reçoit le nombre de caractères déjà reçus.
  Future<String> complete(
    List<AdvisorMessage> messages, {
    Map<String, Object>? format,
    int maxTokens = 600,
    double temperature = 0.3,
    void Function(int chars)? onProgress,
  });
}

/// Implémentation avec Ollama, en local sur le PC : aucune donnée ne part sur
/// internet. API : `GET /api/tags` (modèles installés) et `POST /api/chat`
/// (réponse en flux d'objets JSON, un par ligne, le dernier avec done: true).
class OllamaAdvisorAi implements AdvisorAi {
  OllamaAdvisorAi(this.store, {http.Client? client}) : _client = client ?? http.Client();

  final AdvisorSettingsStore store;
  final http.Client _client;

  /// Délai pour joindre le serveur.
  static const connectTimeout = Duration(seconds: 15);

  /// Délai maximum sans recevoir de morceau de réponse (le premier appel
  /// charge le modèle en mémoire).
  static const idleTimeout = Duration(seconds: 150);

  @override
  Future<AdvisorAiSettings> settings() => store.load();

  @override
  Future<void> saveSettings(AdvisorAiSettings s) => store.save(s);

  Uri _uri(AdvisorAiSettings s, String path) {
    final base = s.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse('$base$path');
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw AdvisorAiException('Adresse du serveur invalide : « ${s.baseUrl} » (ex. http://192.168.1.20:11434).');
    }
    return uri;
  }

  AdvisorAiException _unreachable(AdvisorAiSettings s) {
    final hint = switch (AdvisorAddress.of(s.baseUrl)) {
      AdvisorAddress.emulator => ' Sur un vrai téléphone, 10.0.2.2 ne marche pas : choisissez « Téléphone en USB ».',
      AdvisorAddress.usb => ' Avec le câble USB, lancez sur le PC : adb reverse tcp:11434 tcp:11434',
      AdvisorAddress.wifi => ' En Wi-Fi : même réseau que le PC, Ollama ouvert au réseau et port 11434 autorisé.',
    };
    return AdvisorAiException('Impossible de joindre Ollama à ${s.baseUrl}. Vérifiez qu\'Ollama est lancé sur le PC.$hint');
  }

  @override
  Future<AdvisorConnection> testConnection() async {
    final s = await settings();
    final uri = _uri(s, '/api/tags');
    final http.Response res;
    try {
      res = await _client.get(uri).timeout(connectTimeout);
    } catch (_) {
      throw _unreachable(s);
    }
    if (res.statusCode != 200) throw AdvisorAiException('Ollama a répondu ${res.statusCode}.');
    final Object? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const AdvisorAiException('Réponse illisible : est-ce bien Ollama à cette adresse ?');
    }
    final models = body is Map && body['models'] is List ? body['models'] as List : const [];
    return AdvisorConnection(
      models: [for (final m in models) if (m is Map && m['name'] is String) m['name'] as String],
      model: s.model,
    );
  }

  @override
  Future<String> complete(
    List<AdvisorMessage> messages, {
    Map<String, Object>? format,
    int maxTokens = 600,
    double temperature = 0.3,
    void Function(int chars)? onProgress,
  }) async {
    final s = await settings();
    if (!s.enabled) throw const AdvisorAiException('Le Conseiller Malin est désactivé dans les réglages.');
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
      if (text.contains('not found')) {
        throw AdvisorAiException('Le modèle « ${s.model} » n\'est pas installé. Sur le PC : ollama pull ${s.model}');
      }
      throw AdvisorAiException('Ollama a répondu ${res.statusCode}${text.isEmpty ? '' : ' : $text'}');
    }

    final out = StringBuffer();
    try {
      await for (final line
          in res.stream.transform(utf8.decoder).transform(const LineSplitter()).timeout(idleTimeout)) {
        if (line.trim().isEmpty) continue;
        final chunk = jsonDecode(line);
        if (chunk is! Map) continue;
        if (chunk['error'] != null) throw AdvisorAiException('Erreur d\'Ollama : ${chunk['error']}');
        final message = chunk['message'];
        final content = message is Map ? message['content'] : null;
        if (content is String && content.isNotEmpty) {
          out.write(content);
          onProgress?.call(out.length);
        }
        if (chunk['done'] == true) break;
      }
    } on AdvisorAiException {
      rethrow;
    } on TimeoutException {
      throw const AdvisorAiException('Le Conseiller met trop de temps à répondre. Essayez un modèle plus léger (ex. qwen2.5:3b).');
    } on FormatException {
      throw const AdvisorAiException('Réponse d\'Ollama illisible.');
    } catch (_) {
      throw _unreachable(s);
    }
    final text = out.toString().trim();
    if (text.isEmpty) throw const AdvisorAiException('Le Conseiller n\'a rien répondu, réessayez.');
    return text;
  }
}
