import 'package:ah_developer_kiryana_store/utils/bill_doc.dart';
import 'package:ah_developer_kiryana_store/utils/receipt_lines.dart';
import 'package:ah_developer_kiryana_store/utils/slip_pdf_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Baad mein dena" bill par: WhatsApp text, thermal receipt, PDF — raqam par koi asar nahi.
void main() {
  final base = BillDoc(
    isPurchase: false,
    ref: 'INV-9',
    date: DateTime(2026, 12, 6),
    partyName: 'Ali',
    items: const [BillItem(name: 'Water', qty: 6, unit: 'Bottle', rate: 50, amount: 300)],
    subtotal: 300,
    discount: 0,
    total: 300,
    paid: 300,
  );
  final doc = base.copyWith(later: const [BillLater(name: 'Water', qty: 4, unit: 'Bottle')]);

  test('copyWith later rakhta hai, baqi sab wahi; raqam same', () {
    expect(doc.later.single.qty, 4);
    expect(doc.total, base.total);
    expect(doc.balance, base.balance);
    expect(doc.copyWith(shopName: 'X').later, hasLength(1));
  });

  test('text: BAAD MEIN DENA hissa; na ho to nahi', () {
    final t = doc.toText();
    expect(t, contains('BAAD MEIN DENA'));
    expect(RegExp(r'\* Water\s+4 Bottle').hasMatch(t), isTrue);
    expect(base.toText(), isNot(contains('BAAD MEIN DENA')));
    for (final line in t.split('\n')) {
      expect(line.length, lessThanOrEqualTo(32), reason: line);
    }
  });

  test('thermal receipt footer', () {
    final f = receiptFooter(doc);
    expect(f.whereType<RlCenter>().map((l) => l.text), contains('BAAD MEIN DENA (abhi nahi diya)'));
    expect(f.whereType<RlTwoCol>().map((l) => '${l.left}=${l.right}'), contains('* Water=4 Bottle'));
    expect(receiptFooter(base).whereType<RlCenter>().map((l) => l.text), isNot(contains('BAAD MEIN DENA (abhi nahi diya)')));
  });

  test('PDF: alag table', () {
    final d = billDocSlipData(doc);
    expect(d.blocks, hasLength(2));
    expect(d.blocks.last.heading, contains('Baad mein dena'));
    expect(d.blocks.last.rows.single, ['Water', '4 Bottle']);
    expect(billDocSlipData(base).blocks, hasLength(1));
  });
}
