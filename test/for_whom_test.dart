import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/db/for_whom_repository.dart';
import 'package:ah_developer_kiryana_store/models/sale.dart';

void main() {
  const b1 = ForWhomBill('S1', 45000, 45000, 1);
  const b2 = ForWhomBill('S2', 30000, 10000, 2);
  const b3 = ForWhomBill('S3', 8000, 0, 3);
  const b4 = ForWhomBill('S4', 5000, 0, 4);

  test('naam-war jama: chhote-bare harf / space ka farq nahi, baqi wale upar', () {
    final rows = groupForWhom([
      ('Ahmed Shadi', b1),
      ('Bilal Walima', b2),
      ('  bilal  walima ', b4),
      ('Masjid Dawat', b3),
      ('', const ForWhomBill('S9', 100, 0, 9)), // khud ka — shamil nahi
    ]);
    expect(rows.map((r) => r.name), ['Bilal Walima', 'Masjid Dawat', 'Ahmed Shadi']);
    final bilal = rows.first;
    expect(bilal.bills.map((b) => b.invoice), ['S2', 'S4']);
    expect(bilal.billed, 35000);
    expect(bilal.paid, 10000);
    expect(bilal.due, 25000);
    expect(rows.last.clear, isTrue);
  });

  test('wasooli naam ke bills par, purane pehle; zaid raqam general', () {
    final (shares, left) = allocateToBills([b4, b2], 27000);
    expect(shares.map((e) => '${e.key}=${e.value}'), ['S2=20000.0', 'S4=5000.0']);
    expect(left, 2000);
    final (s2, l2) = allocateToBills([b2], 5000);
    expect(s2.single.value, 5000);
    expect(l2, 0);
  });

  test('WhatsApp hisaab', () {
    final rows = groupForWhom([('Ahmed Shadi', b1), ('Bilal Walima', b2)]);
    final t = forWhomStatementText('Rafiq Cook', rows, shop: 'Ibtisam Traders', nowMillis: DateTime(2026, 12, 5).millisecondsSinceEpoch);
    expect(t, contains('Rafiq Cook'));
    expect(t, contains('✅ Ahmed Shadi'));
    expect(t, contains('Bilal Walima: bill Rs 30000, mila Rs 10000, *baqi Rs 20000*'));
    expect(t, contains('*Rs 20000*'));
  });

  test('Sale map mein forWhom aata jata hai; purana row (bina field) => khali', () {
    const s = Sale(
        invoice: 'X', subtotal: 1, discount: 0, tax: 0, total: 1, paid: 0, paymentMethod: 'cash', createdAt: 1, forWhom: 'Ahmed');
    expect(Sale.fromMap(s.toMap()).forWhom, 'Ahmed');
    expect(Sale.fromMap(s.toMap()..remove('forWhom')).forWhom, '');
  });

  test('naam-war wasooli raseed', () {
    final after = groupForWhom([
      ('Bilal Walima', const ForWhomBill('S2', 30000, 20000, 2)),
      ('Masjid Dawat', const ForWhomBill('S3', 8000, 0, 3)),
      ('Ahmed Shadi', const ForWhomBill('S1', 45000, 45000, 1)),
    ]);
    final t = forWhomReceiptText(
        customer: 'Rafiq Cook', name: 'bilal walima', received: 10000, rowsAfter: after,
        nowMillis: DateTime(2026, 12, 5).millisecondsSinceEpoch);
    expect(t, contains('Rafiq Cook — *bilal walima*'));
    expect(t, contains('Mila: *Rs 10000*'));
    expect(t, contains('ab baqi: *Rs 10000*'));
    expect(t, contains('• Masjid Dawat: Rs 8000'));
    expect(t, isNot(contains('Ahmed'))); // saaf wale nahi
    expect(t, contains('Kul baqi (naam-war): *Rs 18000*'));

    final done = forWhomReceiptText(
        customer: 'Rafiq Cook', name: 'Ahmed Shadi', received: 5000, rowsAfter: [after.last]);
    expect(done, contains('Ahmed Shadi ka hisaab saaf'));
  });
}
