import '../models/overpass_candidate.dart';
import '../models/store.dart';

/// Parses raw Overpass API JSON into a list of [OverpassCandidate].
///
/// Supported Overpass tags → [StoreType] mapping:
///   shop=supermarket  → supermarket
///   shop=convenience  → grocery
///   shop=greengrocer  → grocery
///   amenity=marketplace → market
///
/// Both node and way elements are accepted. Ways must have a `center` object
/// with `lat`/`lon`; ways without a center are silently skipped.
/// Elements without a `name` tag are silently skipped.
/// Unrecognised tag combinations are silently skipped.
class OverpassParser {
  const OverpassParser();

  /// Parse [json] (already decoded as a [Map]) and return valid candidates.
  List<OverpassCandidate> parse(Map<String, dynamic> json) {
    final rawElements = json['elements'];
    if (rawElements is! List) return const [];

    final results = <OverpassCandidate>[];
    for (final element in rawElements) {
      if (element is! Map<String, dynamic>) continue;
      final candidate = _parseElement(element);
      if (candidate != null) results.add(candidate);
    }
    return results;
  }

  OverpassCandidate? _parseElement(Map<String, dynamic> element) {
    final id = element['id'];
    if (id == null) return null;
    final osmId = id.toString();

    final tags = element['tags'];
    if (tags is! Map<String, dynamic>) return null;

    // Name is mandatory
    final name = tags['name'] as String?;
    if (name == null || name.trim().isEmpty) return null;

    // Resolve type
    final type = _resolveType(tags);
    if (type == null) return null;

    // Coordinates: node vs way (way uses center object)
    final double? lat;
    final double? lon;
    final elementType = element['type'] as String?;
    if (elementType == 'node') {
      lat = _toDouble(element['lat']);
      lon = _toDouble(element['lon']);
    } else if (elementType == 'way' || elementType == 'relation') {
      final center = element['center'];
      if (center is! Map<String, dynamic>) return null;
      lat = _toDouble(center['lat']);
      lon = _toDouble(center['lon']);
    } else {
      return null;
    }

    if (lat == null || lon == null) return null;

    // Optional fields
    final address =
        tags['addr:full'] as String? ?? tags['addr:street'] as String?;
    final openingHours = tags['opening_hours'] as String?;

    return OverpassCandidate(
      osmId: osmId,
      name: name.trim(),
      type: type,
      latitude: lat,
      longitude: lon,
      address: address,
      openingHours: openingHours,
    );
  }

  StoreType? _resolveType(Map<String, dynamic> tags) {
    final shop = tags['shop'] as String?;
    final amenity = tags['amenity'] as String?;

    if (shop == 'supermarket') return StoreType.supermarket;
    if (shop == 'convenience' || shop == 'greengrocer')
      return StoreType.grocery;
    if (amenity == 'marketplace') return StoreType.market;
    return null;
  }

  double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is double) return value;
    if (value is int) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }
}
