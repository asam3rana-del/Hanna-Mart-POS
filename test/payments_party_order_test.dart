import 'package:ah_developer_kiryana_store/screens/payments_screen.dart' show sortPartiesByDue;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('baqaya bara pehle, barabar ho to naam se', () {
    final r = sortPartiesByDue([('a', 500.0, 'Zahid'), ('b', 9000.0, 'Bilal'), ('c', 500.0, 'Asif'), ('d', 0.0, 'Ali')]);
    expect(r, ['b', 'c', 'a', 'd']);
  });
}
