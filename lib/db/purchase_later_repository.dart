import '../models/pack_check.dart';
import '../sync/sync_queue_helper.dart';
import 'app_database.dart';

/// "Baad mein aayega" — supplier ke bill par hai (raqam / khata lag chuka, stock mein jud chuka) lekin us waqt
/// maal mila nahi. `purchase_items.laterQty` (v45, line ki apni unit mein). Mil gaya => kam / 0.
/// Sirf YAAD DIHANI: bill ki raqam, supplier ka balance aur stock pehle jaise (sale ke v44 "baad mein dena" jaisa).
/// Badalne par poori purchase dobara sync (doosre device par bhi wahi list).
class PurchaseLaterItem {
  final int id; // purchase_items.id
  final String billNo;
  final String barcode;
  final String product;
  final double qty;
  final double laterQty;
  final String unit;
  final int createdAt;
  final int? supplierId;
  final String supplierName;
  final String supplierInvoiceNo;
  const PurchaseLaterItem({
    required this.id,
    required this.billNo,
    required this.barcode,
    required this.product,
    required this.qty,
    required this.laterQty,
    required this.unit,
    required this.createdAt,
    required this.supplierId,
    required this.supplierName,
    this.supplierInvoiceNo = '',
  });

  factory PurchaseLaterItem.fromRow(Map<String, Object?> r) => PurchaseLaterItem(
        id: (r['id'] as num).toInt(),
        billNo: r['billNo'] as String? ?? '',
        barcode: r['barcode'] as String? ?? '',
        product: r['product'] as String? ?? '',
        qty: (r['qty'] as num?)?.toDouble() ?? 0,
        laterQty: (r['laterQty'] as num?)?.toDouble() ?? 0,
        unit: r['unit'] as String? ?? '',
        createdAt: (r['createdAt'] as num?)?.toInt() ?? 0,
        supplierId: (r['supplierId'] as num?)?.toInt(),
        supplierName: (r['supplierName'] as String?) ?? '',
        supplierInvoiceNo: (r['supplierInvoiceNo'] as String?) ?? '',
      );
}

/// PURE: supplier-war guroh (naam ke hisaab se; bina naam aakhir mein), har guroh mein purani pehle.
List<(String, List<PurchaseLaterItem>)> groupPurchaseLaterBySupplier(List<PurchaseLaterItem> items) {
  final map = <String, List<PurchaseLaterItem>>{};
  for (final i in items) {
    map.putIfAbsent(i.supplierName.trim(), () => []).add(i);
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

class PurchaseLaterRepository {
  PurchaseLaterRepository._();
  static final PurchaseLaterRepository instance = PurchaseLaterRepository._();

  // Naam: line ka apna snapshot, warna product ka, warna barcode.
  static const _select = '''
    SELECT pi.id, pi.billNo, pi.barcode,
           COALESCE(NULLIF(pi.itemName, ''), pr.name, pi.barcode) AS product,
           pi.qty, pi.laterQty, pi.unit,
           p.createdAt, p.supplierId, COALESCE(p.supplierInvoiceNo, '') AS supplierInvoiceNo,
           COALESCE(s.name, '') AS supplierName
    FROM purchase_items pi
    JOIN purchases p ON p.billNo = pi.billNo
    LEFT JOIN suppliers s ON s.id = p.supplierId
    LEFT JOIN products pr ON pr.barcode = pi.barcode
    WHERE pi.laterQty > 0.0001 AND p.status != 'returned'
  ''';

  /// Sab baqi maal (ya ek supplier ka).
  Future<List<PurchaseLaterItem>> pending({int? supplierId}) async {
    final db = await AppDatabase.instance.database;
    final rows = supplierId == null
        ? await db.rawQuery('$_select ORDER BY p.createdAt ASC')
        : await db.rawQuery('$_select AND p.supplierId = ? ORDER BY p.createdAt ASC', [supplierId]);
    return rows.map(PurchaseLaterItem.fromRow).toList();
  }

  /// Kitni lines baqi (Dashboard / supplier khata).
  Future<int> pendingCount({int? supplierId}) async => (await pending(supplierId: supplierId)).length;

  /// Bill ka supplier + waqt (mark screen ke upar). Bill na mile => null.
  Future<({String supplier, int createdAt, String invoiceNo})?> billInfo(String billNo) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
        "SELECT p.createdAt, COALESCE(p.supplierInvoiceNo, '') AS inv, COALESCE(s.name, '') AS name "
        'FROM purchases p LEFT JOIN suppliers s ON s.id = p.supplierId WHERE p.billNo = ? LIMIT 1',
        [billNo]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return (
      supplier: r['name'] as String? ?? '',
      createdAt: (r['createdAt'] as num?)?.toInt() ?? 0,
      invoiceNo: r['inv'] as String? ?? '',
    );
  }

  /// Ek bill ki lines (mark screen).
  Future<List<PackLine>> billLines(String billNo) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
        "SELECT pi.id, pi.barcode, COALESCE(NULLIF(pi.itemName, ''), pr.name, pi.barcode) AS name, pi.qty, pi.unit, "
        'pi.laterQty FROM purchase_items pi LEFT JOIN products pr ON pr.barcode = pi.barcode '
        'WHERE pi.billNo = ? ORDER BY pi.id ASC',
        [billNo]);
    return [
      for (final r in rows)
        PackLine(
          id: (r['id'] as num).toInt(),
          barcode: r['barcode'] as String? ?? '',
          name: r['name'] as String? ?? '',
          qty: (r['qty'] as num?)?.toDouble() ?? 0,
          unit: r['unit'] as String? ?? '',
          laterQty: (r['laterQty'] as num?)?.toDouble() ?? 0,
        ),
    ];
  }

  /// Line ka "baad mein aayega" set karo (0 = sab mil gaya). Line ki qty se ziada nahi.
  Future<void> setLater(int itemId, double laterQty) async {
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      final rows =
          await txn.query('purchase_items', columns: ['billNo', 'qty'], where: 'id = ?', whereArgs: [itemId], limit: 1);
      if (rows.isEmpty) return;
      final qty = (rows.first['qty'] as num?)?.toDouble() ?? 0;
      final billNo = rows.first['billNo'] as String? ?? '';
      await txn.update('purchase_items', {'laterQty': clampLater(laterQty, qty)}, where: 'id = ?', whereArgs: [itemId]);
      if (billNo.isNotEmpty) await SyncQueueHelper.enqueuePurchase(txn, billNo);
    });
  }

  /// [qty] mil gaya => baqi mein se kam (minus nahi).
  Future<void> receive(int itemId, double qty) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('purchase_items', columns: ['laterQty'], where: 'id = ?', whereArgs: [itemId], limit: 1);
    if (rows.isEmpty) return;
    final left = ((rows.first['laterQty'] as num?)?.toDouble() ?? 0) - qty;
    await setLater(itemId, left < 0.0001 ? 0 : left);
  }
}
