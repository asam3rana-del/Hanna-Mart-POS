import 'package:ah_developer_kiryana_store/utils/bill_doc.dart';
import 'package:ah_developer_kiryana_store/utils/receipt_lines.dart';
import 'package:ah_developer_kiryana_store/utils/slip_pdf_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// Wapsi wala bill print: poora bill, neeche wapsi minus, baqaya net par.
void main() {
  final doc = BillDoc(
    isPurchase: false,
    ref: 'INV-1',
    date: DateTime(2026, 12, 2),
    partyName: 'Istikhar',
    items: const [
      BillItem(name: 'Water', qty: 12, unit: 'Bottle', rate: 40, amount: 480),
      BillItem(name: 'Coke', qty: 2, unit: 'Pet', rate: 1030, amount: 2060),
    ],
    subtotal: 2540,
    discount: 0,
    total: 2540,
    paid: 1000,
    returns: const [
      BillReturn(name: 'Water', qty: 10, unit: 'Bottle', amount: 400),
      BillReturn(name: 'Coke', qty: 1, unit: 'Pet', amount: 1030),
    ],
  );

  test('net aur baqaya wapsi ke baad', () {
    expect(doc.returnedTotal, 1430);
    expect(doc.netTotal, 1110);
    expect(doc.balance, 110);
  });

  test('text: Bill, Return lines, NET BILL, DUE net par', () {
    final t = doc.toText();
    expect(t, contains('12 Bottle'));
    expect(t, contains('Return: Water 10 Bottle'));
    expect(t, contains('-400'));
    expect(t, contains('NET BILL'));
    expect(t, contains('1110'));
    expect(t, isNot(contains('TOTAL ')));
    expect(RegExp(r'DUE\s+110').hasMatch(t), isTrue);
  });

  test('thermal receipt footer', () {
    final f = receiptFooter(doc).whereType<RlTwoCol>().map((l) => '${l.left}=${l.right}').toList();
    expect(f, contains('Bill=2540'));
    expect(f, contains('Return: Water 10 Bottle=-400'));
    expect(f, contains('NET BILL=1110'));
    expect(f, contains('DUE=110'));
  });

  test('PDF slip', () {
    final lines = billDocSlipData(doc).blocks.first.lines.map((k) => k.label).toList();
    expect(lines, containsAllInOrder(['Bill', 'Return: Water 10 Bottle', 'Return: Coke 1 Pet', 'Net bill', 'Paid', 'Balance Due']));
  });

  test('wapsi nahi => pehle jaisa TOTAL', () {
    final plain = BillDoc(
        isPurchase: false, ref: 'X', date: DateTime(2026), items: const [], subtotal: 100, discount: 0, total: 100, paid: 40);
    expect(plain.balance, 60);
    expect(plain.toText(), contains('TOTAL'));
  });
}
