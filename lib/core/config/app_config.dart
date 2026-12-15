import 'package:flutter/foundation.dart';

/// Configuration de la source de données Produits & Stock.

class AppConfig {
  AppConfig._();

  static const bool useWampApi = false;

  /// Base URL de l'API PHP (dossier www/produits_stock/api).
  ///
  /// ⚠️ Adresse selon où tourne l'app :
  /// - **Émulateur Android** : `10.0.2.2` = votre PC (par défaut ici)
  /// - **Téléphone réel**    : l'IP LAN de votre PC, ex. `192.168.1.10`
  ///   (ipconfig dans un terminal, entrée "Adresse IPv4")
  /// - **Windows (desktop)** : `127.0.0.1`
  static String apiBaseUrl = defaultTargetPlatform == TargetPlatform.android
      ? 'http://10.0.2.2/produits_stock/api'
      : 'http://127.0.0.1/produits_stock/api';

  /// Clé API Gemini optionnelle passée via `--dart-define=GEMINI_API_KEY=...`.
  static const String geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');
}
