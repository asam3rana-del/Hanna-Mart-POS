import 'app_database.dart';

/// "Kis ke liye" (sales.forWhom, DB v39): ek customer (jaise cook / caterer / thekedar) doosron ke naam par maal
/// le jata hai. Har naam ka alag hisaab: kitne bill, kitna bika, kitna mila (bill par lagi payment), kitna baqi.
///
/// Hisaab bill-war hai: bill ka `paid` = bill par likhi payment (sale par diya + bill se judi wasooli).
/// Bina naam / bina bill ki wasooli (general) kisi naam par nahi jaati — wo alag dikhai jaati hai.

class ForWhomBill {
  final String invoice;
  final double total;
  final double paid;
  final int createdAt;
  const ForWhomBill(this.invoice, this.total, this.paid, this.createdAt);
  double get due => total - paid > 0.009 ? total - paid : 0.0;
}

class ForWhomRow {
  final String name;
  final List<ForWhomBill> bills; // purane pehle
  const ForWhomRow(this.name, this.bills);
  double get billed => bills.fold(0.0, (a, b) => a + b.total);
  double get paid => bills.fold(0.0, (a, b) => a + (b.paid < b.total ? b.paid : b.total));
  double get due => bills.fold(0.0, (a, b) => a + b.due);
  int get lastAt => bills.isEmpty ? 0 : bills.map((b) => b.createdAt).reduce((a, b) => a > b ? a : b);
  bool get clear => due <= 0.009;
}

/// Naam ko ek jaisa banao (khali jagah / chhote-bare harf ka farq nahi).
String forWhomKey(String name) => name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Bills ko naam-war jama karo. Baqi wale pehle (zyada baqi upar), phir saaf (naye pehle). '' wale (khud ke) shamil
/// nahi. PURE.
List<ForWhomRow> groupForWhom(Iterable<(String, ForWhomBill)> bills) {
  final byKey = <String, List<ForWhomBill>>{};
  final label = <String, String>{};
  for (final (name, b) in bills) {
    final k = forWhomKey(name);
    if (k.isEmpty) continue;
    (byKey[k] ??= []).add(b);
    label.putIfAbsent(k, () => name.trim());
  }
  final rows = [
    for (final e in byKey.entries) ForWhomRow(label[e.key]!, e.value..sort((a, b) => a.createdAt.compareTo(b.createdAt))),
  ];
  rows.sort((a, b) {
    if (a.clear != b.clear) return a.clear ? 1 : -1;
    if (!a.clear) return b.due.compareTo(a.due);
    return b.lastAt.compareTo(a.lastAt);
  });
  return rows;
}

/// [amount] ko naam ke baqi bills par baanto, purane pehle. Wapis: (bill => raqam, bachi raqam). PURE.
(List<MapEntry<String, double>>, double) allocateToBills(List<ForWhomBill> bills, double amount) {
  var left = amount;
  final shares = <MapEntry<String, double>>[];
  final sorted = [...bills]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  for (final b in sorted) {
    if (left <= 0.009) break;
    if (b.due <= 0.009) continue;
    final take = b.due < left ? b.due : left;
    shares.add(MapEntry(b.invoice, (take * 100).roundToDouble() / 100));
    left -= take;
  }
  return (shares, left > 0.009 ? (left * 100).roundToDouble() / 100 : 0.0);
}

class ForWhomRepository {
  ForWhomRepository._();
  static final ForWhomRepository instance = ForWhomRepository._();

  /// Customer ke sab naam-war hisaab.
  Future<List<ForWhomRow>> forCustomer(int customerId) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('sales',
        columns: ['invoice', 'total', 'paid', 'createdAt', 'forWhom'],
        where: "customerId = ? AND status = 'active' AND forWhom != ''",
        whereArgs: [customerId],
        orderBy: 'createdAt');
    return groupForWhom([
      for (final r in rows)
        (
          (r['forWhom'] as String?) ?? '',
          ForWhomBill(
            r['invoice'] as String,
            (r['total'] as num?)?.toDouble() ?? 0,
            (r['paid'] as num?)?.toDouble() ?? 0,
            (r['createdAt'] as num?)?.toInt() ?? 0,
          ),
        ),
    ]);
  }

  /// Sale screen ke liye: is customer ke pehle wale naam (naye pehle), suggestions.
  Future<List<String>> namesFor(String customerName) async {
    final n = customerName.trim().toLowerCase();
    if (n.isEmpty) return const [];
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      "SELECT s.forWhom AS f, MAX(s.createdAt) AS t FROM sales s JOIN customers c ON c.id = s.customerId "
      "WHERE LOWER(TRIM(c.name)) = ? AND s.forWhom != '' GROUP BY LOWER(TRIM(s.forWhom)) ORDER BY t DESC LIMIT 50",
      [n],
    );
    return [for (final r in rows) (r['f'] as String?) ?? ''];
  }

  /// Is customer ke paas koi naam-war bill hai?
  Future<bool> hasAny(int customerId) async {
    final db = await AppDatabase.instance.database;
    final r = await db.rawQuery(
        "SELECT 1 FROM sales WHERE customerId = ? AND status = 'active' AND forWhom != '' LIMIT 1", [customerId]);
    return r.isNotEmpty;
  }
}

/// Cook / caterer ko WhatsApp: har naam ka hisaab. PURE.
String forWhomStatementText(String customer, List<ForWhomRow> rows, {String shop = '', int? nowMillis}) {
  String rs(double v) => 'Rs ${v.round()}';
  final b = StringBuffer();
  final d = DateTime.fromMillisecondsSinceEpoch(nowMillis ?? DateTime.now().millisecondsSinceEpoch);
  b.writeln('*$customer — hisaab (${d.day}/${d.month}/${d.year})*');
  if (shop.trim().isNotEmpty) b.writeln(shop.trim());
  b.writeln();
  var total = 0.0;
  for (final r in rows) {
    if (r.clear) {
      b.writeln('✅ ${r.name}: ${rs(r.billed)} — saaf');
    } else {
      b.writeln('• ${r.name}: bill ${rs(r.billed)}, mila ${rs(r.paid)}, *baqi ${rs(r.due)}*');
      total += r.due;
    }
  }
  b.writeln();
  b.write('Kul baqi (naam-war): *${rs(total)}*');
  return b.toString();
}

/// Naam-war wasooli ki raseed (cook ko WhatsApp): kis naam ki kitni mili, us naam ka ab baqi, baqi naamon ka jor.
/// PURE.
String forWhomReceiptText({
  required String customer,
  required String name,
  required double received,
  required List<ForWhomRow> rowsAfter,
  String shop = '',
  int? nowMillis,
}) {
  String rs(double v) => 'Rs ${v.round()}';
  final d = DateTime.fromMillisecondsSinceEpoch(nowMillis ?? DateTime.now().millisecondsSinceEpoch);
  final key = forWhomKey(name);
  final mine = rowsAfter.where((r) => forWhomKey(r.name) == key).firstOrNull;
  final others = rowsAfter.where((r) => forWhomKey(r.name) != key && !r.clear).toList();
  final b = StringBuffer();
  b.writeln('*Wasooli raseed — ${d.day}/${d.month}/${d.year}*');
  if (shop.trim().isNotEmpty) b.writeln(shop.trim());
  b.writeln('$customer — *$name*');
  b.writeln();
  b.writeln('✅ Mila: *${rs(received)}*');
  final left = mine?.due ?? 0;
  b.writeln(left > 0.009 ? '⏳ $name ka ab baqi: *${rs(left)}*' : '🎉 $name ka hisaab saaf');
  if (others.isNotEmpty) {
    b.writeln();
    b.writeln('Baqi naam:');
    for (final r in others) {
      b.writeln('• ${r.name}: ${rs(r.due)}');
    }
    final all = others.fold<double>(0, (a, r) => a + r.due) + left;
    b.writeln();
    b.write('Kul baqi (naam-war): *${rs(all)}*');
  }
  return b.toString().trimRight();
}
