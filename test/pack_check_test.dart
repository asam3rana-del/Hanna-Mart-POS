import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/models/pack_check.dart';

PackLine _l(int id, String code, double qty, {double later = 0}) =>
    PackLine(id: id, barcode: code, name: 'Item$id', qty: qty, unit: 'Pcs', laterQty: later);

void main() {
  test('tick / untick / toggle aur ginti', () {
    final s = PackState([_l(1, 'A', 2), _l(2, 'B', 1)]);
    expect(s.doneCount, 0);
    expect(s.allDone, isFalse);
    s.tick(1);
    expect(s.isDone(s.lines[0]), isTrue);
    expect(s.remaining.map((l) => l.id), [2]);
    s.toggle(1);
    expect(s.isDone(s.lines[0]), isFalse);
    s.toggle(1);
    s.tick(2);
    expect(s.allDone, isTrue);
  });

  test('scan: ginta hai, line poori, bill mein nahi, ziada', () {
    final s = PackState([_l(1, 'A', 2), _l(2, 'B', 1)]);
    expect(s.scan('A').outcome, PackScan.counted);
    expect(s.packedOf(s.lines[0]), 1);
    expect(s.scan('A').outcome, PackScan.lineDone);
    expect(s.scan('A').outcome, PackScan.extra);
    expect(s.scan('ZZZ').outcome, PackScan.notInBill);
    expect(s.scan('B').outcome, PackScan.lineDone);
    expect(s.allDone, isTrue);
  });

  test('ek hi item ki do lines: pehli bhar kar doosri', () {
    final s = PackState([_l(1, 'A', 1), _l(2, 'A', 1)]);
    expect(s.scan('A').line!.id, 1);
    expect(s.scan('A').line!.id, 2);
    expect(s.scan('A').outcome, PackScan.extra);
  });

  test('baad mein dena: pack sirf baqi; sab baad mein => khud "ho gaya"', () {
    final s = PackState([_l(1, 'A', 5, later: 2), _l(2, 'B', 3, later: 3)]);
    expect(s.lines[0].toPack, 3);
    expect(s.isDone(s.lines[1]), isTrue);
    s.tick(1);
    expect(s.allDone, isTrue);
    // Baad wala badla => ginti nayi had tak
    s.setLater(1, 4);
    expect(s.lines[0].toPack, 1);
    expect(s.packedOf(s.lines[0]), 1);
    s.setLater(1, 0);
    expect(s.isDone(s.lines[0]), isFalse);
  });

  test('clampLater: 0 se qty tak', () {
    expect(clampLater(-1, 5), 0);
    expect(clampLater(double.nan, 5), 0);
    expect(clampLater(7, 5), 5);
    expect(clampLater(2.5, 5), 2.5);
  });
}
