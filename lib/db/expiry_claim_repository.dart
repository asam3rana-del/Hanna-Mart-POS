import 'package:uuid/uuid.dart';

import '../models/product.dart';
import '../models/stock_movement.dart';
import '../services/permissions.dart';
import 'app_database.dart';
import 'cash_repository.dart';
import 'product_repository.dart';
import 'stock_adjustment_repository.dart';
import 'stock_ledger.dart';

/// EXPIRY / CLAIM WAPSI — expire hua maal supplier (company) ko claim mein dena, wo kuch % kaat kar
/// badle mein maal ya paise de.
///
/// Naya table / migration nahi: sab Stock Ledger (`stock_movements`, jo pehle se sync hota hai) mein:
///  * CLAIM: `DAMAGE` row (stock se nikla), reference `claim:<id>`, note `Expiry claim · <supplier> · katoti <x>%`.
///  * SETTLE: reference `claim-settle:<id>`:
///      - maal wapas mila => `ADJUSTMENT` +qty (stock wapas),
///      - paise mile / zaaya => qty 0 row, note mein raqam.
///
/// Hisaab (PURE — test/expiry_claim_test.dart):
///   value      = qty (smallest unit) x cost / smallestUnitFactor   (us waqt ki lagat)
///   katoti     = value x pct / 100
///   wapsi      = value - katoti                                     (supplier se milna chahiye)
///   asal nuqsan = value - (wapas mila maal ki qeemat + mile paise)
class ExpiryClaim {
  const ExpiryClaim({
    required this.id,
    required this.barcode,
    required this.productName,
    required this.qty,
    required this.unit,
    required this.value,
    required this.supplier,
    required this.pct,
    required this.createdAt,
    this.settledAt = 0,
    this.goodsBackQty = 0,
    this.goodsBackValue = 0,
    this.cashBack = 0,
    this.writtenOff = false,
  });

  final String id;
  final String barcode;
  final String productName;

  /// Smallest unit mein.
  final double qty;
  final String unit;

  /// Claim ke waqt lagat par qeemat.
  final double value;
  final String supplier;
  final double pct;
  final int createdAt;

  final int settledAt;
  final double goodsBackQty;
  final double goodsBackValue;
  final double cashBack;
  final bool writtenOff;

  bool get settled => settledAt > 0;
  double get deduction => value * pct / 100;
  double get expected => value - deduction;

  /// Settle hone ke baad asal nuqsan; pending par abhi ki katoti (andaza).
  double get loss {
    if (!settled) return deduction;
    final l = value - goodsBackValue - cashBack;
    return l < 0 ? 0 : l;
  }
}

const String claimRefPrefix = 'claim:';
const String claimSettleRefPrefix = 'claim-settle:';
const String _sep = ' · ';

String claimNote(String supplier, double pct) =>
    ['Expiry claim', supplier.trim().isEmpty ? '-' : supplier.trim(), 'katoti ${_pctText(pct)}%'].join(_sep);

String _pctText(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// `claimNote` ulta: (supplier, pct). Kharab note par ('', 0).
(String, double) parseClaimNote(String note) {
  final parts = note.split(_sep);
  if (parts.length < 3) return ('', 0);
  final sup = parts[1].trim() == '-' ? '' : parts[1].trim();
  final m = RegExp(r'katoti\s+([0-9.]+)%').firstMatch(parts[2]);
  return (sup, double.tryParse(m?.group(1) ?? '') ?? 0);
}

String settleNote({double goodsQty = 0, double cash = 0, bool writeOff = false}) {
  final b = <String>['Claim settled'];
  if (goodsQty > 0) b.add('goods $goodsQty');
  if (cash > 0) b.add('cash ${cash.toStringAsFixed(2)}');
  if (writeOff) b.add('write-off');
  return b.join(_sep);
}

/// (cash, writeOff) settle note se.
(double, bool) parseSettleNote(String note) {
  final m = RegExp(r'cash\s+([0-9.]+)').firstMatch(note);
  return (double.tryParse(m?.group(1) ?? '') ?? 0, note.contains('write-off'));
}

double movementValue(double qtySmallest, double unitCost, double smallestFactor) =>
    smallestFactor > 0 ? qtySmallest.abs() * unitCost / smallestFactor : qtySmallest.abs() * unitCost;

/// Ledger rows => claims (naye pehle). [factorOf] barcode => smallestUnitFactor, [nameOf] barcode => naam.
List<ExpiryClaim> buildClaims(
  List<StockMovement> rows, {
  required double Function(String barcode) factorOf,
  required String Function(String barcode) nameOf,
}) {
  final settles = <String, List<StockMovement>>{};
  for (final r in rows) {
    if (r.reference.startsWith(claimSettleRefPrefix)) {
      settles.putIfAbsent(r.reference.substring(claimSettleRefPrefix.length), () => []).add(r);
    }
  }
  final out = <ExpiryClaim>[];
  for (final r in rows) {
    if (!r.reference.startsWith(claimRefPrefix) || r.type != MovementType.damage) continue;
    final id = r.reference.substring(claimRefPrefix.length);
    final (sup, pct) = parseClaimNote(r.note);
    final f = factorOf(r.barcode);
    var settledAt = 0;
    var gQty = 0.0, gVal = 0.0, cash = 0.0;
    var wo = false;
    for (final s in settles[id] ?? const <StockMovement>[]) {
      if (s.createdAt > settledAt) settledAt = s.createdAt;
      if (s.qty > 0) {
        gQty += s.qty;
        gVal += movementValue(s.qty, s.cost, f);
      }
      final (c, w) = parseSettleNote(s.note);
      cash += c;
      wo = wo || w;
    }
    out.add(ExpiryClaim(
      id: id,
      barcode: r.barcode,
      productName: nameOf(r.barcode),
      qty: r.qty.abs(),
      unit: r.unit,
      value: movementValue(r.qty, r.cost, f),
      supplier: sup,
      pct: pct,
      createdAt: r.createdAt,
      settledAt: settledAt,
      goodsBackQty: gQty,
      goodsBackValue: gVal,
      cashBack: cash,
      writtenOff: wo,
    ));
  }
  out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return out;
}

class ExpiryClaimRepository {
  ExpiryClaimRepository._();
  static final ExpiryClaimRepository instance = ExpiryClaimRepository._();

  Future<List<ExpiryClaim>> list() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('stock_movements',
        where: 'reference LIKE ? OR reference LIKE ?',
        whereArgs: ['$claimRefPrefix%', '$claimSettleRefPrefix%'],
        orderBy: 'createdAt DESC');
    final moves = rows.map(StockMovement.fromMap).toList();
    final products = <String, Product>{};
    final codes = moves.map((m) => m.barcode).toSet();
    if (codes.isNotEmpty) {
      final pr = await db.query('products',
          where: 'barcode IN (${List.filled(codes.length, '?').join(',')})', whereArgs: codes.toList());
      for (final r in pr) {
        final p = Product.fromMap(r);
        products[p.barcode] = p;
      }
    }
    return buildClaims(moves,
        factorOf: (b) => products[b]?.smallestUnitFactor() ?? 1,
        nameOf: (b) => products[b]?.name ?? b);
  }

  /// Naya claim: stock se nikalo (DAMAGE, Stock Adjustment jaisa — wahi guard aur sync).
  Future<void> create(Product p, double qtySmallest, {String supplier = '', double pct = 0}) async {
    final id = const Uuid().v4().substring(0, 8);
    await StockAdjustmentRepository.instance.save(p.barcode, AdjustmentKind.damage, qtySmallest,
        note: claimNote(supplier, pct), reference: '$claimRefPrefix$id');
  }

  /// Supplier ne maal wapas diya (stock wapas, us waqt ki lagat par).
  Future<void> settleGoods(ExpiryClaim c, double qtySmallest) =>
      StockAdjustmentRepository.instance.save(c.barcode, AdjustmentKind.correctionAdd, qtySmallest,
          note: settleNote(goodsQty: qtySmallest), reference: '$claimSettleRefPrefix${c.id}');

  /// Paise mile ([cash] > 0) ya zaaya ([cash] == 0). Stock nahi badalta — sirf ledger mein nishaan.
  /// [addToCash]: mile paise Cash & Bank mein "Cash IN" (income nahi — munafa nahi barhta, kyun ke expire maal ka
  /// nuqsan bhi munafa se nahi kata tha) taake Day Book / galla sahi rahe.
  Future<void> settleMoney(ExpiryClaim c, double cash, {bool addToCash = true}) async {
    if (!Permissions.can('stock_adjustment')) {
      throw const StockAdjustmentException('Claim sirf Admin/Manager settle kar sakta hai');
    }
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      await StockLedger.log(txn,
          barcode: c.barcode,
          type: MovementType.adjustment,
          signedQty: 0,
          allowZero: true,
          note: settleNote(cash: cash, writeOff: cash <= 0),
          reference: '$claimSettleRefPrefix${c.id}');
    });
    if (cash > 0 && addToCash) {
      await CashRepository.instance.save(
        type: 'IN',
        amount: cash,
        method: 'cash',
        category: CashCategories.nonExpense,
        note: 'Expiry claim: ${c.productName}${c.supplier.isEmpty ? '' : ' (${c.supplier})'}',
      );
    }
    await ProductRepository.instance.refresh();
  }
}
