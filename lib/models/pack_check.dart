/// "Maal milao" — sale ke baad bill ka har item uthate / scan karte hue tick, taake kuch reh na jaye.
/// PURE (DB / UI nahi) — test/pack_check_test.dart.

/// Bill ki ek line (sale_items row).
class PackLine {
  final int id;
  final String barcode;
  final String name;
  final double qty;
  final String unit;

  /// "Baad mein dena" — is line ki itni qty abhi nahi di (sale_items.laterQty, line ki apni unit mein).
  final double laterQty;
  const PackLine({
    required this.id,
    required this.barcode,
    required this.name,
    required this.qty,
    required this.unit,
    this.laterQty = 0,
  });

  /// Abhi dene / pack karne wali qty (baad wali nikaal kar).
  double get toPack {
    final v = qty - laterQty;
    return v < 0 ? 0 : v;
  }

  PackLine withLater(double later) =>
      PackLine(id: id, barcode: barcode, name: name, qty: qty, unit: unit, laterQty: clampLater(later, qty));
}

/// Baad mein dena: 0 se line ki qty tak (minus / ziada nahi).
double clampLater(double v, double qty) {
  if (v.isNaN || v <= 0) return 0;
  return v > qty ? qty : v;
}

enum PackScan {
  /// Line mein ek aur gina; abhi poori nahi.
  counted,

  /// Is scan se line poori ho gayi.
  lineDone,

  /// Ye item is bill mein hai hi nahi — ghalat maal!
  notInBill,

  /// Item bill mein hai lekin us ki poori qty pehle hi gin li — ziada de rahe hain!
  extra,
}

class PackScanResult {
  final PackScan outcome;
  final PackLine? line;
  const PackScanResult(this.outcome, [this.line]);
}

/// Checklist ki halat: har line kitni gin li ([packed], line ki unit mein).
class PackState {
  final List<PackLine> lines;
  final Map<int, double> packed;
  PackState(this.lines, [Map<int, double>? packed]) : packed = {...?packed};

  double packedOf(PackLine l) => packed[l.id] ?? 0;

  /// Line ho gayi: poori gin li, ya sab "baad mein" hai.
  bool isDone(PackLine l) => packedOf(l) >= l.toPack - 1e-9;

  int get doneCount => lines.where(isDone).length;
  bool get allDone => lines.every(isDone);
  List<PackLine> get remaining => [for (final l in lines) if (!isDone(l)) l];

  /// Haath se tick: poori line.
  void tick(int id) {
    final l = _line(id);
    if (l != null) packed[id] = l.toPack;
  }

  void untick(int id) => packed.remove(id);

  void toggle(int id) {
    final l = _line(id);
    if (l == null) return;
    isDone(l) && packedOf(l) > 0 ? untick(id) : tick(id);
  }

  /// Scan: [barcode] (product ka andruni barcode) — pehli adhoori line mein +1 (line ki unit mein).
  PackScanResult scan(String barcode) {
    final matches = [for (final l in lines) if (l.barcode == barcode) l];
    if (matches.isEmpty) return const PackScanResult(PackScan.notInBill);
    for (final l in matches) {
      if (isDone(l)) continue;
      final next = packedOf(l) + 1;
      packed[l.id] = next > l.toPack ? l.toPack : next;
      return PackScanResult(isDone(l) ? PackScan.lineDone : PackScan.counted, l);
    }
    return PackScanResult(PackScan.extra, matches.first);
  }

  /// "Baad mein dena" badla => line badli, gin-ti us ki nayi had tak.
  void setLater(int id, double later) {
    final i = lines.indexWhere((l) => l.id == id);
    if (i < 0) return;
    lines[i] = lines[i].withLater(later);
    final p = packed[id];
    if (p != null && p > lines[i].toPack) packed[id] = lines[i].toPack;
  }

  PackLine? _line(int id) {
    for (final l in lines) {
      if (l.id == id) return l;
    }
    return null;
  }
}
