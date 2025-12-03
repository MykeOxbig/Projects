import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tablet_ui/model/tablet_model.dart';
import 'dart:async';

class ProductDatabase {
  final _client = Supabase.instance.client;

  /// Realtime: updates when EITHER `product_listing` or `stock` changes.
  Stream<List<TabletProduct>> get streamTabletProducts {
    final controller = StreamController<List<TabletProduct>>();

    Future<void> pushLatest() async {
      try {
        // 1) get all listings with row/col
        final listings = await _client
            .from('product_listing')
            .select('product_id, listed, coil_row, coil_col');

        // 2) keep listed + index row/col
        final Map<int, Map<String, int>> rowColById = {};
        final listedIds = <int>[];
        for (final e in (listings as List)) {
          final bool isListed = (e['listed'] ?? false) == true;
          final int pid = (e['product_id'] is int)
              ? e['product_id'] as int
              : int.tryParse('${e['product_id']}') ?? 0;
          if (pid == 0) continue;
          if (isListed) {
            listedIds.add(pid);
            rowColById[pid] = {
              'row': (e['coil_row'] is int)
                  ? e['coil_row'] as int
                  : int.tryParse('${e['coil_row']}') ?? 0,
              'col': (e['coil_col'] is int)
                  ? e['coil_col'] as int
                  : int.tryParse('${e['coil_col']}') ?? 0,
            };
          }
        }

        if (listedIds.isEmpty) {
          controller.add(<TabletProduct>[]);
          return;
        }

        // 3) fetch products for those ids
        final products = await _client
            .from('product')
            .select()
            .filter('id', 'in', listedIds)
            .filter('archived_at', 'is', null);

        // 4) fetch stocks for those ids
        final stocks = await _client
            .from('stock')
            .select('product_id,current_stock')
            .filter('product_id', 'in', listedIds);

        // 5) index stocks
        final Map<int, int> stockById = {
          for (final s in (stocks as List))
            (s['product_id'] as int): (s['current_stock'] ?? 0) as int,
        };

        // 6) build result (inject row/col + listed)
        final result = <TabletProduct>[];
        for (final p in (products as List)) {
          final int pid = (p['id'] is int)
              ? p['id'] as int
              : int.tryParse('${p['id']}') ?? 0;
          p['current_stock'] = stockById[pid] ?? 0;
          p['listed'] = true;
          p['coil_row'] = rowColById[pid]?['row'];
          p['coil_col'] = rowColById[pid]?['col'];
          result.add(TabletProduct.fromMap(p));
        }

        // preserve listing order
        result.sort(
          (a, b) => listedIds.indexOf(a.id!) - listedIds.indexOf(b.id!),
        );

        controller.add(result);
      } catch (e) {
        controller.addError(e);
      }
    }

    // initial load
    unawaited(pushLatest());

    // subscribe to BOTH tables via a realtime channel
    final ch = _client.channel('listed-and-stock');

    ch.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'product_listing',
      callback: (_) => pushLatest(),
    );
    ch.onPostgresChanges(
      event: PostgresChangeEvent.update,
      schema: 'public',
      table: 'product_listing',
      callback: (_) => pushLatest(),
    );
    ch.onPostgresChanges(
      event: PostgresChangeEvent.delete,
      schema: 'public',
      table: 'product_listing',
      callback: (_) => pushLatest(),
    );

    ch.onPostgresChanges(
      event: PostgresChangeEvent.update,
      schema: 'public',
      table: 'stock',
      callback: (_) => pushLatest(),
    );
    ch.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'stock',
      callback: (_) => pushLatest(),
    );
    ch.onPostgresChanges(
      event: PostgresChangeEvent.delete,
      schema: 'public',
      table: 'stock',
      callback: (_) => pushLatest(),
    );

    ch.subscribe((status, err) {
      if (status == RealtimeSubscribeStatus.subscribed) {
        unawaited(pushLatest());
      }
    });

    controller.onCancel = () async {
      try {
        await _client.removeChannel(ch);
      } catch (_) {}
    };

    return controller.stream;
  }

  Future<List<TabletProduct>> fetchTopPurchasedProducts({int limit = 3}) async {
    // 1) Aggregate sales
    final salesRows = await _client.from('sales').select('product_id, qty');
    // ignore: unnecessary_type_check
    if (salesRows is! List || salesRows.isEmpty) return <TabletProduct>[];

    final Map<int, int> totalsByProduct = {};
    for (final row in salesRows) {
      final pidRaw = row['product_id'];
      final qtyRaw = row['qty'];
      final int pid = (pidRaw is int) ? pidRaw : int.tryParse('$pidRaw') ?? 0;
      if (pid == 0) continue;
      final int qty = (qtyRaw is int) ? qtyRaw : int.tryParse('$qtyRaw') ?? 0;
      totalsByProduct.update(pid, (v) => v + qty, ifAbsent: () => qty);
    }
    if (totalsByProduct.isEmpty) return <TabletProduct>[];

    // 2) Top N (take a few extra in case some get filtered out)
    final topIds = totalsByProduct.keys.toList()
      ..sort(
        (a, b) => (totalsByProduct[b] ?? 0).compareTo(totalsByProduct[a] ?? 0),
      );
    final picked = topIds.take(limit * 2).toList();
    if (picked.isEmpty) return <TabletProduct>[];

    // 3) Keep only IDs that are listed and fetch row/col
    final listings = await _client
        .from('product_listing')
        .select('product_id, coil_row, coil_col')
        .eq('listed', true);

    final Map<int, Map<String, int>> rowColById = {};
    for (final e in (listings as List)) {
      final int pid = (e['product_id'] is int)
          ? e['product_id'] as int
          : int.tryParse('${e['product_id']}') ?? 0;
      if (pid == 0) continue;
      rowColById[pid] = {
        'row': (e['coil_row'] is int)
            ? e['coil_row'] as int
            : int.tryParse('${e['coil_row']}') ?? 0,
        'col': (e['coil_col'] is int)
            ? e['coil_col'] as int
            : int.tryParse('${e['coil_col']}') ?? 0,
      };
    }
    final listedIds = rowColById.keys.toList();
    final availableIds = picked.where(listedIds.contains).toList();
    if (availableIds.isEmpty) return <TabletProduct>[];

    // 4) Fetch products for those ids (old-SDK 'in' syntax)
    var qb = _client
        .from('product')
        .select(
          'id, product_name, product_description, brand_id, category_id, '
          'preferred_price, original_price, image_url, archived_at',
        )
        .filter('id', 'in', '(${availableIds.join(',')})');

    qb = qb.filter('archived_at', 'is', null);

    final prows = await qb;
    // ignore: unnecessary_type_check
    if (prows is! List || prows.isEmpty) return <TabletProduct>[];

    // 5) Fetch stock for those ids
    final srows = await _client
        .from('stock')
        .select('product_id,current_stock')
        .filter('product_id', 'in', '(${availableIds.join(',')})');

    final Map<int, int> stockById = {
      for (final s in (srows as List))
        (s['product_id'] as int): (s['current_stock'] ?? 0) as int,
    };

    // 6) Index product rows
    final Map<int, Map<String, dynamic>> byId = {
      for (final p in prows)
        (p['id'] is int ? p['id'] as int : int.tryParse('${p['id']}') ?? 0): p,
    };

    // 7) Preserve order + inject row/col + stock
    final results = <TabletProduct>[];
    for (final id in availableIds) {
      final p = byId[id];
      if (p == null) continue;

      final price = (p['preferred_price'] ?? p['original_price'] ?? '0')
          .toString();

      results.add(
        TabletProduct(
          id: id,
          productName: p['product_name']?.toString() ?? '',
          description: p['product_description']?.toString() ?? '',
          brandId: (p['brand_id'] is int) ? p['brand_id'] as int : 0,
          categoryId: (p['category_id'] is int) ? p['category_id'] as int : 0,
          price: price,
          imageUrl: p['image_url']?.toString(),
          currentStock: stockById[id] ?? 0,
          listed: true,
          coilRow: rowColById[id]?['row'], // NEW
          coilCol: rowColById[id]?['col'], // NEW
        ),
      );
    }

    return results.take(limit).toList();
  }
}
