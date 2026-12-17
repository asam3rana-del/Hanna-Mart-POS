import 'package:flutter_test/flutter_test.dart';
import 'package:ah_developer_kiryana_store/utils/bill_text.dart';

void main() {
  test('sale bill text shows Prev/Net balance only when netBalance given', () {
    String build({double? net}) => buildSaleBillText(
          shopName: 'Shop',
          invoice: 'INV1',
          date: DateTime(2026, 9, 26),
          customer: 'Ali',
          lines: const [],
          subtotal: 4160,
          discount: 0,
          total: 4160,
          paid: 260,
          netBalance: net,
        );
    expect(build(), isNot(contains('Prev Balance')));
    // Prev = net - due: bill ke waqt 0 tha, due 3900 => Net 3900.
    final t = build(net: 3900);
    expect(t, contains('Prev Balance'));
    expect(RegExp(r'Prev Balance\s+0').hasMatch(t), isTrue);
    expect(RegExp(r'Net Balance\s+3900').hasMatch(t), isTrue);
  });

  test('premium text: ✦ dukaan ✦, SALE INVOICE, ═ patti mein TOTAL, har line 32 se chhoti', () {
    final t = buildSaleBillText(
      shopName: 'Shop',
      shopPhone: '0300',
      invoice: 'INV1',
      date: DateTime(2026, 12, 6),
      customer: 'Ali',
      lines: const [],
      subtotal: 1000,
      discount: 0,
      total: 1000,
      paid: 1000,
    );
    expect(t, contains('✦ Shop ✦'));
    expect(t, contains('SALE INVOICE'));
    expect(t, contains('═' * 32));
    expect(RegExp(r'═{32}\nTOTAL\s+Rs 1000\n═{32}').hasMatch(t), isTrue);
    for (final line in t.split('\n')) {
      expect(line.length, lessThanOrEqualTo(32), reason: line);
    }
  });
}
