# HANDOFF — Gestion 4 « Magasins » (Amine)

> Update this file at the end of every work session / agent task. A fresh agent must be able to continue from here alone.

**Repo:** https://github.com/hajeuur/ProjetMobile — **Branch:** `Magasin/Amine`
**Last updated:** 2026-12-26 — **State:** P12 final audit & P0/P1 fixes complete (`125/125` tests passing, `dart format` clean, `flutter analyze` 0 errors/warnings and 11 info lints in `lib/features/magasin/`). Ready for teammate integration & step-5 demo.

## Context in 5 lines
PanierMalin: Flutter app, local SQLite, MVVM, 6 gestions, one owner each. I own Magasins:
reference stores, notify passively when near one (geofence), compass arrow to chosen store,
compute the cheapest basket store (prices + travel cost), sort shopping list by aisle.
Full requirements: `SPEC_MAGASIN.md`. Rules: `/AGENTS.md`.

## Status checklist
- [x] P0  Repo audit + environment check
- [x] P1  Architecture plan approved
- [x] P2  DB layer (models, DAOs, migrations, tests)
- [x] P3  Repositories + `StoreService` + ports/stubs
- [x] P4  CRUD view models + screens (map, list, detail, aisles editor, price records)
- [x] P5  Overpass import + cache
- [x] P6  Geofencing notifications
- [x] P7  Compass (magnetometer)
- [x] P8  Optimal store algorithm + basket comparator screen
- [x] P9  Missing price estimation + aisle sort
- [x] P10 Sort / search / statistics (fl_chart)
- [x] P11 Tests + hardening
- [x] P12 Final audit & fixes (teammate shell integration pending)

## Decisions taken
- **DB:** sqflite (not drift). `StoreSchema` omits `REFERENCES products(id)` on `store_prices.product_id` (matching `RecipeSchema`) so standalone mode works with `PRAGMA foreign_keys = ON`. `AppDatabase.version` bumped to `3` in P10 to add `stores.visit_count` (lightweight counter incremented on debounced geofence `ENTER`).
- **State management:** Provider (`origin/Recette` uses `provider: ^6.1.5+1` + `MultiProvider` + `*_module.dart`).
- **Naming:** Keep `AGENTS.md` folder names (`screens/`, `view_models/`, `ports/`, `data/dao/`, `data/repositories/`) inside `lib/features/magasin/`, while exposing `StoreSchema` and `MagasinModule` to match `origin/Recette`.
- **Map:** `flutter_map` + `latlong2` (OSM tiles, no API key).
  - `shared_preferences: ^2.3.3` (geofence enabled toggle persistence)
  - `geofence_service: ^6.0.0+1`, `flutter_local_notifications: ^23.0.4` (aligned for `wakelock_plus` `dbus` compatibility)
  - `sensors_plus: ^6.1.1` (magnetometer compass in P7)

## Open questions (ask the team / teacher)
1. ~~Provider vs Riverpod — who decides, when?~~ *(Resolved on `origin/Recette`: `provider: ^6.1.5+1` is already used in `pubspec.yaml` and `lib/main.dart` via `MultiProvider`.)*
2. ~~Who writes the shared `DatabaseHelper` (weeks 1-2)?~~ *(Resolved on `origin/Recette`: `AppDatabase` in `lib/core/database/app_database.dart` already exists with `PRAGMA foreign_keys = ON`, `*_schema.dart` pattern, and `// TODO(intégration)` hooks in `_onCreate` / `_onUpgrade`.)*
3. ~~**Branching / base code:**~~ *(Resolved: `origin/Recette` merged into `Magasin/Amine`.)*
4. **Shared `main.dart` & navigation:** Currently `lib/main.dart` on `origin/Recette` boots directly into `RecipesHomeScreen()`. Who owns the shared app shell / bottom navigation or drawer to reach all 6 gestions?
5. **Conventions alignment:** `origin/Recette` uses `ui/` + `viewmodels/` + `integration/gateways.dart` + `*_schema.dart`, whereas `AGENTS.md` specifies `screens/` + `view_models/` + `ports/` + `data/dao/`. Keep `AGENTS.md` naming inside `lib/features/magasin/` (with a `StoreSchema` / `MagasinModule` integration point), or align with `Recette`?
6. Extra columns I want on `stores`: `user_id` (required by spec), `osm_id`, `source`, `created_at`. OK?
7. Interface I need from Gestion 2: `getProductById(id)`, `getProductsByIds(ids)`.
8. Interface I need from Gestion 5: `getActiveListItems(userId)` -> items with `product_id`, `quantity`, `label`; and count of unchecked items.
9. Date of the final defense (planning not dated).
10. **Item-to-aisle mapping (P9):** How should an item map to a store aisle in production? Confirm with Gestion 2 & Gestion 5 whether to rely on `ProductSummary.category` / `defaultAisle` from Gestion 2, manual `aisleHint` assignment in Gestion 5, or both (currently `AisleSorter` checks `aisleHint` -> `defaultAisle` -> configurable `categoryAisleMap` -> label keyword overlap).

## Interfaces I expose to other gestions (via StoreService)
- **Stores:** `getStores(userId, {query, type})`, `getStoreById(id, userId)`, `getFavoriteStore(userId)`, `createStore(store)`, `updateStore(store)`, `deleteStore(id, userId)`, `toggleFavorite(id, userId)`, `recordStoreVisit(storeId, userId)`, `importOverpassCandidates(userId, candidates)`
- **Aisles:** `getAisleOrder(storeId)`, `addAisle(storeId, name)`, `renameAisle(aisle, name)`, `deleteAisle(aisleId)`, `reorderAisles(storeId, orderedAisleIds)`
- **Prices:** `getStorePrices(storeId)`, `getLatestPrice(storeId, productId)`, `getPriceHistory(storeId, productId)`, `getAveragePriceAcrossStores(userId, productId)`, `recordPrice(price)`, `updatePrice(price)`, `deletePrice(priceId)`
- **Cross-gestion read helpers:** `getProductById(id)`, `getProductsByIds(ids)`, `searchProducts(query)`, `getActiveShoppingList(userId)`, `getUncheckedShoppingItemCount(userId)`
- **Basket ranking (P8):** `rankStoresForBasket(userId, {userPosition, travelCoefficientDtPerKm, includeChecked, now})`, `findMostProfitableStore(userId, {userPosition, travelCoefficientDtPerKm})`
- **Aisle sort (P9, for Gestion 5):** `sortItemsByAisle(storeId, items, {categoryAisleMap})`

## Basket ranking formula (P8)
For each store $s$ and active basket items $\{(p_i, q_i)\}$:
- $\text{distanceKm}(s) = \text{haversine}(\text{userPosition}, s) / 1000$ (or `null` when GPS unavailable).
- $\text{travelCost}(s) = (\text{distanceKm}(s) ?? 0) \times k_{\text{travel}}$, with default $k_{\text{travel}} = 0.250\text{ DT/km}$ (configurable).
- For each item $(p_i, q_i)$ with $q_i > 0$:
  - **Exact:** latest `store_prices` row at $s$ exists $\Rightarrow u_i = \text{price}$, $\text{lineCost}_i = u_i \times q_i$.
  - **Estimated:** missing at $s$, at least one other store has a price $\Rightarrow u_i = \text{avg}(\text{other stores' latest prices})$, flagged `estimated`.
  - **Unpriced:** no store has a price $\Rightarrow$ marked `unpriced`, excluded from `itemsCost`/`total`, listed in `missingItems`.
  - **Stale warning:** any price with $\text{age} > 90\text{ days}$ increments `staleCount` and sets `isStale = true` without blocking calculation.
- $\text{itemsCost}(s) = \sum \text{lineCost}_i$, $\text{total}(s) = \text{itemsCost}(s) + \text{travelCost}(s)$.
- Sort ascending by `total`, then fewer `missingItems`, fewer `estimatedCount`, shorter `distanceKm`.

## Interfaces I consume (ports, stubbed until delivered)
- `ProductReader` (Gestion 2) — stub: [x] (`StubProductReader`: 8 Tunisian products)  real: [ ]
- `ShoppingListReader` (Gestion 5) — stub: [x] (`StubShoppingListReader`: 6-item Tunisian list)  real: [ ]

## Session log
| Date | Model used | What was done | Files | Next |
|------|-----------|---------------|-------|------|
| 2026-11-25 | — | Created AGENTS.md, HANDOFF, SPEC, PROMPTS | docs/magasin/* | Run P0 |
| 2026-11-25 | Gemini 4 Hydrogen | P0 repo audit: `Magasin/Amine` has docs only; Flutter app (`AppDatabase`, `Provider`, `Recipes`) exists on `origin/Recette`; `flutter` not in PATH | docs/magasin/HANDOFF.md | Merge base Flutter project (`origin/Recette` or `main`), verify `flutter` SDK, then P1 |
| 2026-11-25 | Gemini 4 Hydrogen | P1 architecture plan drafted (folder tree, DDL, class list, data flows, algorithms, risks, P2–P12 tasks) | docs/magasin/ARCHITECTURE.md, docs/magasin/HANDOFF.md | Review & approve P1 plan, merge `origin/Recette` into `Magasin/Amine`, then start P2 |
| 2026-11-25 | Claude Sonnet 4.6 / Gemini 4 Hydrogen | Merged `origin/Recette`; implemented & verified P2 DB layer (`StoreSchema`, `Store`/`StoreAisle`/`StorePrice`/`OverpassCandidate`, `StoreDao`/`StoreAisleDao`/`StorePriceDao`, `AppDatabase` v2 hook, 25/25 `store_schema_test.dart` passing, `flutter analyze` clean on Magasin + `app_database.dart`). | lib/features/magasin/data/*, lib/features/magasin/models/*, lib/core/database/app_database.dart, test/features/magasin/data/store_schema_test.dart, docs/magasin/HANDOFF.md | Start P3 (Repositories, `StoreService`, ports/stubs, `MagasinModule`) |
| 2026-11-25 | Gemini 4 Hydrogen | Implemented & verified P3: `StoreRepository`, `PriceRepository`, `StoreService` (sole write entry point), `ProductReader`/`ShoppingListReader` ports + `StubProductReader`/`StubShoppingListReader` (Tunisian products + 6-item list), `MagasinModule` Provider DI, 9 new unit tests in `store_service_test.dart` (34/34 passing, `flutter analyze` clean). | lib/features/magasin/data/repositories/*, lib/features/magasin/ports/*, lib/features/magasin/services/store_service.dart, lib/features/magasin/magasin_module.dart, test/features/magasin/services/store_service_test.dart, docs/magasin/HANDOFF.md | Start P4 (CRUD ViewModels + screens) |
| 2026-11-25 | Gemini 4 Hydrogen | Implemented & verified P4: added `flutter_map: ^7.0.2` & `latlong2: ^0.9.1`; created `MagasinStrings`, 5 `ChangeNotifier` ViewModels (`StoreListViewModel`, `StoreMapViewModel`, `StoreDetailViewModel`, `AisleEditorViewModel`, `PriceRecordsViewModel`), `StoreFormDialog`, 5 CRUD screens (`StoreListScreen`, `StoreMapScreen` with long-press add, `StoreDetailScreen`, `AisleEditorScreen` with `ReorderableListView`, `PriceRecordsScreen`), `MagasinModule` provider wiring, and 3 widget tests in `store_list_screen_test.dart` (37/37 passing, `flutter analyze` clean). | pubspec.yaml, lib/features/magasin/l10n/*, lib/features/magasin/view_models/*, lib/features/magasin/screens/*, lib/features/magasin/magasin_module.dart, test/features/magasin/screens/store_list_screen_test.dart, docs/magasin/HANDOFF.md | Start P5 (Overpass import + cache) |
| 2026-11-28 | Claude Sonnet 4.6 / Gemini 4 Hydrogen | Implemented P5: `OverpassParser` (pure Dart), `OverpassClient` (http POST, 15 s timeout, 1 retry, friendly French offline/error messages), `OverpassImportViewModel`, `OverpassImportScreen`, `MagasinStrings` OSM strings, `MagasinModule` + `StoreListScreen` import action, `overpass_response.json` fixture + `overpass_parser_test.dart`. Note: `flutter analyze` and `flutter test` hung in sandbox (see Known issues); verify locally. | lib/features/magasin/api/*, lib/features/magasin/view_models/overpass_import_view_model.dart, lib/features/magasin/screens/overpass_import_screen.dart, lib/features/magasin/l10n/magasin_strings.dart, lib/features/magasin/magasin_module.dart, lib/features/magasin/screens/store_list_screen.dart, test/features/magasin/api/*, docs/magasin/HANDOFF.md | Verify `flutter analyze` & `flutter test` locally, then start P6 (Geofencing notifications) |
| 2026-11-28 | Gemini 4 Hydrogen | Implemented & verified P7 (Compass): added `sensors_plus: ^6.1.1`, pure-Dart `GeoMath` + `geo_math_test.dart`, `CompassViewModel`, `CompassScreen`, navigation from `StoreListScreen` & `StoreDetailScreen`; aligned `geofence_service: ^6.0.0+1` & `flutter_local_notifications: ^23.0.4`, switched Magasin screens to `material_ui`, fixed `overpass_parser_test.dart` & `store_list_screen_test.dart` (`76/76` passing, `0` analyzer errors/warnings). | pubspec.yaml, lib/features/magasin/utils/geo_math.dart, lib/features/magasin/view_models/compass_view_model.dart, lib/features/magasin/screens/compass_screen.dart, lib/features/magasin/screens/geofence_settings_screen.dart, lib/features/magasin/screens/store_list_screen.dart, lib/features/magasin/screens/store_detail_screen.dart, lib/features/magasin/services/geofence_manager.dart, lib/features/magasin/l10n/magasin_strings.dart, test/features/magasin/utils/geo_math_test.dart, test/features/magasin/api/overpass_parser_test.dart, test/features/magasin/services/geofence_manager_test.dart, docs/magasin/HANDOFF.md | Start P8 (Optimal store algorithm + basket comparator screen) |
| 2026-11-28 | Gemini 4 Hydrogen | Implemented & verified P8: pure-Dart `BasketRanker` + table-driven `basket_ranker_test.dart`, `StoreService.rankStoresForBasket` / `findMostProfitableStore`, `BasketComparatorViewModel`, `BasketComparatorScreen` feeding winner to `CompassScreen`, `StoreListScreen` comparator button, `basket_comparator_screen_test.dart`, updated `HANDOFF.md` with formula. | lib/features/magasin/utils/basket_ranker.dart, lib/features/magasin/services/store_service.dart, lib/features/magasin/view_models/basket_comparator_view_model.dart, lib/features/magasin/screens/basket_comparator_screen.dart, lib/features/magasin/screens/store_list_screen.dart, lib/features/magasin/l10n/magasin_strings.dart, test/features/magasin/utils/basket_ranker_test.dart, test/features/magasin/screens/basket_comparator_screen_test.dart, docs/magasin/HANDOFF.md | Start P9 (Missing price estimation UX + aisle sort) |
| 2026-11-28 | Gemini 4 Hydrogen | Implemented & verified P9: pure-Dart `AisleSorter` with configurable `categoryAisleMap` + `aisle_sorter_test.dart`, exposed `StoreService.sortItemsByAisle(storeId, items)` for Gestion 5 + `store_service_test.dart` test, recorded item-to-aisle mapping open point in `HANDOFF.md`. | lib/features/magasin/utils/aisle_sorter.dart, lib/features/magasin/services/store_service.dart, test/features/magasin/utils/aisle_sorter_test.dart, test/features/magasin/services/store_service_test.dart, docs/magasin/HANDOFF.md | Start P10 (Sort / search / statistics with `fl_chart`) |
| 2026-11-28 | Gemini 4 Hydrogen | Implemented & verified P10: `StoreSchema` v3 migration (`stores.visit_count`, `AppDatabase.version = 3`), `StoreService.recordStoreVisit` + `GeofenceManager` `ENTER` visit counter, `StoreListViewModel` sorting (name, distance, average basket) + sort menu in `StoreListScreen`, `StatsViewModel` + `StatsScreen` (`fl_chart` `BarChart` for most-visited stores + `LineChart` for per-store product price evolution), tests (`98/98` passing, `flutter analyze` 0 errors/warnings). | lib/core/database/app_database.dart, lib/features/magasin/*, test/features/magasin/*, docs/magasin/HANDOFF.md | Start P11 (Tests + hardening) |
| 2026-12-26 | Gemini Hydrogen (Medium) | P11 tests & hardening: added `overpass_client_test.dart` (`MockClient` HTTP/retry/JSON/network tests) and edge-case unit tests in `store_service_test.dart`, `basket_ranker_test.dart`, `aisle_sorter_test.dart`, `geo_math_test.dart` (`122/122` passing, `dart format` clean, `flutter analyze` 0 errors/warnings, 11 info lints). Logged 3 production bugs in Known issues without modifying production code. | test/features/magasin/api/overpass_client_test.dart, test/features/magasin/services/store_service_test.dart, test/features/magasin/utils/basket_ranker_test.dart, test/features/magasin/utils/aisle_sorter_test.dart, test/features/magasin/utils/geo_math_test.dart, docs/magasin/HANDOFF.md | Start P12 (Final review + integration with teammates) |
| 2026-12-26 | Gemini Hydrogen (Medium) | P12 final audit & P0/P1 fixes: fixed `StoreListViewModel` unpriced-store sort, `GeofenceManager` `store_<id>` keying + 30s interval, `AisleSorter` `<3`-char token guard, `GeofenceSettingsScreen` `ColorScheme` theme colors, and `AisleEditorScreen` dialog controller disposal; added 3 regression tests (`125/125` passing, `dart format` clean, `flutter analyze` 0 errors/warnings). | lib/features/magasin/view_models/store_list_view_model.dart, lib/features/magasin/services/geofence_manager.dart, lib/features/magasin/utils/aisle_sorter.dart, lib/features/magasin/screens/geofence_settings_screen.dart, lib/features/magasin/screens/aisle_editor_screen.dart, test/features/magasin/*, docs/magasin/HANDOFF.md | Wire `MagasinModule` into shared `main.dart` & swap `ProductReader`/`ShoppingListReader` stubs when teammates deliver |

## Known issues / tech debt
- Pre-existing `ambiguous_import` for `GlobalMaterialLocalizations` in `lib/main.dart:53` (from `origin/Recette`, outside Magasin scope).
- **Agent test & lint runner:** `flutter pub get`, `flutter analyze lib/features/magasin test/features/magasin`, and `flutter test test/features/magasin` run directly in this environment. On Windows PowerShell 5.1, chain commands with `;` instead of `&&`.
- **UI package:** Use `package:material_ui/material_ui.dart` (not `package:flutter/material.dart`) in Magasin screens and widget tests to match the project SDK and avoid `MaterialLocalizations` / deprecation issues.
- **Lint (P11) — `flutter analyze lib/features/magasin test/features/magasin`:** 11 `info`-level lints remain in `lib/features/magasin/` (`prefer_initializing_formals` in `overpass_client.dart`, `compass_view_model.dart`, `geofence_settings_view_model.dart`, `overpass_import_view_model.dart`; `curly_braces_in_flow_control_structures` in `overpass_parser.dart:89`).
