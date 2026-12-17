import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/models/party.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Party edit purani copy se BAQAYA na bigare (beech mein sale / sync ho chuki ho).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final now = DateTime(2026, 12, 5).millisecondsSinceEpoch;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_party_edit_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    Session.username = 'edit-test-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  test('customer edit: naam/phone badle, baqaya DB wala hi rahe', () async {
    final id = await db.insert('customers', {
      'name': 'Ali', 'phone': '', 'creditLimit': 0.0, 'openingBalance': 0.0, 'balance': 1000.0,
      'updatedAt': now, 'dirty': 1,
    });
    final stale = Customer.fromMap((await db.query('customers', where: 'id = ?', whereArgs: [id])).single);
    // Dialog khula hai; isi dauran sale ho gayi => baqaya 3000.
    await db.update('customers', {'balance': 3000.0}, where: 'id = ?', whereArgs: [id]);

    final r = await PartyRepository.instance.editCustomer(stale,
        name: 'Ali Khan', phone: '0300', creditLimit: 5000, openingBalance: 0);
    expect(r, SavePartyResult.success);
    final row = (await db.query('customers', where: 'id = ?', whereArgs: [id])).single;
    expect(row['name'], 'Ali Khan');
    expect(row['phone'], '0300');
    expect(row['creditLimit'], 5000.0);
    expect(row['balance'], 3000.0); // purana 1000 wapas NAHI
  });

  test('supplier edit: baqaya DB wala hi rahe', () async {
    final id = await db.insert('suppliers',
        {'name': 'Nestle', 'phone': '', 'openingBalance': 0.0, 'balance': 500.0, 'updatedAt': now, 'dirty': 1});
    final stale = Supplier.fromMap((await db.query('suppliers', where: 'id = ?', whereArgs: [id])).single);
    await db.update('suppliers', {'balance': 2500.0}, where: 'id = ?', whereArgs: [id]);

    await PartyRepository.instance.editSupplier(stale, name: 'Nestle PK', phone: '042', openingBalance: 0);
    final row = (await db.query('suppliers', where: 'id = ?', whereArgs: [id])).single;
    expect(row['name'], 'Nestle PK');
    expect(row['balance'], 2500.0);
  });
}
