# Produits & Stock — Flutter

Module **Produits et Stock**: entité `products`,
capteurs **caméra / lampe / NFC**, API **Open Food Facts**, données persistées
dans une base locale **Hive** (`hive_ce`) — l'API 
## Démarrage

```bash
flutter pub get
flutter run          # émulateur Android recommandé (caméra simulée)
```

Aucun serveur n'est nécessaire : les données sont stockées localement dans Hive
(5 produits de démo sont insérés au premier lancement).

## Structure

```
lib/
  core/
    config/app_config.dart        # bascule Hive (défaut) / API WAMP + base URL
    db/app_database.dart          # boîte Hive locale (`products`)
    db/demo_data.dart             # produits de démo (premier lancement)
  features/products/
    models/product.dart           # entité `products`
    repositories/
      product_repository.dart     # interface (source de données interchangeable)
      api_product_repository.dart # → API PHP WAMP (MySQL)
      hive_product_repository.dart   # → Hive local (défaut, hors-ligne)
    services/
      open_food_facts_service.dart # lookup code-barres → pré-remplissage
      nfc_service.dart             # stub NFC (à brancher sur flutter_nfc_kit)
    providers/products_provider.dart # état (ChangeNotifier + Provider)
    screens/
      products_list_screen.dart    # liste + recherche + filtre "stock bas"
      product_form_screen.dart     # création / édition
      barcode_scan_screen.dart     # scan caméra + lampe + NFC
    widgets/product_card.dart      # carte produit (+/- stock, alerte seuil)
```

## Configuration

| Réglage | Où | Effet |
|---|---|---|
| `AppConfig.useWampApi` | `lib/core/config/app_config.dart` | `false` = Hive (défaut), `true` =  |
| `AppConfig.apiBaseUrl` | idem | Émulateur `10.0.2.2` / téléphone : IP LAN de votre PC |

Le code-barres scanné est d'abord cherché en stock local, puis sur
**Open Food Facts** pour pré-remplir la fiche (nom, marque, image).

## Tests

```bash
flutter analyze   # 0 issue
flutter test      # 28 tests : modèle, Hive (dossier temporaire), API (HTTP mocké), OFF, widgets
```

## Équipe — rôles (rappel)

Chaque gestion CRUD son entité ; les autres **consultent** en lecture :
`users/household_members` · **`products` (ce module)** · `recipes/meal_plans` ·
`stores` · `shopping_lists/receipts/budgets` · `activities/daily_reports`.
