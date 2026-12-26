import 'package:flutter/foundation.dart';

import '../l10n/magasin_strings.dart';
import '../models/store_aisle.dart';
import '../services/store_service.dart';

/// ViewModel for [AisleEditorScreen].
class AisleEditorViewModel extends ChangeNotifier {
  AisleEditorViewModel({required this._storeService, required this.storeId});

  final StoreService _storeService;
  final int storeId;

  List<StoreAisle> _aisles = const [];
  bool _isLoading = false;
  String? _errorMessage;

  List<StoreAisle> get aisles => _aisles;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  Future<void> loadAisles() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      _aisles = await _storeService.getAisleOrder(storeId);
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> addAisle(String name) async {
    try {
      await _storeService.addAisle(storeId, name);
      await loadAisles();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<bool> renameAisle(StoreAisle aisle, String newName) async {
    try {
      await _storeService.renameAisle(aisle, newName);
      await loadAisles();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteAisle(int aisleId) async {
    try {
      await _storeService.deleteAisle(aisleId);
      await loadAisles();
      return true;
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      notifyListeners();
      return false;
    }
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= _aisles.length) return;
    final updated = List<StoreAisle>.from(_aisles);
    final moved = updated.removeAt(oldIndex);
    updated.insert(newIndex.clamp(0, updated.length), moved);
    _aisles = updated;
    notifyListeners();

    final ids = updated.map((a) => a.id).whereType<int>().toList();
    try {
      await _storeService.reorderAisles(storeId, ids);
      _aisles = await _storeService.getAisleOrder(storeId);
    } catch (_) {
      _errorMessage = MagasinStrings.genericError;
      await loadAisles();
    } finally {
      notifyListeners();
    }
  }
}
