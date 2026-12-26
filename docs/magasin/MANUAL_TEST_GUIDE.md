# Manual Test Guide — Gestion 4 « Magasins » (`Magasin/Amine`)

Use this checklist to manually verify every feature of **Gestion 4 — Magasins** on an Android device.

---

## 0. Build & Install the APK

1. Ensure `lib/main.dart` compiles and exposes **Magasins** (see note in chat if `MagasinModule` is not yet wired into `main.dart`).
2. Build a debug or release APK:
   ```powershell
   # Debug APK (faster, allows mock locations / hot reload)
   flutter build apk --debug

   # Or Release APK (smaller, closer to final demo performance)
   flutter build apk --release
   ```
3. Output path:
   - Debug: `build/app/outputs/flutter-apk/app-debug.apk`
   - Release: `build/app/outputs/flutter-apk/app-release.apk`
4. Install on a USB-connected Android phone (with **USB Debugging** enabled):
   ```powershell
   flutter install
   # or directly with adb:
   adb install -r build/app/outputs/flutter-apk/app-release.apk
   ```

---

## 1. Store List, Search, Filter & Sort (`StoreListScreen`)

- [ ] **Empty state:** On a fresh install with no stores, verify the French empty-state message appears.
- [ ] **Search by name:** Type a partial store name in the search bar → list filters live; clearing restores all stores.
- [ ] **Filter by type:** Tap type filter chips (`Supermarché`, `Épicerie`, `Marché`, `Tous`) → list updates accordingly.
- [ ] **Sort by Name (`Nom`):** Stores appear alphabetically.
- [ ] **Sort by Distance (`Distance`):** Stores sort nearest-first using GPS/last-known position, showing distance badges.
- [ ] **Sort by Average Basket (`Panier moyen`):** Stores with recorded prices sort cheapest-first; stores with **no recorded prices** appear **after** priced stores.

---

## 2. Store CRUD (`StoreListScreen` & `StoreFormDialog`)

- [ ] **Manual add:** Tap **+** → fill Name, Type, Latitude, Longitude, Address, Opening Hours, Notification Radius (`m`) → Save. Verify the store appears in the list.
- [ ] **Validation:** Try saving with an empty name or radius `<= 0` → French validation error shown; form does not submit.
- [ ] **Favorite toggle:** Tap the star/heart icon on a store → favorite state toggles and persists after reopening the screen.
- [ ] **Edit store:** Open a store → tap Edit → change opening hours or radius → Save → updated values appear.
- [ ] **Delete store:** Tap delete → confirm in the French dialog → store disappears (and its aisles/prices are cascade-deleted).

---

## 3. Store Map (`StoreMapScreen`)

- [ ] **Markers:** Open the map → all saved stores appear as pins on the OpenStreetMap layer.
- [ ] **Long-press to add:** Long-press anywhere on the map → `StoreFormDialog` opens pre-filled with the tapped `latitude` & `longitude` → Save → new pin appears immediately.
- [ ] **Tap marker:** Tap a pin → store summary card / navigation to `StoreDetailScreen` works.

---

## 4. OpenStreetMap Overpass Import (`OverpassImportScreen`)

- [ ] **Online import:** Tap the OSM import action → wait for candidates within radius → select 2–3 stores (or **Tout sélectionner**) → tap Import.
- [ ] **Deduplication:** Re-run the import in the same area → already-imported stores (`osm_id`) do not create duplicates.
- [ ] **Offline / error handling:** Turn on **Airplane Mode** and trigger Overpass import → a friendly French error message appears without crashing, and local stores remain accessible.

---

## 5. Aisles Editor & Price Records (`StoreDetailScreen`, `AisleEditorScreen`, `PriceRecordsScreen`)

- [ ] **Add aisle:** Open a store → **Rayons** → add 3 aisles (e.g., `Fruits & Légumes`, `Produits laitiers`, `Boulangerie`).
- [ ] **Rename aisle:** Edit an aisle name → new name persists.
- [ ] **Reorder aisles:** Drag-and-drop an aisle using `ReorderableListView` → leave and reopen the screen → new order is preserved.
- [ ] **Delete aisle:** Delete an aisle → removed from list and DB.
- [ ] **Record price:** Open **Prix** → pick a product (from `StubProductReader` or real Gestion 2) → enter price (e.g. `2.450`) → Save → displays formatted with **3 decimals + `DT`** (`2.450 DT`).
- [ ] **Edit & delete price:** Edit a recorded price, then add another price on a different date to build history, and test deleting one entry.

---

## 6. Basket Comparator (`BasketComparatorScreen`)

- [ ] **Setup:** Ensure at least 2 stores exist with different prices for stubbed shopping list items, and leave 1 item missing in one store so estimation triggers.
- [ ] **Ranking:** Open **Comparateur de panier** → verify stores are ranked ascending by `total = itemsCost + travelCost`.
- [ ] **Travel cost slider:** Drag the `DT/km` slider → `travelCost` and `total` recalculate live, and ranking updates if a closer store becomes cheaper overall.
- [ ] **Missing-price estimation:** Verify the store missing a product price shows an **Est.** / *estimé* indicator using the average of other stores' prices.
- [ ] **Unpriced items:** If no store has a price for an item, verify it is listed under missing/unpriced items without crashing.

---

## 7. Magnetometer Compass — Step 5 Demo (`CompassScreen`)

- [ ] **Comparator → Compass handoff:** On `BasketComparatorScreen`, tap **« Y aller (boussole) »** on the `#1` winning store → `CompassScreen` opens with that winning store pre-selected.
- [ ] **Permission flow:** On first launch, verify French explanation is shown before requesting location permission. Test denying once (shows retry button) and granting (`While in use`).
- [ ] **Real-time arrow & distance:** Rotate the phone in place → compass arrow smoothly rotates toward the target store bearing, and remaining distance updates.
- [ ] **Target modes:** Switch between **Plus proche**, **Plus rentable**, and **Magasin spécifique** → target store, bearing, and distance update.
- [ ] **Battery / lifecycle:** Press Home (background the app) then return → sensors pause in background and resume cleanly without errors.

---

## 8. Passive Geofencing (`GeofenceSettingsScreen` & `GeofenceManager`)

- [ ] **Explanation & toggle:** Open **Paramètres de géorepérage** → read the French explanation card → toggle ON.
- [ ] **Permissions:** Grant foreground location, then **« Toujours autoriser »** (`ACCESS_BACKGROUND_LOCATION`) and notifications (`POST_NOTIFICATIONS` on Android 13+).
- [ ] **Persistence:** Leave the screen and reopen (or restart app) → toggle state remains ON.
- [ ] **Trigger notification:** Walk into a store's `notificationRadiusM` (or use a Mock Location app / Android Studio Extended Controls) → verify a local notification appears with the store name and `"X articles dans ta liste"` (no action required).
- [ ] **Debounce & visit count:** Stay inside or re-enter within 1 hour → no duplicate notification; verify `visit_count` incremented once in `StatsScreen`.
- [ ] **Disable:** Toggle OFF → geofence service stops.

---

## 9. Statistics (`StatsScreen`)

- [ ] **Most visited stores (`BarChart`):** After recording visits (via geofence or test data), verify the bar chart displays top visited stores.
- [ ] **Price evolution (`LineChart`):** Select a store and a product with 2+ price records → verify the line chart plots chronological price changes in `DT`.

---

## 10. Offline & Theme Check

- [ ] **Offline mode:** Enable Airplane Mode → verify Store List, CRUD, Aisles, Prices, Basket Comparator, Compass (GPS/magnetometer), and Stats all work normally.
- [ ] **Light & Dark theme:** Switch Android system theme between Light and Dark → verify all 10 Magasin screens remain readable with no hard-coded/broken contrast.
