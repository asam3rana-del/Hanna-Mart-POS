import '../models/pack_check.dart';
import '../sync/sync_queue_helper.dart';
import 'app_database.dart';

/// "Baad mein dena" — customer ka wo maal jo bill par hai (paise / khata lag chuka, stock nikal chuka) lekin
/// us waqt diya nahi gaya. `sale_items.laterQty` (v44, line ki apni unit mein). De diya => kam / 0.
/// Badalne par poori sale dobara sync (doosre device par bhi wahi list).
class LaterItem {
  final int id; // sale_items.id
  final String invoice;
  final String barcode;
  final String product;
  final double qty;
  final double laterQty;
  final String unit;
  final int createdAt;
  final int? customerId;
  final String customerName;
  const LaterItem({
    required this.id,
    required this.invoice,
    required this.barcode,
    required this.product,
    required this.qty,
    required this.laterQty,
    required this.unit,
    required this.createdAt,
    required this.customerId,
    required this.customerName,
  });

  factory LaterItem.fromRow(Map<String, Object?> r) => LaterItem(
        id: (r['id'] as num).toInt(),
        invoice: r['invoice'] as String? ?? '',
        barcode: r['barcode'] as String? ?? '',
        product: r['product'] as String? ?? '',
        qty: (r['qty'] as num?)?.toDouble() ?? 0,
        laterQty: (r['laterQty'] as num?)?.toDouble() ?? 0,
        unit: r['unit'] as String? ?? '',
        createdAt: (r['createdAt'] as num?)?.toInt() ?? 0,
        customerId: (r['customerId'] as num?)?.toInt(),
        customerName: (r['customerName'] as String?) ?? '',
      );
}

/// PURE: customer-war guroh (naam ke hisaab se; walk-in aakhir mein), har guroh mein purani pehle.
List<(String, List<LaterItem>)> groupLaterByCustomer(List<LaterItem> items) {
  final map = <String, List<LaterItem>>{};
  for (final i in items) {
    map.putIfAbsent(i.customerName.trim(), () => []).add(i);
  }
  final keys = map.keys.toList()
    ..sort((a, b) {
      if (a.isEmpty != b.isEmpty) return a.isEmpty ? 1 : -1;
      return a.toLowerCase().compareTo(b.toLowerCase());
    });
  return [
    for (final k in keys) (k, map[k]!..sort((a, b) => a.createdAt.compareTo(b.createdAt))),
  ];
}

class LaterGoodsRepository {
  LaterGoodsRepository._();
  static final LaterGoodsRepository instance = LaterGoodsRepository._();

  static const _select = '''
    SELECT si.id, si.invoice, si.barcode, si.product, si.qty, si.laterQty, si.unit,
           s.createdAt, s.customerId, COALESCE(c.name, '') AS customerName
    FROM sale_items si
    JOIN sales s ON s.invoice = si.invoice
    LEFT JOIN customers c ON c.id = s.customerId
    WHERE si.laterQty > 0.0001 AND s.status != 'returned'
  ''';

  /// Sab baqi maal (ya ek customer ka).
  Future<List<LaterItem>> pending({int? customerId}) async {
    final db = await AppDatabase.instance.database;
    final rows = customerId == null
        ? await db.rawQuery('$_select ORDER BY s.createdAt ASC')
        : await db.rawQuery('$_select AND s.customerId = ? ORDER BY s.createdAt ASC', [customerId]);
    return rows.map(LaterItem.fromRow).toList();
  }

  /// Kitni lines baqi (Dashboard patti / khata tile).
  Future<int> pendingCount({int? customerId}) async => (await pending(customerId: customerId)).length;

  /// Bill ka gahak + waqt (Maal milao ke upar). Bill na mile => null.
  Future<({String customer, int createdAt})?> billInfo(String invoice) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
        "SELECT s.createdAt, COALESCE(c.name, '') AS name FROM sales s LEFT JOIN customers c ON c.id = s.customerId "
        'WHERE s.invoice = ? LIMIT 1',
        [invoice]);
    if (rows.isEmpty) return null;
    return (customer: rows.first['name'] as String? ?? '', createdAt: (rows.first['createdAt'] as num?)?.toInt() ?? 0);
  }

  /// Bill ke items ke products (scan ka code => andruni barcode; Search Tag wala company barcode bhi).
  Future<List<Map<String, Object?>>> productsFor(Iterable<String> barcodes) async {
    final codes = barcodes.toSet().toList();
    if (codes.isEmpty) return const [];
    final db = await AppDatabase.instance.database;
    return db.query('products', where: 'barcode IN (${List.filled(codes.length, '?').join(',')})', whereArgs: codes);
  }

  /// Ek bill ki lines (Maal milao screen).
  Future<List<PackLine>> billLines(String invoice) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('sale_items', where: 'invoice = ?', whereArgs: [invoice], orderBy: 'id ASC');
    return [
      for (final r in rows)
        PackLine(
          id: (r['id'] as num).toInt(),
          barcode: r['barcode'] as String? ?? '',
          name: r['product'] as String? ?? '',
          qty: (r['qty'] as num?)?.toDouble() ?? 0,
          unit: r['unit'] as String? ?? '',
          laterQty: (r['laterQty'] as num?)?.toDouble() ?? 0,
        ),
    ];
  }

  /// Line ka "baad mein dena" set karo (0 = sab de diya). Line ki qty se ziada nahi.
  Future<void> setLater(int itemId, double laterQty) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      final rows = await txn.query('sale_items', columns: ['invoice', 'qty'], where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (rows.isEmpty) return;
      final qty = (rows.first['qty'] as num?)?.toDouble() ?? 0;
      final invoice = rows.first['invoice'] as String? ?? '';
      await txn.update('sale_items', {'laterQty': clampLater(laterQty, qty)}, where: 'id = ?', whereArgs: [itemId]);
      if (invoice.isNotEmpty) await SyncQueueHelper.enqueueSale(txn, invoice);
    });
  }

  /// [qty] de diya => baqi mein se kam (minus nahi).
  Future<void> give(int itemId, double qty) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('sale_items', columns: ['laterQty'], where: 'id = ?', whereArgs: [itemId], limit: 1);
    if (rows.isEmpty) return;
    final left = ((rows.first['laterQty'] as num?)?.toDouble() ?? 0) - qty;
    await setLater(itemId, left < 0.0001 ? 0 : left);
  }
}
