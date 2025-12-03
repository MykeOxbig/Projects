class TabletProduct {
  int? id;
  String productName;
  String description;
  int brandId;
  int categoryId;
  String price;
  String? imageUrl;
  int? currentStock;
  bool listed;

  // NEW: coil position from product_listing
  final int? coilRow;
  final int? coilCol;

  DateTime? archivedAt;
  String? archivedBy;

  TabletProduct({
    this.id,
    required this.productName,
    required this.description,
    required this.brandId,
    required this.categoryId,
    required this.price,
    this.imageUrl,
    this.currentStock,
    this.archivedAt,
    this.archivedBy,
    this.listed = false,
    this.coilRow, // NEW
    this.coilCol, // NEW
  });

  bool get isArchived => archivedAt != null;

  factory TabletProduct.fromMap(Map<String, dynamic> map) {
    int toInt(dynamic v) {
      if (v == null) return 0;
      if (v is int) return v;
      return int.tryParse(v.toString()) ?? 0;
    }

    final dynamic rawPrice =
        map['preferred_price'] ?? map['price'] ?? map['original_price'] ?? '0';

    final int? parsedStock = map['current_stock'] is int
        ? map['current_stock'] as int
        : ((map['stock'] != null && (map['stock'] as List).isNotEmpty)
              ? (map['stock'][0]['current_stock'] as int?)
              : null);

    // Pull row/col whether flattened or nested under product_listing
    int? getInt(dynamic v) =>
        (v is int) ? v : int.tryParse(v?.toString() ?? '');

    final int? row = (map.containsKey('coil_row'))
        ? getInt(map['coil_row'])
        : (map['product_listing'] is Map
              ? getInt((map['product_listing'] as Map)['coil_row'])
              : null);

    final int? col = (map.containsKey('coil_col'))
        ? getInt(map['coil_col'])
        : (map['product_listing'] is Map
              ? getInt((map['product_listing'] as Map)['coil_col'])
              : null);

    return TabletProduct(
      id: (map['id'] is int) ? map['id'] as int : int.tryParse('${map['id']}'),
      productName: map['product_name']?.toString() ?? '',
      description: map['product_description']?.toString() ?? '',
      brandId: toInt(map['brand_id']),
      categoryId: toInt(map['category_id']),
      price: rawPrice?.toString() ?? '0',
      imageUrl: map['image_url']?.toString(),
      currentStock: parsedStock,
      listed:
          (map['listed'] == true) ||
          ((map['product_listing'] is Map) &&
              (map['product_listing']['listed'] == true)),
      coilRow: row, // NEW
      coilCol: col, // NEW
      archivedAt: map['archived_at'] == null
          ? null
          : DateTime.tryParse(map['archived_at'].toString()),
      archivedBy: map['archived_by']?.toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'product_name': productName,
      'product_description': description,
      'brand_id': brandId,
      'category_id': categoryId,
      'preferred_price': price,
      'image_url': imageUrl,
      // coil_row/coil_col live in product_listing so we don’t write them here
    };
  }
}
