import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/screens/galla_screen.dart';

void main() {
  test('Galla tabs: cash ijazat => teeno; warna sirf Day book', () {
    expect(GallaScreen.visibleTabs(canCash: true), [GallaTab.cash, GallaTab.register, GallaTab.dayBook]);
    expect(GallaScreen.visibleTabs(canCash: false), [GallaTab.dayBook]);
  });
}
