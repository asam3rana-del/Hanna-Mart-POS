import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/db/supplier_performance_repository.dart';

PerfLine _l(int sid, String bill, int at, String code, double cost, {double factor = 1}) =>
    PerfLine(supplierId: sid, billNo: bill, at: at, barcode: code, name: code, unitCost: cost, factor: factor);

void main() {
  final sups = {1: ('Ali Traders', 5000.0), 2: ('Bilal & Sons', 0.0), 3: ('Koi nahi', 0.0)};

  test('khareed, bills, ausat, wapsi %, aakhri khareed; ziada khareed pehle; jis se kuch nahi liya wo nahi', () {
    final r = buildSupplierPerformance(
      suppliers: sups,
      bills: const [
        PerfBill(supplierId: 1, billNo: 'P1', total: 1000, at: 10),
        PerfBill(supplierId: 1, billNo: 'P2', total: 3000, at: 30),
        PerfBill(supplierId: 2, billNo: 'P3', total: 500, at: 20, fullyReturned: true),
      ],
      lines: const [],
      returns: const {'P2': 200},
    );
    expect(r.map((s) => s.name), ['Ali Traders', 'Bilal & Sons']);
    final ali = r.first;
    expect(ali.bills, 2);
    expect(ali.purchased, 4000);
    expect(ali.avgBill, 2000);
    expect(ali.returned, 200);
    expect(ali.returnPct, closeTo(5, 0.001));
    expect(ali.lastPurchaseAt, 30);
    expect(ali.balance, 5000);
    // Poora bill wapas, returns rows nahi => poora gina
    expect(r.last.returnPct, closeTo(100, 0.001));
  });

  test('rate ka rujhan: har item pehli -> aakhri, chhoti unit par; ek hi dafa liya => null', () {
    final r = buildSupplierPerformance(
      suppliers: sups,
      bills: const [PerfBill(supplierId: 1, billNo: 'P1', total: 1, at: 1)],
      lines: [
        _l(1, 'P1', 1, 'A', 100),
        _l(1, 'P2', 5, 'A', 110), // +10%
        _l(1, 'P1', 1, 'B', 1200, factor: 12), // 100 / pcs
        _l(1, 'P2', 5, 'B', 95), // pcs par 95 => -5%
        _l(1, 'P2', 5, 'C', 50), // sirf ek dafa
      ],
      returns: const {},
    );
    expect(r.single.items, 3);
    expect(r.single.rateChangePct, closeTo(2.5, 0.001)); // (10 + -5) / 2
    final once = buildSupplierPerformance(
      suppliers: sups,
      bills: const [PerfBill(supplierId: 1, billNo: 'P1', total: 1, at: 1)],
      lines: [_l(1, 'P1', 1, 'A', 100)],
      returns: const {},
    );
    expect(once.single.rateChangePct, isNull);
  });

  test('sasta: 2+ suppliers wale items par aakhri rate; 0.5% ke andar dono saste', () {
    final r = buildSupplierPerformance(
      suppliers: sups,
      bills: const [
        PerfBill(supplierId: 1, billNo: 'P1', total: 10, at: 1),
        PerfBill(supplierId: 2, billNo: 'P2', total: 5, at: 2),
      ],
      lines: [
        _l(1, 'P1', 1, 'A', 100),
        _l(2, 'P2', 2, 'A', 90), // A: Bilal sasta
        _l(1, 'P1', 1, 'B', 50),
        _l(2, 'P2', 2, 'B', 50.2), // B: 0.4% farq => dono saste
        _l(1, 'P1', 1, 'C', 10), // C sirf Ali se => muqabla nahi
        _l(1, 'P9', 9, 'A', 80), // Ali ka AAKHRI rate A par 80 => ab Ali sasta
      ],
      returns: const {},
    );
    final ali = r.firstWhere((s) => s.id == 1);
    final bilal = r.firstWhere((s) => s.id == 2);
    expect(ali.compared, 2);
    expect(ali.cheapest, 2);
    expect(bilal.compared, 2);
    expect(bilal.cheapest, 1);
  });
}
