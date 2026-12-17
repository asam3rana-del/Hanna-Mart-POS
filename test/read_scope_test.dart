import 'package:flutter_test/flutter_test.dart';

import 'package:ah_developer_kiryana_store/db/read_scope.dart';

void main() {
  test('daur ke andar ek dafa; bahar har dafa; nested wahi daur; khatam => naya', () async {
    var calls = 0;
    Future<int> compute() async => ++calls;

    expect(await ReadScope.memo('k', compute), 1);
    expect(await ReadScope.memo('k', compute), 2, reason: 'daur ke bahar har dafa hisaab');
    expect(ReadScope.active, isFalse);

    await ReadScope.run(() async {
      expect(ReadScope.active, isTrue);
      final r = await Future.wait([ReadScope.memo('k', compute), ReadScope.memo('k', compute)]);
      expect(r, [3, 3], reason: 'sath sath bhi ek hi hisaab');
      await ReadScope.run(() async => expect(await ReadScope.memo('k', compute), 3));
      expect(await ReadScope.memo('other', compute), 4);
    });
    expect(await ReadScope.memo('k', compute), 5, reason: 'daur khatam => yaad khatam');
  });
}
