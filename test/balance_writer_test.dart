import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/balance_audit_repository.dart';
import 'package:ah_developer_kiryana_store/db/balance_writer.dart';

/// Hisaab ka EK darwaza (Dec 2026): customer / supplier ka balance sirf BalanceWriter se.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('pehra: lib mein BalanceWriter ke ilawa kahin "SET balance" nahi', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('balance_writer.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (RegExp(r'SET\s+balance\b', caseSensitive: false).hasMatch(lines[i])) hits.add('${f.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty, reason: 'Balance sirf BalanceWriter.add se badle: ${hits.join(', ')}');
  });

  group('BalanceWriter.add', () {
    late Directory tempDir;
    late Database db;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('ah_balance_writer_');
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath(tempDir.path);
      db = await AppDatabase.instance.database;
      await db.insert('customers', {'id': 1, 'name': 'Ali', 'balance': 100.0, 'updatedAt': 5, 'dirty': 0});
      await db.insert('suppliers', {'id': 2, 'name': 'Bilal', 'balance': 50.0, 'updatedAt': 5, 'dirty': 0});
    });

    tearDown(() async {
      await AppDatabase.instance.close();
      await tempDir.delete(recursive: true);
    });

    Future<Map<String, Object?>> row(String t, int id) async =>
        (await db.query(t, where: 'id = ?', whereArgs: [id])).single;

    Future<int> balanceOps() async =>
        (await db.query('sync_queue', where: "operation = 'increment_balance'")).length;

    test('raqam bilkul wahi jama (customer + supplier), dirty = 1, sync delta queue mein', () async {
      await BalanceWriter.add(db, customer: true, partyId: 1, delta: 25.5);
      await BalanceWriter.add(db, customer: true, partyId: 1, delta: -10);
      await BalanceWriter.add(db, customer: false, partyId: 2, delta: 7.25);
      expect((await row('customers', 1))['balance'], 115.5);
      expect((await row('customers', 1))['dirty'], 1);
      expect((await row('suppliers', 2))['balance'], 57.25);
      expect(await balanceOps(), 3);
    });

    test('updatedAt sirf jab touchAt diya (pehle jaisa)', () async {
      await BalanceWriter.add(db, customer: true, partyId: 1, delta: 1);
      expect((await row('customers', 1))['updatedAt'], 5);
      await BalanceWriter.add(db, customer: true, partyId: 1, delta: 1, touchAt: 999);
      expect((await row('customers', 1))['updatedAt'], 999);
    });

    test('sync: false => sirf local (purana addBalance)', () async {
      await BalanceWriter.add(db, customer: true, partyId: 1, delta: 5, sync: false);
      expect((await row('customers', 1))['balance'], 105.0);
      expect(await balanceOps(), 0);
    });

    test('audit trail: har tabdeeli ki line (wajah, bill, baad ka balance); naya upar', () async {
      await BalanceWriter.add(db,
          customer: true, partyId: 1, delta: 40, touchAt: 1000, reason: BalanceReason.sale, reference: 'INV-7');
      await BalanceWriter.add(db,
          customer: true, partyId: 1, delta: -15, touchAt: 2000, reason: BalanceReason.payment, reference: 'PAY-1');
      await BalanceWriter.add(db, customer: false, partyId: 2, delta: 5, touchAt: 1500, reason: BalanceReason.purchase);
      final rows = await BalanceAuditRepository.instance.forParty(customer: true, partyId: 1);
      expect(rows.map((r) => (r.reason, r.reference, r.delta, r.balanceAfter)), [
        (BalanceReason.payment, 'PAY-1', -15.0, 125.0),
        (BalanceReason.sale, 'INV-7', 40.0, 140.0),
      ]);
      expect((await BalanceAuditRepository.instance.forParty(customer: false, partyId: 2)).single.balanceAfter, 55.0);
      expect(BalanceReason.label(BalanceReason.sale), isNotEmpty);
    });

    test('audit table mein masla => paise ka kaam phir bhi hota hai', () async {
      await db.execute('DROP TABLE balance_audit');
      await BalanceWriter.add(db, customer: true, partyId: 1, delta: 10, reason: BalanceReason.sale);
      expect((await row('customers', 1))['balance'], 110.0);
    });

    test('NaN / infinity => ruk jata hai, khata kharab NAHI hota (transaction bhi wapas)', () async {
      for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
        await expectLater(
          db.transaction((txn) async {
            await txn.insert('payments', {
              'reference': 'X$bad', 'partyType': 'customer', 'partyId': 1, 'amount': 1.0, 'method': 'cash', 'createdAt': 1,
            });
            await BalanceWriter.add(txn, customer: true, partyId: 1, delta: bad);
          }),
          throwsA(isA<StateError>()),
        );
      }
      expect((await row('customers', 1))['balance'], 100.0);
      expect(await db.query('payments'), isEmpty);
      expect(await balanceOps(), 0);
    });
  });
}
