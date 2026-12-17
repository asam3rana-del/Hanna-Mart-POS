import 'package:ah_developer_kiryana_store/services/error_log.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('line: waqt | jagah | ghalti (lambi kat-ti, ek line)', () {
    final s = ErrorLog.formatEntry('auto backup', Exception('disk\nfull'), null, DateTime(2026, 12, 1, 23, 5));
    expect(s, '01/12 23:05 | auto backup | Exception: disk full');
    final long = ErrorLog.formatEntry('x', 'a' * 1000, null, DateTime(2026, 1, 1));
    expect(long.length, lessThan(400));
  });

  test('wahi ghalti dobara upar nahi; zyada se zyada max', () {
    var l = <String>[];
    l = ErrorLog.addEntry(l, '01/12 10:00 | backup | fail');
    l = ErrorLog.addEntry(l, '01/12 10:15 | backup | fail'); // sirf waqt alag
    expect(l, hasLength(1));
    l = ErrorLog.addEntry(l, '01/12 10:30 | sync | x');
    expect(l.first, contains('sync'));
    for (var i = 0; i < 50; i++) {
      l = ErrorLog.addEntry(l, '01/12 11:00 | n$i | y', max: 5);
    }
    expect(l, hasLength(5));
  });

  test('note => entries; clear', () async {
    SharedPreferences.setMockInitialValues({});
    ErrorLog.note('PC backup copy', StateError('D: bhari'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final e = await ErrorLog.entries();
    expect(e.single, contains('PC backup copy'));
    await ErrorLog.clear();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await ErrorLog.entries(), isEmpty);
  });
}
