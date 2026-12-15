import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/product.dart';
import 'product_repository.dart';

/// Erreur renvoyée par l'API PHP (statut non-2xx ou corps invalide).
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Repository branché sur l'API PHP/WAMP (`api/products.php`).
///
/// Même contrat que [HiveProductRepository] : les écrans ne savent
/// pas quelle source de données est utilisée.
class ApiProductRepository implements ProductRepository {
  ApiProductRepository({required this.baseUrl, http.Client? client})
      : _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  Uri _uri([Map<String, String>? params]) =>
      Uri.parse('$baseUrl/products.php').replace(queryParameters: params);

  Map<String, String> get _headers => const {'Accept': 'application/json'};

  Never _throwHttp(http.Response res) {
    String message = 'Erreur HTTP ${res.statusCode}';
    try {
      final body = jsonDecode(res.body);
      if (body is Map && body['error'] is String) {
        message = body['error'] as String;
      }
    } catch (_) {}
    throw ApiException(message, statusCode: res.statusCode);
  }

  Map<String, Object?> _decodeData(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) _throwHttp(res);
    final body = jsonDecode(res.body);
    if (body is! Map<String, Object?> || body['data'] == null) {
      throw const ApiException('Réponse API inattendue');
    }
    return body['data'] as Map<String, Object?>;
  }

  /// MySQL renvoie DECIMAL sous forme de chaîne ("3.200") dans le JSON.
  static num _asNum(Object? value) {
    if (value == null) return 0;
    if (value is num) return value;
    return num.tryParse(value.toString()) ?? 0;
  }

  Product _productFromJson(Map<String, Object?> json) {
    return Product.fromMap({
      ...json,
      'quantity': _asNum(json['quantity']).toInt(),
      'min_stock': _asNum(json['min_stock']).toInt(),
      'price': _asNum(json['price']).toDouble(),
      'created_at': json['created_at']?.toString(),
      'updated_at': json['updated_at']?.toString(),
    });
  }

  Map<String, Object?> _jsonFromProduct(Product p) {
    return {
      if (p.id != null) 'id': p.id,
      'name': p.name,
      'barcode': p.barcode,
      'brand': p.brand,
      'category': p.category,
      'quantity': p.quantity,
      'min_stock': p.minStock,
      'unit': p.unit,
      'price': p.price,
      'image_url': p.imageUrl,
      'description': p.description,
    };
  }

  @override
  Future<List<Product>> getAll({String? query, bool lowStockOnly = false}) async {
    final params = <String, String>{};
    if (query != null && query.trim().isNotEmpty) params['q'] = query.trim();
    if (lowStockOnly) params['low_stock'] = '1';

    final res = await _client.get(_uri(params.isEmpty ? null : params),
        headers: _headers);
    if (res.statusCode < 200 || res.statusCode >= 300) _throwHttp(res);

    final body = jsonDecode(res.body);
    if (body is! Map<String, Object?> || body['data'] is! List) {
      throw const ApiException('Réponse API inattendue (liste)');
    }
    return (body['data'] as List)
        .map((e) => _productFromJson(e as Map<String, Object?>))
        .toList();
  }

  @override
  Future<Product?> getById(int id) async {
    final res =
        await _client.get(_uri({'id': '$id'}), headers: _headers);
    if (res.statusCode == 404) return null;
    return _productFromJson(_decodeData(res));
  }

  @override
  Future<Product?> getByBarcode(String barcode) async {
    final res =
        await _client.get(_uri({'barcode': barcode}), headers: _headers);
    if (res.statusCode < 200 || res.statusCode >= 300) _throwHttp(res);
    final body = jsonDecode(res.body);
    if (body is! Map<String, Object?>) {
      throw const ApiException('Réponse API inattendue');
    }
    final data = body['data'];
    if (data == null) return null; // pas encore en stock
    return _productFromJson(data as Map<String, Object?>);
  }

  @override
  Future<Product> save(Product product) async {
    final json = _jsonFromProduct(product);

    if (product.id == null) {
      final res = await _client.post(
        _uri(),
        headers: {..._headers, 'Content-Type': 'application/json; charset=utf-8'},
        body: jsonEncode(json),
      );
      return _productFromJson(_decodeData(res));
    }

    final res = await _client.put(
      _uri({'id': '${product.id}'}),
      headers: {..._headers, 'Content-Type': 'application/json; charset=utf-8'},
      body: jsonEncode(json),
    );
    return _productFromJson(_decodeData(res));
  }

  @override
  Future<void> delete(int id) async {
    final res = await _client.delete(_uri({'id': '$id'}), headers: _headers);
    if (res.statusCode < 200 || res.statusCode >= 300) _throwHttp(res);
  }

  @override
  Future<Product?> adjustQuantity(int id, int delta) async {
    final product = await getById(id);
    if (product == null) return null;
    final newQty = (product.quantity + delta).clamp(0, 1 << 31);
    return save(product.copyWith(quantity: newQty));
  }

  @override
  Future<int> countLowStock() async {
    final items = await getAll(lowStockOnly: true);
    return items.length;
  }

  void dispose() => _client.close();
}
