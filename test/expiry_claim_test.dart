import 'package:ah_developer_kiryana_store/db/expiry_claim_repository.dart';
import 'package:ah_developer_kiryana_store/models/stock_movement.dart';
import 'package:flutter_test/flutter_test.dart';

StockMovement _mv(String type, double qty, String ref, String note, {double cost = 120, int at = 1000}) =>
    StockMovement(barcode: 'P1', type: type, qty: qty, unit: 'Pcs', cost: cost, reference: ref, note: note, createdAt: at);

void main() {
  test('note aage peeche', () {
    expect(parseClaimNote(claimNote('Nestle', 10)), ('Nestle', 10.0));
    expect(parseClaimNote(claimNote('', 12.5)), ('', 12.5));
    expect(parseClaimNote('kuch aur'), ('', 0.0));
    expect(parseSettleNote(settleNote(cash: 900)), (900.0, false));
    expect(parseSettleNote(settleNote(writeOff: true)), (0.0, true));
  });

  test('qeemat smallest unit se (12 pcs ka carton, carton Rs 120 => 6 pcs = 60)', () {
    expect(movementValue(-6, 120, 12), 60);
    expect(movementValue(5, 100, 1), 500);
  });

  List<ExpiryClaim> build(List<StockMovement> rows) =>
      buildClaims(rows, factorOf: (_) => 1, nameOf: (_) => 'Doodh');

  test('pending claim: katoti aur milna', () {
    final c = build([_mv(MovementType.damage, -10, 'claim:a1', claimNote('Nestle', 10))]).single;
    expect(c.settled, isFalse);
    expect(c.value, 1200);
    expect(c.deduction, 120);
    expect(c.expected, 1080);
    expect(c.loss, 120); // andaza
    expect(c.supplier, 'Nestle');
  });

  test('maal wapas: nuqsan = qeemat - wapas maal', () {
    final c = build([
      _mv(MovementType.damage, -10, 'claim:a1', claimNote('Nestle', 10)),
      _mv(MovementType.adjustment, 9, 'claim-settle:a1', settleNote(goodsQty: 9), at: 2000),
    ]).single;
    expect(c.settled, isTrue);
    expect(c.goodsBackQty, 9);
    expect(c.loss, 120);
  });

  test('paise mile / kuch nahi mila', () {
    final cs = build([
      _mv(MovementType.damage, -10, 'claim:a1', claimNote('A', 10), at: 1),
      _mv(MovementType.adjustment, 0, 'claim-settle:a1', settleNote(cash: 1000), at: 5),
      _mv(MovementType.damage, -2, 'claim:b2', claimNote('B', 0), at: 3),
      _mv(MovementType.adjustment, 0, 'claim-settle:b2', settleNote(writeOff: true), at: 6),
    ]);
    expect(cs.first.id, 'b2'); // naya pehle
    expect(cs.first.loss, 240);
    expect(cs.first.writtenOff, isTrue);
    expect(cs.last.cashBack, 1000);
    expect(cs.last.loss, 200);
  });

  test('aam damage / doosri rows claim nahi', () {
    expect(build([_mv(MovementType.damage, -1, '', 'toot gaya'), _mv(MovementType.sale, -1, 'INV1', '')]), isEmpty);
  });
}
