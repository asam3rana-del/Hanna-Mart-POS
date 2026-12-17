import '../models/product.dart';
import '../utils/barcode_match.dart';
import 'mart_config.dart';

/// Kanda (weighing scale) ka chhapa hua barcode parhna. PURE — test/mart_test.dart.
///
/// Format (EAN-13, 13 hindse): `prefix` + `PLU` + `qiymat` + `check digit`.
/// Misaal (prefix 21, PLU 5 hindse, wazan): `21 00012 01250 c` => item PLU 12, 1.250 kg.
/// Qiymat ke hindse = 12 - prefix - PLU (aksar 5). Wazan gram mein (1250 = 1.250 kg); qiymat Rs mein.
class ScaleRead {
  final String plu;

  /// Wazan (kg) agar [isWeight], warna qiymat (Rs).
  final double value;
  final bool isWeight;
  const ScaleRead(this.plu, this.value, this.isWeight);

  @override
  String toString() => 'ScaleRead($plu, $value, ${isWeight ? 'kg' : 'Rs'})';
}

/// EAN-13 ka aakhri (check) hindsa sahi hai?
bool ean13Valid(String code) {
  if (!RegExp(r'^\d{13}$').hasMatch(code)) return false;
  var sum = 0;
  for (var i = 0; i < 12; i++) {
    final d = code.codeUnitAt(i) - 48;
    sum += i.isOdd ? d * 3 : d;
  }
  return (10 - sum % 10) % 10 == code.codeUnitAt(12) - 48;
}

/// Kanda barcode na ho (ya prefix band ho / check digit ghalat) => null.
ScaleRead? parseScaleBarcode(String raw, MartConfig cfg) {
  final code = raw.trim();
  if (!RegExp(r'^\d{13}$').hasMatch(code)) return null;
  for (final prefix in cfg.prefixes) {
    if (!code.startsWith(prefix)) continue;
    final valueDigits = 12 - prefix.length - cfg.scalePluDigits;
    if (valueDigits < 3) continue;
    if (!ean13Valid(code)) return null;
    final plu = code.substring(prefix.length, prefix.length + cfg.scalePluDigits);
    final v = int.parse(code.substring(prefix.length + cfg.scalePluDigits, 12));
    if (v <= 0) return null;
    return ScaleRead(plu, cfg.scaleIsWeight ? v / 1000.0 : v.toDouble(), cfg.scaleIsWeight);
  }
  return null;
}

/// Product ka kanda number (PLU): Search Tag mein `plu12` / `plu:12` / `plu-12`.
int? productPlu(Product p) {
  for (final t in tagCodes(p.searchTag)) {
    final m = RegExp(r'^plu[:\-]?(\d{1,7})$').firstMatch(t);
    if (m != null) return int.parse(m.group(1)!);
  }
  return null;
}

/// PLU wala product (00012 == 12).
Product? findProductByPlu(Iterable<Product> products, String plu) {
  final n = int.tryParse(plu);
  if (n == null) return null;
  for (final p in products) {
    if (productPlu(p) == n) return p;
  }
  return null;
}

/// Search Tag mein PLU likho (pehle wala PLU hata kar). [plu] null / 0 => PLU hata do.
String setPluInTag(String tag, int? plu) {
  final kept = tag
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty && !RegExp(r'^plu[:\-]?\d{1,7}$', caseSensitive: false).hasMatch(t))
      .join(' ');
  if (plu == null || plu <= 0) return kept;
  return kept.isEmpty ? 'plu$plu' : '$kept plu$plu';
}
