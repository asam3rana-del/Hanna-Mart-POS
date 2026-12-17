import 'app_database.dart';

/// SUPPLIER PERFORMANCE: kis supplier se kitna liya, kitna wapas karna para (ghatiya / ghalat maal), rate barhaye
/// ya ghataye, kin items par wo sab se sasta hai, aakhri khareed kab, aur kitna dena baqi. Hisaab PURE
/// ([buildSupplierPerformance]) — test/supplier_performance_test.dart.

/// Ek khareedi line (purchase_items + bill ka supplier / waqt).
class PerfLine {
  final int supplierId;
  final String billNo;
  final int at;
  final String barcode;
  final String name;
  final double unitCost;

  /// 1 [unitCost] wali unit = kitni chhoti (0 / 1 = wahi). Rate chhoti unit par milaya jata hai (ctn vs pcs).
  final double factor;
  const PerfLine({
    required this.supplierId,
    required this.billNo,
    required this.at,
    required this.barcode,
    required this.name,
    required this.unitCost,
    this.factor = 1,
  });

  double get perUnit => factor > 0 ? unitCost / factor : unitCost;
}

class PerfBill {
  final int supplierId;
  final String billNo;
  final double total;
  final int at;
  final bool fullyReturned;
  const PerfBill({
    required this.supplierId,
    required this.billNo,
    required this.total,
    required this.at,
    this.fullyReturned = false,
  });
}

class SupplierPerf {
  final int id;
  final String name;
  final double balance;
  final int bills;
  final double purchased;
  final double returned;
  final int items;
  final int? lastPurchaseAt;

  /// Jo items is se 2+ dafa liye: pehli se aakhri khareed tak rate ka ausat % (+ = mehenga hua). null = data nahi.
  final double? rateChangePct;

  /// Jo items 2+ suppliers se liye: un mein kitne par ye sab se sasta (aakhri rate) / kul aise items.
  final int cheapest;
  final int compared;

  const SupplierPerf({
    required this.id,
    required this.name,
    required this.balance,
    required this.bills,
    required this.purchased,
    required this.returned,
    required this.items,
    required this.lastPurchaseAt,
    required this.rateChangePct,
    required this.cheapest,
    required this.compared,
  });

  double get returnPct => purchased <= 0 ? 0 : returned / purchased * 100;
  double get avgBill => bills == 0 ? 0 : purchased / bills;
}

/// PURE. [suppliers]: id => (naam, baqi). [returns]: billNo => wapas ki raqam (purchase returns).
/// Sirf woh suppliers jin se is arse mein kuch liya; sab se ziada khareed pehle.
List<SupplierPerf> buildSupplierPerformance({
  required Map<int, (String, double)> suppliers,
  required List<PerfBill> bills,
  required List<PerfLine> lines,
  required Map<String, double> returns,
}) {
  // Har item (barcode) ke liye har supplier ka AAKHRI rate (chhoti unit par) — sasta kaun.
  final latest = <String, Map<int, PerfLine>>{};
  for (final l in lines) {
    final m = latest.putIfAbsent(l.barcode, () => {});
    final cur = m[l.supplierId];
    if (cur == null || l.at >= cur.at) m[l.supplierId] = l;
  }
  final cheapest = <int, int>{};
  final compared = <int, int>{};
  latest.forEach((_, bySup) {
    if (bySup.length < 2) return;
    final min = bySup.values.map((l) => l.perUnit).reduce((a, b) => a < b ? a : b);
    bySup.forEach((sid, l) {
      compared[sid] = (compared[sid] ?? 0) + 1;
      // 0.5% ke andar barabar = dono "saste" (paisay ke farq par ulat-pulat na ho).
      if (l.perUnit <= min * 1.005) cheapest[sid] = (cheapest[sid] ?? 0) + 1;
    });
  });

  final out = <SupplierPerf>[];
  for (final sid in {for (final b in bills) b.supplierId}) {
    final myBills = [for (final b in bills) if (b.supplierId == sid) b];
    final myLines = [for (final l in lines) if (l.supplierId == sid) l];
    var purchased = 0.0, returned = 0.0;
    var last = 0;
    for (final b in myBills) {
      purchased += b.total;
      final r = returns[b.billNo] ?? 0;
      // Poora bill wapas aur returns rows nahi => poora bill wapsi gina jaye.
      returned += (b.fullyReturned && r <= 0) ? b.total : r;
      if (b.at > last) last = b.at;
    }
    // Rate ka rujhan: har item ki pehli aur aakhri khareed (is supplier se).
    final byItem = <String, List<PerfLine>>{};
    for (final l in myLines) {
      byItem.putIfAbsent(l.barcode, () => []).add(l);
    }
    final changes = <double>[];
    byItem.forEach((_, ls) {
      if (ls.length < 2) return;
      ls.sort((a, b) => a.at.compareTo(b.at));
      final first = ls.first.perUnit, lastRate = ls.last.perUnit;
      if (first > 0) changes.add((lastRate - first) / first * 100);
    });
    final info = suppliers[sid];
    out.add(SupplierPerf(
      id: sid,
      name: info?.$1 ?? '#$sid',
      balance: info?.$2 ?? 0,
      bills: myBills.length,
      purchased: purchased,
      returned: returned,
      items: byItem.length,
      lastPurchaseAt: last == 0 ? null : last,
      rateChangePct: changes.isEmpty ? null : changes.reduce((a, b) => a + b) / changes.length,
      cheapest: cheapest[sid] ?? 0,
      compared: compared[sid] ?? 0,
    ));
  }
  out.sort((a, b) => b.purchased.compareTo(a.purchased));
  return out;
}

class SupplierPerformanceRepository {
  SupplierPerformanceRepository._();
  static final SupplierPerformanceRepository instance = SupplierPerformanceRepository._();

  /// [sinceMs] 0 = shuru se.
  Future<List<SupplierPerf>> load({int sinceMs = 0}) async {
    final db = await AppDatabase.instance.database;
    final sup = await db.query('suppliers', columns: ['id', 'name', 'balance']);
    final bills = await db.rawQuery(
        'SELECT billNo, supplierId, total, createdAt, status FROM purchases '
        'WHERE supplierId IS NOT NULL AND createdAt >= ?',
        [sinceMs]);
    final lines = await db.rawQuery(
        'SELECT p.supplierId, pi.billNo, p.createdAt, pi.barcode, pi.itemName, pi.unitCost, pi.conversionFactor '
        'FROM purchase_items pi JOIN purchases p ON p.billNo = pi.billNo '
        'WHERE p.supplierId IS NOT NULL AND p.createdAt >= ?',
        [sinceMs]);
    final rets = await db.rawQuery(
        "SELECT reference, SUM(amount) AS amt FROM returns WHERE type = 'purchase' GROUP BY reference");
    return buildSupplierPerformance(
      suppliers: {
        for (final r in sup)
          (r['id'] as num).toInt(): (r['name'] as String? ?? '', (r['balance'] as num?)?.toDouble() ?? 0),
      },
      bills: [
        for (final r in bills)
          PerfBill(
            supplierId: (r['supplierId'] as num).toInt(),
            billNo: r['billNo'] as String? ?? '',
            total: (r['total'] as num?)?.toDouble() ?? 0,
            at: (r['createdAt'] as num?)?.toInt() ?? 0,
            fullyReturned: r['status'] == 'returned',
          ),
      ],
      lines: [
        for (final r in lines)
          PerfLine(
            supplierId: (r['supplierId'] as num).toInt(),
            billNo: r['billNo'] as String? ?? '',
            at: (r['createdAt'] as num?)?.toInt() ?? 0,
            barcode: r['barcode'] as String? ?? '',
            name: r['itemName'] as String? ?? '',
            unitCost: (r['unitCost'] as num?)?.toDouble() ?? 0,
            factor: (r['conversionFactor'] as num?)?.toDouble() ?? 1,
          ),
      ],
      returns: {
        for (final r in rets) r['reference'] as String? ?? '': (r['amt'] as num?)?.toDouble() ?? 0,
      },
    );
  }
}
