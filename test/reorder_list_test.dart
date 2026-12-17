import 'package:ah_developer_kiryana_store/db/reorder_list_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:flutter_test/flutter_test.dart';

Product _p(String b, String n, {double stock = 0, double reorder = 5}) =>
    Product(barcode: b, name: n, stock: stock, reorderLevel: reorder, unit: 'pcs');

void main() {
  test('mashwara: reorder ka dugna minus stock, kam az kam 1', () {
    expect(suggestedReorderQty(_p('a', 'A', stock: 2, reorder: 5)), 8);
    expect(suggestedReorderQty(_p('a', 'A', stock: -3, reorder: 5)), 10); // manfi stock = 0
    expect(suggestedReorderQty(_p('a', 'A', stock: 0, reorder: 0)), 1);
  });

  test('aakhri supplier ke hisaab se; maloom nahi aakhir mein; theek stock wale bahar', () {
    final g = buildReorderGroups([
      _p('1', 'Sugar', stock: 1),
      _p('2', 'Ghee', stock: 0),
      _p('3', 'Rice', stock: 50), // low nahi
      _p('4', 'Soap', stock: 2),
      _p('5', 'Tea', stock: 1),
    ], lastSupplier: {'1': 10, '2': 20, '4': 10, '5': 99}, suppliers: {10: ('Bilal Traders', '03001234567'), 20: ('Azam', '')});
    expect(g.map((e) => e.supplierName).toList(), ['Azam', 'Bilal Traders', 'Supplier maloom nahi']);
    expect(g[1].lines.map((l) => l.product.name).toList(), ['Soap', 'Sugar']);
    expect(g.last.lines.single.product.name, 'Tea'); // supplier 99 ab nahi
    expect(g.expand((e) => e.lines).any((l) => l.product.name == 'Rice'), isFalse);
  });

  test('WhatsApp message', () {
    final g = buildReorderGroups([_p('1', 'Sugar', stock: 1)],
        lastSupplier: {'1': 10}, suppliers: {10: ('Bilal Traders', '0300')}).single;
    final m = reorderMessage(g, shopName: 'IBTISAAM Kiryana Store');
    expect(m, contains('Bilal Traders'));
    expect(m, contains('IBTISAAM Kiryana Store'));
    expect(m, contains('1. Sugar — 9 '));
  });
}
