import 'package:ah_developer_kiryana_store/services/extra_tools.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pehli dafa ka faisla: purani dukaan sab ON; nayi sirf data wale', () {
    final old = ExtraTools.firstDefaults(existingShop: true, withData: {});
    expect(old.values.every((v) => v), isTrue);
    final fresh = ExtraTools.firstDefaults(existingShop: false, withData: {ExtraTool.zakat});
    expect(fresh[ExtraTool.zakat], isTrue);
    expect(fresh[ExtraTool.workers], isFalse);
    expect(fresh[ExtraTool.amanat], isFalse);
  });

  test('pehle se faisla ho chuka (decided) => sab ON default, DB nahi chhuta', () async {
    SharedPreferences.setMockInitialValues({'extra_tools_decided': true});
    await ExtraTools.load();
    for (final t in ExtraTools.offered) {
      expect(ExtraTools.on(t), isTrue, reason: t.name);
    }
  });

  test('Dec 17: Amanat / Qarz hata diya — hamesha OFF, list mein bhi nahi', () async {
    SharedPreferences.setMockInitialValues({'extra_tools_decided': true, 'extra_tool_amanat': true});
    await ExtraTools.load();
    expect(ExtraTools.on(ExtraTool.amanat), isFalse);
    expect(ExtraTools.offered, isNot(contains(ExtraTool.amanat)));
  });

  test('OFF yaad rehta hai, revision badhta hai', () async {
    SharedPreferences.setMockInitialValues({'extra_tools_decided': true});
    await ExtraTools.load();
    final r = ExtraTools.revision.value;
    await ExtraTools.set(ExtraTool.zakat, false);
    expect(ExtraTools.on(ExtraTool.zakat), isFalse);
    expect(ExtraTools.revision.value, r + 1);
    ExtraTools.resetForTest();
    await ExtraTools.load();
    expect(ExtraTools.on(ExtraTool.zakat), isFalse);
    expect(ExtraTools.on(ExtraTool.workers), isTrue);
  });
}
