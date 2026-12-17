import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import '../models/product.dart';
import '../models/stock_movement.dart';
import '../utils/bill_returns.dart';
import 'app_database.dart';
import 'reports_repository.dart' show ReportRange;

/// Returns Report: `returns` table ki har line (sale ya purchase) date-range ke hisaab se, party / item ke naam ke saath.
/// Partial aur poori dono returns isi table mein aati hain (poori return mein har line ka ek row).
class ReturnReportRow {
  final int id;
  final String reference; // invoice / billNo
  final String type; // 'sale' | 'purchase'
  final String partyName;
  final String itemName;
  final String unit;
  final double qty;
  final double amount;
  final int createdAt;

  /// Bill ka maujooda total (full return par original; partial par ghata hua = net). 0 = bill nahi mila.
  final double billTotal;

  /// 'returned' = poora bill wapas (net 0); warna 'active'.
  final String billStatus;

  const ReturnReportRow({
    required this.id,
    required this.reference,
    required this.type,
    required this.partyName,
    required this.itemName,
    required this.unit,
    required this.qty,
    required this.amount,
    required this.createdAt,
    this.billTotal = 0,
    this.billStatus = 'active',
  });
}

double returnsTotal(List<ReturnReportRow> rows) => rows.fold(0.0, (a, r) => a + r.amount);

class ReturnsReportRepository {
  ReturnsReportRepository._();
  static final ReturnsReportRepository instance = ReturnsReportRepository._();

  /// [type] = 'sale' | 'purchase'. Naya pehle.
  Future<List<ReturnReportRow>> load(String type, ReportRange range) async {
    final db = await AppDatabase.instance.database;
    final isSale = type == 'sale';
    final rows = await db.rawQuery('''
      SELECT r.id AS id, r.reference AS reference, r.barcode AS barcode, r.qty AS qty, r.unit AS rUnit, r.lineFactor AS rFactor, r.amount AS amount, r.createdAt AS createdAt,
             COALESCE((SELECT name FROM products WHERE barcode = r.barcode), r.barcode) AS itemName,
             ${isSale ? "COALESCE((SELECT c.name FROM sales s JOIN customers c ON c.id = s.customerId WHERE s.invoice = r.reference), 'Walk-in')" : "COALESCE((SELECT sp.name FROM purchases p JOIN suppliers sp ON sp.id = p.supplierId WHERE p.billNo = r.reference), 'Cash Purchase')"} AS partyName,
             COALESCE((SELECT ${isSale ? 'unit FROM sale_items WHERE invoice' : 'unit FROM purchase_items WHERE billNo'} = r.reference AND barcode = r.barcode LIMIT 1), '') AS unit,
             COALESCE((SELECT ${isSale ? 'total FROM sales WHERE invoice' : 'total FROM purchases WHERE billNo'} = r.reference LIMIT 1), 0) AS billTotal,
             COALESCE((SELECT ${isSale ? 'status FROM sales WHERE invoice' : 'status FROM purchases WHERE billNo'} = r.reference LIMIT 1), 'active') AS billStatus
      FROM returns r
      WHERE r.type = ? AND r.createdAt BETWEEN ? AND ?
      ORDER BY r.createdAt DESC, r.id DESC
    ''', [type, range.start, range.end]);
    final fixed = await _displayUnits(db, isSale, rows);
    return [
      for (final r in rows)
        ReturnReportRow(
          id: (r['id'] as num).toInt(),
          reference: (r['reference'] as String?) ?? '',
          type: type,
          partyName: (r['partyName'] as String?) ?? '',
          itemName: (r['itemName'] as String?) ?? '',
          unit: fixed[(r['id'] as num).toInt()]?.$2 ?? (r['unit'] as String?) ?? '',
          qty: fixed[(r['id'] as num).toInt()]?.$1 ?? (r['qty'] as num?)?.toDouble() ?? 0.0,
          amount: (r['amount'] as num?)?.toDouble() ?? 0.0,
          createdAt: (r['createdAt'] as num?)?.toInt() ?? 0,
          billTotal: (r['billTotal'] as num?)?.toDouble() ?? 0,
          billStatus: (r['billStatus'] as String?) ?? 'active',
        ),
    ];
  }

  /// Har wapsi row ki sahi (qty, unit): bill par ek item ki do lines ho sakti hain (ctn aur Bottle), pehli line ki unit
  /// lagana galat tha ("10 ctn x 40" jab ke 10 Bottle wapas hui). Stock wapsi ke hisaab se sahi line chuno, aur
  /// line-unit mein adhoori qty (0.83 ctn) ko poori chhoti unit (10 Bottle) mein dikhao. id => (qty, unit).
  Future<Map<int, (double, String)>> _displayUnits(
      DatabaseExecutor db, bool isSale, List<Map<String, Object?>> rows) async {
    final out = <int, (double, String)>{};
    if (rows.isEmpty) return out;
    final refs = {for (final r in rows) (r['reference'] as String?) ?? ''}.toList();
    final lines = <String, List<(String, double, double)>>{}; // "ref|barcode" => [(unit, factor, rate)]
    final back = <String, double>{};
    final total = <String, double>{};
    final codes = <String>{};
    final itemsTable = isSale ? 'sale_items' : 'purchase_items';
    final refCol = isSale ? 'invoice' : 'billNo';
    for (var i = 0; i < refs.length; i += 400) {
      final chunk = refs.sublist(i, i + 400 > refs.length ? refs.length : i + 400);
      final marks = List.filled(chunk.length, '?').join(',');
      for (final r in await db.rawQuery(
          'SELECT $refCol AS ref, barcode, unit, conversionFactor AS cf, ${isSale ? 'unitPrice' : 'unitCost'} AS rate FROM $itemsTable WHERE $refCol IN ($marks) ORDER BY id',
          chunk)) {
        (lines['${r['ref']}|${r['barcode']}'] ??= [])
            .add(((r['unit'] as String?) ?? '', (r['cf'] as num?)?.toDouble() ?? 0, (r['rate'] as num?)?.toDouble() ?? 0));
      }
      for (final r in await db.rawQuery(
          'SELECT reference, barcode, SUM(qty) AS q FROM returns WHERE type = ? AND reference IN ($marks) GROUP BY reference, barcode',
          [isSale ? 'sale' : 'purchase', ...chunk])) {
        total['${r['reference']}|${r['barcode']}'] = (r['q'] as num?)?.toDouble() ?? 0;
        codes.add((r['barcode'] as String?) ?? '');
      }
      if (isSale) {
        for (final r in await db.rawQuery(
            'SELECT reference, barcode, SUM(qty) AS q FROM stock_movements WHERE type = ? AND reference IN ($marks) '
            'GROUP BY reference, barcode',
            [MovementType.saleReversal, ...chunk])) {
          back['${r['reference']}|${r['barcode']}'] = ((r['q'] as num?)?.toDouble() ?? 0).abs();
        }
      }
    }
    final products = <String, Product>{};
    final cl = codes.toList();
    for (var i = 0; i < cl.length; i += 400) {
      final chunk = cl.sublist(i, i + 400 > cl.length ? cl.length : i + 400);
      for (final r in await db.rawQuery(
          'SELECT * FROM products WHERE barcode IN (${List.filled(chunk.length, '?').join(',')})', chunk)) {
        final p = Product.fromMap(r);
        products[p.barcode] = p;
      }
    }
    for (final r in rows) {
      final id = (r['id'] as num).toInt();
      final code = (r['barcode'] as String?) ?? '';
      final key = '${r['reference']}|$code';
      final qty = (r['qty'] as num?)?.toDouble() ?? 0;
      final p = products[code];
      // v42: wapsi par line ki unit likhi hai => seedha wahi (andaze ki zaroorat nahi).
      final rUnit = (r['rUnit'] as String?) ?? '';
      if (rUnit.isNotEmpty) {
        out[id] = niceReturnQty(p, qty, rUnit, lineSmallest: (r['rFactor'] as num?)?.toDouble() ?? 0);
        continue;
      }
      final cands = lines[key] ?? const [];
      final amount = (r['amount'] as num?)?.toDouble() ?? 0;
      final i = pickReturnLine([for (final c in cands) c.$3], qty, amount);
      if (i != null) {
        final f = lineFactor(p, cands[i].$1, cands[i].$2);
        out[id] = niceReturnQty(p, qty, cands[i].$1, lineSmallest: f);
      } else if (p != null) {
        // Line poori wapas ho kar bill se mit chuki: unit stock wapsi se.
        out[id] = (qty, isSale ? soldUnitFor(p, total[key] ?? qty, back[key] ?? 0) : p.unit);
      }
    }
    return out;
  }
}
