import 'package:ah_developer_kiryana_store/db/purchase_history_repository.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/utils/bill_returns.dart';
import 'package:flutter_test/flutter_test.dart';

// 1 ctn = 12 Bottle.
const water = Product(barcode: 'w', name: 'Natural water', unit: 'ctn', secondaryUnit: 'Bottle', secondaryUnitQty: 12);

void main() {
  test('ctn mein becha => Bottle / ctn dono units; ek unit wale par option nahi', () {
    final u = returnUnitsFor(water, 'ctn');
    expect(u.map((e) => e.name).toList(), ['Bottle', 'ctn']);
    expect(returnUnitsFor(const Product(barcode: 's', name: 'Sugar', unit: 'kg'), 'kg'), isEmpty);
    expect(returnUnitsFor(water, 'Dabba'), isEmpty); // line ki unit ladder mein nahi
    expect(returnUnitsFor(null, 'ctn'), isEmpty);
  });

  test('12 Bottle => theek 1 ctn; 10 Bottle => 10/12 ctn', () {
    final u = returnUnitsFor(water, 'ctn');
    final bottle = u.first;
    expect(bottle.toLineQty(12), 1.0);
    expect(bottle.toLineQty(10), closeTo(10 / 12, 1e-12));
    expect(u.last.toLineQty(1), 1.0);
  });

  test('bill par jama factor (lineSmallest) ko tarjeeh', () {
    // Bechte waqt ctn = 24 thi (baad mein product 12 kar diya): bill ki factor chale.
    final u = returnUnitsFor(water, 'ctn', lineSmallest: 24);
    expect(u.first.toLineQty(12), 0.5);
  });

  test('dikhane layak miqdaar: 0.833 ctn => 10 Bottle; poori ho to waisi', () {
    expect(niceReturnQty(water, 10 / 12, 'ctn'), (10.0, 'Bottle'));
    expect(niceReturnQty(water, 2, 'ctn'), (2.0, 'ctn'));
    expect(niceReturnQty(water, 1.5, 'ctn'), (18.0, 'Bottle'));
    expect(niceReturnQty(null, 0.5, 'kg'), (0.5, 'kg'));
  });
}
