import 'package:intl/intl.dart';

import '../models/held_bill.dart';
import '../services/sale_hold_recall.dart';
import '../utils/discount_calculator.dart';
import 'app_database.dart';

/// ESTIMATE / QUOTATION (Dec 2026): customer sirf bill banwata hai, khareedta baad mein.
///
/// * Stock, khata, cash aur reports par KOI asar nahi — sirf ek kaghaz (PDF / WhatsApp).
/// * `held_bills` table mein `EST…` id ke saath (Hold = `HOLD…`, Purchase hold = `PHOLD…` — teeno alag; Hold/Recall
///   list sirf `HOLD%` dekhti hai). Naya table / migration nahi.
/// * Sirf isi device par (Hold ki tarah sync nahi hota); backup mein DB ke saath jata hai.
/// * "Sale banao" => Sale screen par wahi items / rate / discount; sale save hote hi estimate khud mit jata hai.
const String kEstimatePrefix = 'EST';

class Estimate {
  final String id;
  final int createdAt;
  final HeldSaleDraft draft;
  const Estimate({required this.id, required this.createdAt, required this.draft});

  String get number => estimateNumber(createdAt);
  String get customerName => draft.customerName;
  double get subtotal => draft.lines.fold(0.0, (s, l) => s + l.amount);
  double get discountInput => double.tryParse(draft.discountText.trim()) ?? 0.0;

  /// Sale screen jaisa hi hisaab (discount clamp, poore rupay par) — paid 0.
  BillTotals get totals => DiscountCalculator.compute(subtotal, discountInput, 0);
}

/// PURE: `EST-261209-1432` (saal-mahina-din-ghanta-minute) — parhne mein aasaan, customer bata sake.
String estimateNumber(int millis) =>
    'EST-${DateFormat('yyMMdd-HHmm').format(DateTime.fromMillisecondsSinceEpoch(millis))}';

class EstimateRepository {
  EstimateRepository._();
  static final EstimateRepository instance = EstimateRepository._();

  /// Naye pehle.
  Future<List<Estimate>> all() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('held_bills', where: "holdId LIKE '$kEstimatePrefix%'", orderBy: 'createdAt DESC');
    return [
      for (final r in rows.map(HeldBill.fromMap))
        Estimate(id: r.holdId, createdAt: r.createdAt, draft: decodeHold(r.payload)),
    ];
  }

  Future<Estimate> save(HeldSaleDraft draft, {DateTime? now}) async {
    if (draft.lines.isEmpty) throw ArgumentError('Estimate mein kam az kam ek item chahiye');
    final db = await AppDatabase.instance.database;
    var ms = (now ?? DateTime.now()).millisecondsSinceEpoch;
    // Ek hi millisecond mein do (kabhi kabhar) => agla.
    while ((await db.query('held_bills', where: 'holdId = ?', whereArgs: ['$kEstimatePrefix$ms'])).isNotEmpty) {
      ms++;
    }
    final id = '$kEstimatePrefix$ms';
    await db.insert('held_bills', HeldBill(holdId: id, payload: encodeHold(draft), createdAt: ms).toMap());
    return Estimate(id: id, createdAt: ms, draft: draft);
  }

  Future<void> delete(String id) async {
    if (!id.startsWith(kEstimatePrefix)) return; // ghalti se Hold / Purchase hold na mite
    final db = await AppDatabase.instance.database;
    await db.delete('held_bills', where: 'holdId = ?', whereArgs: [id]);
  }
}
