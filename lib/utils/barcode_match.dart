import '../models/product.dart';

/// Scan hua code (camera ya USB/Bluetooth scanner) kis product ka hai? PURE — test/barcode_match_test.dart.
///
/// Product ka `barcode` app ka apna andruni ID hai (jaise `P1733...`) — wahi hamare chhape hue sticker par hota hai.
/// Company ka asal barcode (EAN, jaise 8964000123456) product ki **Search Tag** mein rakha jata hai
/// (Item form mein "Scan" button khud daal deta hai).
///
/// Tarteeb: 1) andruni ID bilkul barabar  2) Search Tag mein poora lafz barabar. Na mile => null.
Product? findProductByScan(Iterable<Product> products, String code) {
  final c = code.trim();
  if (c.isEmpty) return null;
  for (final p in products) {
    if (p.barcode == c) return p;
  }
  final lc = c.toLowerCase();
  for (final p in products) {
    if (tagCodes(p.searchTag).contains(lc)) return p;
  }
  return null;
}

/// Search Tag ke alfaz (space / comma se alag), chhote huroof mein.
Set<String> tagCodes(String tag) =>
    tag.toLowerCase().split(RegExp(r'[\s,;]+')).where((t) => t.isNotEmpty).toSet();

/// Search Tag mein code jodo (pehle se ho to waisa hi).
String addCodeToTag(String tag, String code) {
  final c = code.trim();
  if (c.isEmpty || tagCodes(tag).contains(c.toLowerCase())) return tag;
  final t = tag.trim();
  return t.isEmpty ? c : '$t $c';
}
