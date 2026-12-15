/// Entité `products` — partagée avec les autres gestions de l'équipe.
class Product {
  const Product({
    this.id,
    required this.name,
    this.barcode,
    this.brand,
    this.category,
    this.quantity = 0,
    this.minStock = 0,
    this.unit = 'pcs',
    this.price = 0,
    this.imageUrl,
    this.description,
    this.createdAt,
    this.updatedAt,
  });

  final int? id;
  final String name;
  final String? barcode;
  final String? brand;
  final String? category;

  /// Quantité actuellement en stock.
  final int quantity;

  /// Seuil d'alerte : stock bas si `quantity <= minStock`.
  final int minStock;

  final String unit;
  final double price;
  final String? imageUrl;
  final String? description;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isLowStock => quantity <= minStock;

  Product copyWith({
    int? id,
    String? name,
    String? barcode,
    String? brand,
    String? category,
    int? quantity,
    int? minStock,
    String? unit,
    double? price,
    String? imageUrl,
    String? description,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Product(
      id: id ?? this.id,
      name: name ?? this.name,
      barcode: barcode ?? this.barcode,
      brand: brand ?? this.brand,
      category: category ?? this.category,
      quantity: quantity ?? this.quantity,
      minStock: minStock ?? this.minStock,
      unit: unit ?? this.unit,
      price: price ?? this.price,
      imageUrl: imageUrl ?? this.imageUrl,
      description: description ?? this.description,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'name': name,
      'barcode': barcode,
      'brand': brand,
      'category': category,
      'quantity': quantity,
      'min_stock': minStock,
      'unit': unit,
      'price': price,
      'image_url': imageUrl,
      'description': description,
      'created_at': (createdAt ?? DateTime.now()).toIso8601String(),
      'updated_at': (updatedAt ?? DateTime.now()).toIso8601String(),
    };
  }

  factory Product.fromMap(Map<String, Object?> map) {
    return Product(
      id: map['id'] as int?,
      name: map['name'] as String,
      barcode: map['barcode'] as String?,
      brand: map['brand'] as String?,
      category: map['category'] as String?,
      quantity: (map['quantity'] as int?) ?? 0,
      minStock: (map['min_stock'] as int?) ?? 0,
      unit: (map['unit'] as String?) ?? 'pcs',
      price: ((map['price'] as num?) ?? 0).toDouble(),
      imageUrl: map['image_url'] as String?,
      description: map['description'] as String?,
      createdAt: DateTime.tryParse((map['created_at'] as String?) ?? ''),
      updatedAt: DateTime.tryParse((map['updated_at'] as String?) ?? ''),
    );
  }

  @override
  String toString() => 'Product(id: $id, name: $name, qty: $quantity)';
}
