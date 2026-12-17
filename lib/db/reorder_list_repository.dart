import '../models/product.dart';
import 'app_database.dart';
import 'stock_report_repository.dart' show isLowStock;

/// KAM STOCK => SUPPLIER KO ORDER: low stock items ko us supplier ke hisaab se baanto jis se AAKHRI dafa liya,
/// aur har supplier ke liye WhatsApp ka order message. Supplier na mile => "Supplier maloom nahi" group.
class ReorderLine {
  const ReorderLine(this.product, this.suggestedQty);
  final Product product;

  /// Smallest unit mein: reorder level ka dugna minus maujooda (kam az kam 1). Sirf mashwara — message mein
  /// dukaandar khud badal sakta hai.
  final double suggestedQty;
}

class ReorderGroup {
  const ReorderGroup({required this.supplierId, required this.supplierName, required this.phone, required this.lines});
  final int? supplierId;
  final String supplierName;
  final String phone;
  final List<ReorderLine> lines;
}

/// PURE — test/reorder_list_test.dart.
double suggestedReorderQty(Product p) {
  final target = p.reorderLevel > 0 ? p.reorderLevel * 2 : 1.0;
  final need = target - (p.stock < 0 ? 0 : p.stock);
  final q = need < 1 ? 1.0 : need;
  return p.isFractionalUnit() ? double.parse(q.toStringAsFixed(2)) : q.ceilToDouble();
}

/// [lastSupplier]: barcode => supplierId; [suppliers]: id => (naam, phone). PURE.
List<ReorderGroup> buildReorderGroups(
  Iterable<Product> products, {
  required Map<String, int> lastSupplier,
  required Map<int, (String, String)> suppliers,
  String unknownName = 'Supplier maloom nahi',
}) {
  final by = <int?, List<ReorderLine>>{};
  for (final p in products) {
    if (!isLowStock(p)) continue;
    final sid = lastSupplier[p.barcode];
    final key = sid != null && suppliers.containsKey(sid) ? sid : null;
    by.putIfAbsent(key, () => []).add(ReorderLine(p, suggestedReorderQty(p)));
  }
  final out = <ReorderGroup>[
    for (final e in by.entries)
      ReorderGroup(
        supplierId: e.key,
        supplierName: e.key == null ? unknownName : suppliers[e.key]!.$1,
        phone: e.key == null ? '' : suppliers[e.key]!.$2,
        lines: e.value..sort((a, b) => a.product.name.toLowerCase().compareTo(b.product.name.toLowerCase())),
      ),
  ];
  // Maloom suppliers naam se; "maloom nahi" aakhir mein.
  out.sort((a, b) {
    if (a.supplierId == null) return 1;
    if (b.supplierId == null) return -1;
    return a.supplierName.toLowerCase().compareTo(b.supplierName.toLowerCase());
  });
  return out;
}

String _q(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

/// WhatsApp order message. PURE.
String reorderMessage(ReorderGroup g, {String shopName = ''}) {
  final b = StringBuffer();
  b.writeln('Assalam o Alaikum${g.supplierId == null ? '' : ' ${g.supplierName}'},');
  b.writeln('${shopName.trim().isEmpty ? 'Hamari dukaan' : shopName.trim()} ke liye ye maal bhej dein:');
  b.writeln();
  var i = 1;
  for (final l in g.lines) {
    b.writeln('${i++}. ${l.product.name} — ${_q(l.suggestedQty)} ${l.product.smallestUnitName()}');
  }
  b.writeln();
  b.write('Shukriya');
  return b.toString();
}

class ReorderListRepository {
  ReorderListRepository._();
  static final ReorderListRepository instance = ReorderListRepository._();

  Future<List<ReorderGroup>> load(List<Product> products) async {
    final db = await AppDatabase.instance.database;
    // Har barcode ki aakhri (nayi) active purchase ka supplier.
    final rows = await db.rawQuery(
      'SELECT pi.barcode AS barcode, p.supplierId AS sid, MAX(p.createdAt) AS at '
      'FROM purchase_items pi JOIN purchases p ON p.billNo = pi.billNo '
      "WHERE p.supplierId IS NOT NULL AND p.status != 'returned' GROUP BY pi.barcode",
    );
    final last = <String, int>{
      for (final r in rows)
        if (r['sid'] != null) r['barcode'] as String: (r['sid'] as num).toInt(),
    };
    final sup = await db.query('suppliers', columns: ['id', 'name', 'phone']);
    final suppliers = <int, (String, String)>{
      for (final r in sup) (r['id'] as num).toInt(): ((r['name'] as String?) ?? '', (r['phone'] as String?) ?? ''),
    };
    return buildReorderGroups(products, lastSupplier: last, suppliers: suppliers);
  }
}
