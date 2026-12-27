import '../models/store.dart';

/// Centralized French UI strings for Gestion 4 « Magasins ».
///
/// Kept in a single file to simplify future l10n integration.
class MagasinStrings {
  MagasinStrings._();

  // General
  static const String appTitle = 'Magasins';
  static const String cancel = 'Annuler';
  static const String save = 'Enregistrer';
  static const String add = 'Ajouter';
  static const String edit = 'Modifier';
  static const String delete = 'Supprimer';
  static const String retry = 'Réessayer';
  static const String close = 'Fermer';
  static const String confirm = 'Confirmer';
  static const String searchHint = 'Rechercher un magasin…';
  static const String allTypes = 'Tous';
  static const String currencySuffix = 'DT';
  static const String genericError =
      'Une erreur est survenue. Veuillez réessayer.';

  // Store types
  static String storeTypeLabel(StoreType type) {
    switch (type) {
      case StoreType.supermarket:
        return 'Supermarché';
      case StoreType.grocery:
        return 'Épicerie';
      case StoreType.market:
        return 'Marché';
    }
  }

  // Store list screen
  static const String storesEmptyTitle = 'Aucun magasin enregistré';
  static const String storesEmptySubtitle =
      'Ajoutez votre premier magasin manuellement ou depuis la carte.';
  static const String addStoreTooltip = 'Ajouter un magasin';
  static const String openMapTooltip = 'Voir la carte';
  static const String deleteStoreTitle = 'Supprimer le magasin';
  static String deleteStoreConfirm(String name) =>
      'Voulez-vous vraiment supprimer « $name » ? '
      'Ses rayons et relevés de prix seront également supprimés.';
  static const String storeDeleted = 'Magasin supprimé.';
  static const String favoriteAdded = 'Ajouté aux favoris.';
  static const String favoriteRemoved = 'Retiré des favoris.';

  // Store form dialog
  static const String newStoreTitle = 'Nouveau magasin';
  static const String editStoreTitle = 'Modifier le magasin';
  static const String nameLabel = 'Nom du magasin *';
  static const String nameRequired = 'Le nom est obligatoire.';
  static const String typeLabel = 'Type de magasin';
  static const String latitudeLabel = 'Latitude *';
  static const String longitudeLabel = 'Longitude *';
  static const String invalidCoordinate = 'Coordonnée invalide.';
  static const String addressLabel = 'Adresse';
  static const String openingHoursLabel = 'Horaires d’ouverture';
  static const String radiusLabel = 'Rayon de notification (m) *';
  static const String invalidRadius = 'Le rayon doit être supérieur à 0.';
  static const String favoriteLabel = 'Magasin favori';

  // Store map screen
  static const String mapTitle = 'Carte des magasins';
  static const String mapLongPressHint =
      'Appui long sur la carte pour ajouter un magasin';
  static const String mapOpenDetails = 'Voir la fiche';

  // Store detail screen
  static const String storeNotFound = 'Magasin introuvable.';
  static const String infoSectionTitle = 'Informations';
  static const String coordinatesLabel = 'Coordonnées';
  static const String sourceLabel = 'Source';
  static const String sourceManual = 'Saisie manuelle';
  static const String sourceOsm = 'OpenStreetMap';
  static const String aislesCardTitle = 'Rayons du magasin';
  static String aislesCountLabel(int count) =>
      count == 0 ? 'Aucun rayon configuré' : '$count rayon(s) ordonné(s)';
  static const String pricesCardTitle = 'Relevés de prix';
  static String pricesCountLabel(int count) =>
      count == 0 ? 'Aucun prix relevé' : '$count relevé(s) enregistré(s)';
  static String radiusValue(int meters) => '$meters m';

  // Aisle editor screen
  static const String aislesTitle = 'Rayons & ordre de passage';
  static const String aislesEmptyTitle = 'Aucun rayon';
  static const String aislesEmptySubtitle =
      'Ajoutez les rayons dans l’ordre de votre parcours en magasin.';
  static const String addAisleTitle = 'Nouveau rayon';
  static const String renameAisleTitle = 'Renommer le rayon';
  static const String aisleNameLabel = 'Nom du rayon';
  static const String aisleNameRequired = 'Le nom du rayon est obligatoire.';
  static const String deleteAisleTitle = 'Supprimer le rayon';
  static String deleteAisleConfirm(String name) =>
      'Supprimer le rayon « $name » ?';
  static const String aisleReorderHint =
      'Maintenez et glissez pour réordonner les rayons.';

  // Price records screen
  static const String pricesTitle = 'Relevés de prix';
  static const String pricesEmptyTitle = 'Aucun relevé de prix';
  static const String pricesEmptySubtitle =
      'Enregistrez des prix pour comparer les magasins sur votre panier.';
  static const String addPriceTitle = 'Nouveau relevé de prix';
  static const String editPriceTitle = 'Modifier le relevé';
  static const String productLabel = 'Produit *';
  static const String productSearchHint = 'Rechercher un produit…';
  static const String productRequired = 'Veuillez sélectionner un produit.';
  static const String priceLabel = 'Prix (DT) *';
  static const String invalidPrice = 'Entrez un prix valide (≥ 0).';
  static const String deletePriceTitle = 'Supprimer le relevé';
  static String deletePriceConfirm(String productName) =>
      'Supprimer ce relevé de prix pour « $productName » ?';
  static String recordedAtLabel(String date) => 'Relevé le $date';

  static String formatPrice(double price) =>
      '${price.toStringAsFixed(3)} $currencySuffix';

  // Overpass import screen
  static const String overpassImportTitle = 'Importer depuis OpenStreetMap';
  static const String overpassFetching = 'Recherche de magasins à proximité…';
  static const String overpassNoCandidates = 'Aucun magasin trouvé à proximité';
  static const String overpassNoCandidatesHint =
      'Essayez d\'augmenter le rayon de recherche ou revenez plus tard.';
  static const String overpassSelectAll = 'Tout sélectionner';
  static const String overpassDeselectAll = 'Tout désélectionner';
  static String overpassCandidatesFound(int count) =>
      '$count magasin(s) trouvé(s) — sélectionnez ceux à importer :';
  static String overpassImportButton(int count) => 'Importer $count magasin(s)';
  static String overpassImportDone(int count) => count == 0
      ? 'Aucun nouveau magasin importé (déjà présents).'
      : '$count magasin(s) importé(s) avec succès !';
  static const String importFromOsm = 'Importer depuis OpenStreetMap';

  // ── Geofencing settings ──────────────────────────────────────────────────

  static const String geofenceSettingsTitle = 'Notifications de proximité';
  static const String geofenceSettingsTooltip = 'Notifications magasins';

  static const String geofenceCardTitle = 'Alerte de proximité';
  static const String geofenceExplanation =
      'Activez cette option pour recevoir une notification silencieuse '
      'lorsque vous passez à proximité d\'un magasin enregistré. '
      'La notification indique le nombre d\'articles restants dans votre liste. '
      'La localisation est utilisée en arrière-plan uniquement pour détecter '
      'votre présence près d\'un magasin ; aucune donnée n\'est transmise.';

  static const String geofenceToggleLabel = 'Alertes de proximité';
  static const String geofenceToggleOn =
      'Activées — vous serez notifié à l\'approche d\'un magasin.';
  static const String geofenceToggleOnBlocked =
      'Activées, mais Android bloque les notifications de l\'application.';
  static const String geofenceToggleOff = 'Désactivées.';

  static const String geofencePermStatusLabel = 'Autorisation de localisation';
  static const String geofencePermGranted = 'Accordée (arrière-plan activé)';
  static const String geofencePermForegroundOnly =
      'Accordée au premier plan uniquement — les notifications peuvent manquer si l\'app est fermée.';
  static const String geofencePermDenied =
      'Refusée — activez la localisation pour continuer.';
  static const String geofencePermPermanentlyDenied =
      'Refusée définitivement — ouvrez les paramètres de l\'application.';
  static const String geofencePermUnknown = 'Non demandée';

  static const String geofenceNotifStatusLabel =
      'Autorisation de notification';
  static const String geofenceNotifGranted = 'Accordée';
  static const String geofenceNotifDenied =
      'Refusée — aucune alerte ne peut s\'afficher.';
  static const String geofenceNotifAllow = 'Autoriser';

  static const String geofenceOpenSettings = 'Ouvrir les paramètres';
  static const String geofenceLocationServiceOff =
      'Le service de localisation est désactivé. Activez-le dans les paramètres de l\'appareil.';
  static const String geofenceGenericError =
      'Impossible de démarrer la détection de proximité. Vérifiez vos autorisations.';
  static const String geofenceForegroundOnlyWarning =
      'Localisation en arrière-plan non accordée. '
      'Les notifications peuvent ne pas s\'afficher si l\'application est fermée. '
      'Pour de meilleures alertes, accordez « Toujours autoriser » dans les paramètres.';

  /// Notification body: "N article(s) dans ta liste"
  static String geofenceNotificationBody(int count) =>
      '$count article${count > 1 ? 's' : ''} dans ta liste';

  // ── Compass screen ───────────────────────────────────────────────────────

  static const String compassTitle = 'Boussole magasin';
  static const String compassTooltip = 'Boussole';
  static const String compassPointHere = 'Boussole vers ce magasin';

  static const String compassTargetNearest = 'Plus proche';
  static const String compassTargetMostProfitable = 'Plus rentable';
  static const String compassTargetSpecific = 'Magasin choisi';
  static const String compassSelectStoreLabel = 'Magasin cible';

  static const String compassMostProfitableFallbackNote =
      'Comparateur de panier non encore actif — magasin favori sélectionné.';
  static const String compassNoStores =
      'Aucun magasin enregistré. Ajoutez un magasin pour utiliser la boussole.';
  static const String compassWaitingGps = 'Acquisition de votre position GPS…';
  static const String compassCalibrationHint =
      'Signal magnétique instable : déplacez le téléphone en forme de 8 pour calibrer la boussole.';
  static const String compassNoMagnetometer =
      'Capteur magnétomètre indisponible sur cet appareil.';
  static const String compassPermissionExplanation =
      'La boussole utilise votre position GPS et le magnétomètre uniquement '
      'lorsque cet écran est affiché pour orienter la flèche vers le magasin.';
  static const String compassGrantPermission = 'Autoriser la localisation';
  static String compassBearingLabel(double bearingDeg) =>
      'Cap : ${bearingDeg.round()}°';

  // ── Basket comparator screen (P8) ─────────────────────────────────────────

  static const String comparatorTitle = 'Comparateur de panier';
  static const String comparatorTooltip = 'Comparer les magasins';
  static const String comparatorNoStores =
      'Aucun magasin enregistré. Ajoutez un magasin pour comparer votre panier.';
  static const String comparatorEmptyBasket =
      'Votre liste de courses est vide — classement basé sur la distance.';
  static const String comparatorNoGpsNote =
      'Position GPS indisponible — coût de trajet fixé à 0,000 DT.';
  static const String comparatorWinnerBadge = 'Meilleur choix';
  static const String comparatorNavigateWinner = 'Boussole vers le gagnant';
  static const String comparatorItemsCostLabel = 'Articles';
  static const String comparatorTravelCostLabel = 'Trajet';
  static const String comparatorTotalLabel = 'Total';
  static String comparatorTravelCoeffLabel(double dtPerKm) =>
      'Coût trajet : ${dtPerKm.toStringAsFixed(3)} DT/km';
  static String comparatorEstimatedBadge(int count) =>
      '~$count prix estimé${count > 1 ? 's' : ''}';
  static String comparatorStaleBadge(int count) => '$count prix > 90 j';
  static String comparatorMissingBadge(int count) =>
      '$count non chiffré${count > 1 ? 's' : ''}';
  static const String comparatorUnpricedTag = 'Non chiffré (exclu du total)';
  static const String comparatorEstimatedTag =
      'Estimé (moyenne autres magasins)';
  static const String comparatorStaleTag = 'Relevé > 90 jours';
  static String comparatorBasketCount(int count) =>
      '$count article${count > 1 ? 's' : ''} dans le panier';

  // ── Sort & Search (P10) ───────────────────────────────────────────────────

  static const String sortTooltip = 'Trier';
  static const String sortByName = 'Nom (A–Z)';
  static const String sortByDistance = 'Distance';
  static const String sortByAverageBasket = 'Panier moyen';
  static const String sortDistanceUnavailable =
      'Position GPS indisponible — distance inconnue.';

  static String distanceBadge(double meters) => meters < 1000
      ? '${meters.round()} m'
      : '${(meters / 1000).toStringAsFixed(1)} km';

  static String basketEstimateBadge(double dt) =>
      'Panier : ${dt.toStringAsFixed(3)} DT';

  // ── Statistics screen (P10) ───────────────────────────────────────────────

  static const String statsTitle = 'Statistiques';
  static const String statsTooltip = 'Statistiques';
  static const String statsMostVisitedTitle = 'Magasins les plus visités';
  static const String statsMostVisitedEmpty =
      'Aucune visite enregistrée. Activez les alertes de proximité pour compter vos visites.';
  static const String statsPriceEvolutionTitle =
      'Évolution du prix d\'un produit';
  static const String statsSelectProductLabel = 'Produit';
  static const String statsNoProducts = 'Aucun produit disponible.';
  static const String statsPriceEvolutionEmpty =
      'Aucun relevé de prix pour ce produit.';

  static String statsVisitCountLabel(int count) =>
      '$count visite${count > 1 ? 's' : ''}';
}
