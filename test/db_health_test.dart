import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/db_health.dart';

/// Database ki sehat (PRAGMA quick_check) — nateeja samajhna PURE, aur asal naye DB par "ok".
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('interpretQuickCheck', () {
    test('sirf "ok" => sehatmand', () {
      expect(interpretQuickCheck([
        {'quick_check': 'ok'}
      ]).ok, isTrue);
      expect(interpretQuickCheck([
        {'quick_check': 'OK'}
      ]).ok, isTrue);
    });

    test('kharabi ki lines => ok nahi, pehli 5 lines', () {
      final r = interpretQuickCheck([
        for (var i = 0; i < 8; i++) {'quick_check': 'row $i missing from index idx_x'}
      ]);
      expect(r.ok, isFalse);
      expect(r.problems.length, 5);
      expect(r.problems.first, contains('row 0'));
    });

    test('khali jawab => ok nahi (jhoota "theek" nahi)', () {
      final r = interpretQuickCheck(const []);
      expect(r.ok, isFalse);
      expect(r.problems, isNotEmpty);
    });
  });

  test('naya database: quick_check ok (aur ek session mein dobara nahi chalta)', () async {
    SharedPreferences.setMockInitialValues({});
    final tempDir = await Directory.systemTemp.createTemp('ah_db_health_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    await AppDatabase.instance.database;
    DbHealth.last = null;
    final r = await DbHealth.check();
    expect(r.ok, isTrue, reason: r.problems.join(' | '));
    expect(identical(await DbHealth.check(), r), isTrue);
    DbHealth.last = null;
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });
}
