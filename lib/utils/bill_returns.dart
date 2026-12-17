/// BILL MEIN WAPSI DIKHANA: partial return ke baad `sale_items` mein sirf bacha hua maal rehta hai (wapas line
/// ghat jati / mit jati hai), is liye bill "khud hi chhota" dikhta tha. Dukaandar chahta hai: bill POORA dikhe
/// (jaisa becha tha) aur neeche wapsi minus ho kar net bane.
///
/// `returns` table (reference = invoice, type = 'sale') se: har barcode ki wapas qty + raqam. PURE — test mein.
library;

import 'package:sqflite/sqflite.dart' show DatabaseExecutor;

import '../models/product.dart';
import '../models/stock_movement.dart';

class BillLine {
  const BillLine({
    required this.barcode,
    required this.product,
    required this.qty,
    required this.unit,
    required this.unitPrice,
    required this.amount,
    this.factor = 0,
  });
  final String barcode;
  final String product;
  final double qty;
  final String unit;
  final double unitPrice;
  final double amount;

  /// 1 [unit] = kitni sab se chhoti (bill par jama conversionFactor; 0 = pata nahi).
  final double factor;
}

class ReturnedLine {
  const ReturnedLine({required this.product, required this.qty, required this.unit, required this.amount});
  final String product;
  final double qty;
  final String unit;

  /// Wapsi ki raqam (bill ke discount ke hisaab se — jo customer ke baqaye se kati).
  final double amount;
}

class ReturnRow {
  const ReturnRow(this.barcode, this.qty, this.amount, {this.unit = '', this.factor = 0});
  final String barcode;
  final double qty;
  final double amount;

  /// Bill line ki unit / factor jis se wapsi hui (DB v42). '' = purani row => rate se andaza.
  final String unit;
  final double factor;
}

bool _whole(double v) => (v - v.roundToDouble()).abs() < 1e-6;

/// Wapsi ki miqdaar dikhane layak: line ki unit mein poori na bane (10 Bottle = 0.833 ctn) to sab se badi unit
/// jis mein poori bane, warna sab se chhoti. [lineSmallest] > 0 = bill par jama factor. PURE.
(double, String) niceReturnQty(Product? p, double qty, String unit, {double lineSmallest = 0}) {
  if (p == null || _whole(qty)) return (qty, unit);
  final ladder = p.unitLadder();
  if (ladder.length < 2) return (qty, unit);
  final key = unit.trim().toLowerCase();
  final match = ladder.where((t) => t.unit.trim().toLowerCase() == key).toList();
  final ls = lineSmallest > 0 ? lineSmallest : (match.isEmpty ? 0.0 : match.first.smallestPerUnit);
  if (ls <= 0) return (qty, unit);
  final smallestQty = qty * ls;
  for (final t in ladder.reversed) {
    if (t.smallestPerUnit <= 0) continue;
    final v = smallestQty / t.smallestPerUnit;
    if (_whole(v)) return (v.roundToDouble(), t.unit);
  }
  final small = ladder.first;
  return (double.parse((smallestQty / small.smallestPerUnit).toStringAsFixed(3)), small.unit);
}

/// Ek hi item bill mein do lines mein ho (jaise "1 ctn @474" aur "12 Bottle @40"), to wapsi kis line ki thi?
/// `returns` mein line nahi likhi hoti, magar raqam / qty = us line ka rate (discount ho to thoda kam). Jis line ka
/// rate sab se qareeb ho wahi. Koi line rate mein door ho (wapsi wali line poori mit chuki) => null. PURE.
int? pickReturnLine(List<double> unitPrices, double qty, double amount) {
  if (unitPrices.isEmpty) return null;
  if (qty <= 0) return 0;
  final rate = amount / qty;
  int? best;
  var bestScore = double.infinity;
  for (var i = 0; i < unitPrices.length; i++) {
    final up = unitPrices[i];
    if (up <= 0 || rate <= 0) {
      if (up <= 0 && rate <= 0.0001 && bestScore > 0) {
        best = i;
        bestScore = 0;
      }
      continue;
    }
    final ratio = rate / up;
    final score = ratio > 1 ? ratio : 1 / ratio;
    if (score < bestScore) {
      bestScore = score;
      best = i;
    }
  }
  // Discount / rounding 2.5 guna tak; is se door = ye line nahi (wapsi wali line mit chuki).
  if (best == null || bestScore > 2.5) return unitPrices.length == 1 && rate <= 0 ? 0 : null;
  return best;
}

/// Line ki unit ka factor: bill par jama ho to wahi, warna product ki ladder se.
double lineFactor(Product? p, String unit, double stored) {
  if (stored > 0) return stored;
  if (p == null) return 0;
  final key = unit.trim().toLowerCase();
  for (final t in p.unitLadder()) {
    if (t.unit.trim().toLowerCase() == key) return t.smallestPerUnit;
  }
  return 0;
}

/// [remaining]: bill ki maujooda lines; [returns]: us bill ki wapsi rows; [products]: barcode => (naam, unit)
/// un lines ke liye jo poori wapas ho kar bill se mit gayin.
/// Wapis: (poora bill jaisa becha tha, wapas lines). Wapsi na ho to (remaining, []).
(List<BillLine>, List<ReturnedLine>) withReturnsShown(
  List<BillLine> remaining,
  List<ReturnRow> returns, {
  Map<String, (String, String)> products = const {},
  Map<String, Product> productsFull = const {},
}) {
  if (returns.isEmpty) return (remaining, const []);
  // Har wapsi row ko us ki line par jama karo (ek item ki do lines ho sakti hain: ctn aur Bottle).
  // Nayi rows par line ki unit likhi hoti hai => wahi line; purani rows => rate se andaza.
  final perLine = <int, (double, double)>{};
  final gone = <String, (String, String, double, double, double)>{}; // mit chuki: key => (barcode, unit, qty, raqam, factor)
  String key(String u) => u.trim().toLowerCase();
  for (final r in returns) {
    var idx = <int>[
      for (var i = 0; i < remaining.length; i++)
        if (remaining[i].barcode == r.barcode) i,
    ];
    int? li;
    if (r.unit.isNotEmpty) {
      idx = [for (final i in idx) if (key(remaining[i].unit) == key(r.unit)) i];
      if (idx.isNotEmpty) li = idx[pickReturnLine([for (final i in idx) remaining[i].unitPrice], r.qty, r.amount) ?? 0];
    } else {
      final pick = pickReturnLine([for (final i in idx) remaining[i].unitPrice], r.qty, r.amount);
      if (pick != null) li = idx[pick];
    }
    if (li == null) {
      final k = '${r.barcode}|${key(r.unit)}';
      final g = gone[k];
      gone[k] = (r.barcode, r.unit, (g?.$3 ?? 0) + r.qty, (g?.$4 ?? 0) + r.amount, r.factor);
    } else {
      final g = perLine[li] ?? (0.0, 0.0);
      perLine[li] = (g.$1 + r.qty, g.$2 + r.amount);
    }
  }
  final full = <BillLine>[];
  final back = <ReturnedLine>[];
  for (var i = 0; i < remaining.length; i++) {
    final l = remaining[i];
    final r = perLine[i];
    if (r == null) {
      full.add(l);
      continue;
    }
    full.add(BillLine(
      barcode: l.barcode,
      product: l.product,
      qty: l.qty + r.$1,
      unit: l.unit,
      unitPrice: l.unitPrice,
      amount: l.amount + r.$1 * l.unitPrice,
      factor: l.factor,
    ));
    // Aadhi line chhoti unit mein wapas (ctn ki line, Bottle wapas) => "10 Bottle", "0.83 ctn" nahi.
    final (dq, du) = niceReturnQty(productsFull[l.barcode], r.$1, l.unit, lineSmallest: l.factor);
    back.add(ReturnedLine(product: l.product, qty: dq, unit: du, amount: r.$2));
  }
  // Poori wapas ho kar bill se mit chuki lines.
  for (final g in gone.values) {
    final (code, rUnit, qty, amount, factor) = g;
    final (name, guessUnit) = products[code] ?? (code, '');
    final unit = rUnit.isNotEmpty ? rUnit : guessUnit;
    full.add(BillLine(
      barcode: code,
      product: name,
      qty: qty,
      unit: unit,
      unitPrice: qty > 0 ? amount / qty : amount,
      amount: amount,
      factor: factor,
    ));
    final (dq, du) = rUnit.isNotEmpty ? niceReturnQty(productsFull[code], qty, unit, lineSmallest: factor) : (qty, unit);
    back.add(ReturnedLine(product: name, qty: dq, unit: du, amount: amount));
  }
  return (full, back);
}

/// Poori wapas ho kar mit chuki line ki UNIT: `returns` mein unit nahi hoti. Wapsi par stock (sab se chhoti unit
/// mein) `SALE_REVERSAL` ke saath wapas aata hai => chhoti units / wapas qty = 1 sold unit mein kitni chhoti =>
/// product ki ladder ka wahi darja (jaise 10 Bottle wapas => 10 chhoti / 10 = 1 => "Bottle", "ctn" nahi). PURE.
String soldUnitFor(Product p, double returnedQty, double smallestBack) {
  final ladder = p.unitLadder();
  if (returnedQty > 0 && smallestBack > 0) {
    final per = smallestBack / returnedQty;
    for (final t in ladder) {
      if ((t.smallestPerUnit - per).abs() < 0.0001 * (per < 1 ? 1 : per)) return t.unit;
    }
  }
  return p.unit;
}

/// [invoices] ki sale wapsi rows + har bill ki mit chuki lines ke (naam, unit) — `invoice => barcode => (naam, unit)`.
Future<(Map<String, List<ReturnRow>>, Map<String, Map<String, (String, String)>>, Map<String, Product>, Map<String, Map<String, double>>)>
    loadSaleReturns(
  DatabaseExecutor db,
  Iterable<String> invoices,
) async {
  final list = invoices.toSet().toList();
  final byInvoice = <String, List<ReturnRow>>{};
  final back = <String, double>{}; // "invoice|barcode" => wapas stock (chhoti unit)
  final codes = <String>{};
  for (var i = 0; i < list.length; i += 400) {
    final chunk = list.sublist(i, i + 400 > list.length ? list.length : i + 400);
    final marks = List.filled(chunk.length, '?').join(',');
    final rows = await db.rawQuery(
      // SELECT *: v42 ke unit / lineFactor (purane schema par bhi chale).
      "SELECT * FROM returns WHERE type = 'sale' AND reference IN ($marks) ORDER BY id",
      chunk,
    );
    for (final r in rows) {
      final code = (r['barcode'] as String?) ?? '';
      codes.add(code);
      (byInvoice[(r['reference'] as String?) ?? ''] ??= []).add(ReturnRow(
        code,
        (r['qty'] as num?)?.toDouble() ?? 0,
        (r['amount'] as num?)?.toDouble() ?? 0,
        unit: (r['unit'] as String?) ?? '',
        factor: (r['lineFactor'] as num?)?.toDouble() ?? 0,
      ));
    }
    final mv = await db.rawQuery(
      'SELECT reference, barcode, SUM(qty) AS q FROM stock_movements WHERE type = ? AND reference IN ($marks) '
      'GROUP BY reference, barcode',
      [MovementType.saleReversal, ...chunk],
    );
    for (final r in mv) {
      back['${r['reference']}|${r['barcode']}'] = ((r['q'] as num?)?.toDouble() ?? 0).abs();
    }
  }
  final products = <String, Product>{};
  final cl = codes.toList();
  for (var i = 0; i < cl.length; i += 400) {
    final chunk = cl.sublist(i, i + 400 > cl.length ? cl.length : i + 400);
    final rows = await db.rawQuery(
      'SELECT * FROM products WHERE barcode IN (${List.filled(chunk.length, '?').join(',')})',
      chunk,
    );
    for (final r in rows) {
      final p = Product.fromMap(r);
      products[p.barcode] = p;
    }
  }
  final names = <String, Map<String, (String, String)>>{};
  for (final e in byInvoice.entries) {
    final qtyByCode = <String, double>{};
    for (final r in e.value) {
      qtyByCode[r.barcode] = (qtyByCode[r.barcode] ?? 0) + r.qty;
    }
    names[e.key] = {
      for (final c in qtyByCode.entries)
        c.key: products[c.key] == null
            ? (c.key, '')
            : (products[c.key]!.name, soldUnitFor(products[c.key]!, c.value, back['${e.key}|${c.key}'] ?? 0)),
    };
  }
  final backByInvoice = <String, Map<String, double>>{};
  for (final e in back.entries) {
    final cut = e.key.lastIndexOf('|');
    (backByInvoice[e.key.substring(0, cut)] ??= {})[e.key.substring(cut + 1)] = e.value;
  }
  return (byInvoice, names, products, backByInvoice);
}
