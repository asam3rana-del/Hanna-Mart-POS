import 'package:sqflite/sqflite.dart';

import '../models/product.dart';
import '../models/stock_movement.dart';
import 'expiry_claim_repository.dart';

/// STOCK KA NUQSAN — munafe mein shamil (pehle nahi tha, is liye munafa asal se zyada dikhta tha).
///
///   nuqsan = DAMAGE (toota / kharab / expire — Stock Adjustment "Damage" aur Expiry Claim) ki lagat
///          - Expiry Claim ki wapsi (supplier se wapas mila maal ki lagat + mile paise)
///
/// Lagat = us waqt ki cost (ledger row ki `cost`, primary unit) x qty (smallest unit) / smallestUnitFactor.
/// Factor bhi us waqt ka (v43 `stock_movements.factor`); purani rows (0) par maujooda product ka factor.
/// Claim ek mahine mein aur wapsi agle mein ho to agle mahine ka nuqsan manfi (yaani wapsi = faida) — sahi hisaab.
/// Recount wali "Correction" (+/-) shamil NAHI — wo ginti ki ghalti theek karti hai, nuqsan nahi.
class StockLossSummary {
  const StockLossSummary(this.damage, this.recovered);

  /// DAMAGE ki kul lagat.
  final double damage;

  /// Claim se wapas mila (maal ki lagat + paise).
  final double recovered;

  /// Munafe se katne wali raqam.
  double get net => damage - recovered;
}

/// PURE — test/stock_loss_test.dart.
StockLossSummary buildStockLoss(Iterable<StockMovement> rows, double Function(String barcode) factorOf) {
  var damage = 0.0;
  var recovered = 0.0;
  double f(StockMovement r) => r.factor > 0 ? r.factor : factorOf(r.barcode);
  for (final r in rows) {
    if (r.type == MovementType.damage) {
      damage += movementValue(r.qty, r.cost, f(r));
    } else if (r.reference.startsWith(claimSettleRefPrefix)) {
      if (r.qty > 0) recovered += movementValue(r.qty, r.cost, f(r));
      final (cash, _) = parseSettleNote(r.note);
      recovered += cash;
    }
  }
  return StockLossSummary(damage, recovered);
}

/// [start] / [end] inclusive epoch ms (Reports jaisa); dono null = shuru se ab tak (Balance Sheet).
Future<StockLossSummary> loadStockLoss(DatabaseExecutor db, {int? start, int? end}) async {
  final where = StringBuffer("(type = '${MovementType.damage}' OR reference LIKE '$claimSettleRefPrefix%')");
  final args = <Object?>[];
  if (start != null && end != null) {
    where.write(' AND createdAt BETWEEN ? AND ?');
    args.addAll([start, end]);
  }
  final rows = (await db.query('stock_movements', where: where.toString(), whereArgs: args))
      .map(StockMovement.fromMap)
      .toList();
  if (rows.isEmpty) return const StockLossSummary(0, 0);
  // Sirf purani rows (factor 0) ke liye product ka maujooda factor chahiye.
  final codes = rows.where((r) => r.factor <= 0).map((r) => r.barcode).toSet().toList();
  final factors = <String, double>{};
  for (var i = 0; i < codes.length; i += 500) {
    final chunk = codes.sublist(i, i + 500 > codes.length ? codes.length : i + 500);
    final pr = await db.query('products',
        where: 'barcode IN (${List.filled(chunk.length, '?').join(',')})', whereArgs: chunk);
    for (final m in pr) {
      final p = Product.fromMap(m);
      factors[p.barcode] = p.smallestUnitFactor();
    }
  }
  return buildStockLoss(rows, (b) => factors[b] ?? 1);
}
