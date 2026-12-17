import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/utils/money_format.dart';

void main() {
  test('Rs 1,210 format', () {
    expect(rsText(0), 'Rs 0');
    expect(rsText(999), 'Rs 999');
    expect(rsText(1210), 'Rs 1,210');
    expect(rsText(1234.5), 'Rs 1,235');
    expect(rsText(6401791), 'Rs 6,401,791');
    expect(rsText(-35445), 'Rs -35,445');
    expect(groupedInt(1000000), '1,000,000');
  });
}
