import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/models/sub_accounts.dart';

void main() {
  test('band / chalu / naam', () {
    expect(subAccountsOn(''), isFalse);
    expect(subAccountsOn('[]'), isTrue);
    expect(subAccountNames('[]'), isEmpty);
    expect(subAccountNames('ghalat'), isEmpty);
    expect(setSubAccountsOn('', true), '[]');
    expect(setSubAccountsOn('["A"]', true), '["A"]');
    expect(setSubAccountsOn('["A"]', false), '');
  });

  test('naya naam upar, dohra nahi', () {
    var r = addSubAccount('', 'Ahmed  Shadi');
    r = addSubAccount(r, 'Bilal Walima');
    r = addSubAccount(r, ' ahmed shadi ');
    expect(subAccountNames(r), ['ahmed shadi', 'Bilal Walima']);
    expect(subAccountNames(removeSubAccount(r, 'BILAL WALIMA')), ['ahmed shadi']);
  });

  test('mehfooz + bills ke naam', () {
    expect(mergeNames(['Ahmed Shadi'], ['ahmed shadi', 'Masjid']), ['Ahmed Shadi', 'Masjid']);
  });
}
