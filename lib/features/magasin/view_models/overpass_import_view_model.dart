import 'package:flutter/foundation.dart';

import '../api/overpass_client.dart';
import '../models/overpass_candidate.dart';
import '../services/store_service.dart';

/// States for the Overpass import flow.
enum OverpassImportStatus {
  idle,
  fetching,
  candidatesReady,
  importing,
  done,
  error,
}

/// ViewModel for [OverpassImportScreen].
///
/// Flow:
///  1. [fetchCandidates] — calls OverpassClient, populates [candidates].
///  2. User toggles selection via [toggleSelection].
///  3. [importSelected] — saves chosen candidates via [StoreService].
class OverpassImportViewModel extends ChangeNotifier {
  OverpassImportViewModel({
    required StoreService storeService,
    required OverpassClient overpassClient,
    required int userId,
  }) : _storeService = storeService,
       _overpassClient = overpassClient,
       _userId = userId;

  final StoreService _storeService;
  final OverpassClient _overpassClient;
  final int _userId;

  OverpassImportStatus _status = OverpassImportStatus.idle;
  List<OverpassCandidate> _candidates = const [];
  final Set<String> _selectedOsmIds = {};
  String? _errorMessage;
  int _importedCount = 0;

  // ── Getters ───────────────────────────────────────────────────────────────

  OverpassImportStatus get status => _status;
  List<OverpassCandidate> get candidates => _candidates;
  String? get errorMessage => _errorMessage;
  int get importedCount => _importedCount;

  bool isSelected(String osmId) => _selectedOsmIds.contains(osmId);
  bool get hasSelection => _selectedOsmIds.isNotEmpty;
  int get selectedCount => _selectedOsmIds.length;

  // ── Actions ───────────────────────────────────────────────────────────────

  /// Fetch candidates from Overpass API near [lat],[lon] with [radiusMeters].
  Future<void> fetchCandidates({
    required double lat,
    required double lon,
    int radiusMeters = 2000,
  }) async {
    _status = OverpassImportStatus.fetching;
    _errorMessage = null;
    _candidates = const [];
    _selectedOsmIds.clear();
    notifyListeners();

    final result = await _overpassClient.fetchNearby(
      lat: lat,
      lon: lon,
      radiusMeters: radiusMeters,
    );

    switch (result) {
      case OverpassSuccess(:final candidates):
        _candidates = candidates;
        _status = OverpassImportStatus.candidatesReady;
      case OverpassFailure(:final message):
        _errorMessage = message;
        _status = OverpassImportStatus.error;
    }
    notifyListeners();
  }

  void toggleSelection(String osmId) {
    if (_selectedOsmIds.contains(osmId)) {
      _selectedOsmIds.remove(osmId);
    } else {
      _selectedOsmIds.add(osmId);
    }
    notifyListeners();
  }

  void selectAll() {
    _selectedOsmIds.addAll(_candidates.map((c) => c.osmId));
    notifyListeners();
  }

  void clearSelection() {
    _selectedOsmIds.clear();
    notifyListeners();
  }

  /// Import all selected candidates.  Duplicates (same osm_id) are skipped
  /// silently by [StoreService.importOverpassCandidates].
  Future<void> importSelected() async {
    if (_selectedOsmIds.isEmpty) return;

    final toImport = _candidates
        .where((c) => _selectedOsmIds.contains(c.osmId))
        .toList();

    _status = OverpassImportStatus.importing;
    _errorMessage = null;
    notifyListeners();

    try {
      final inserted = await _storeService.importOverpassCandidates(
        _userId,
        toImport,
      );
      _importedCount = inserted.length;
      _status = OverpassImportStatus.done;
    } catch (_) {
      _errorMessage =
          'Impossible d\'enregistrer les magasins. Veuillez réessayer.';
      _status = OverpassImportStatus.error;
    }
    notifyListeners();
  }

  void reset() {
    _status = OverpassImportStatus.idle;
    _candidates = const [];
    _selectedOsmIds.clear();
    _errorMessage = null;
    _importedCount = 0;
    notifyListeners();
  }
}
