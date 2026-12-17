import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Khata adjustment (bina cash) asal DB par.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final now = DateTime(2026, 12, 1).millisecondsSinceEpoch;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_party_adjust_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    Session.username = 'adjust-test-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  Future<int> supplier() => db.insert('suppliers',
      {'name': 'Nestle', 'phone': '', 'openingBalance': 0.0, 'balance': 0.0, 'updatedAt': now, 'dirty': 1});
  Future<int> customer() => db.insert('customers', {
        'name': 'Ali',
        'phone': '',
        'creditLimit': 0.0,
        'openingBalance': 0.0,
        'balance': 0.0,
        'stuckBalance': 0.0,
        'updatedAt': now,
        'dirty': 1,
      });
  Future<double> stored(String table, int id) async =>
      ((await db.query(table, where: 'id = ?', whereArgs: [id])).first['balance'] as num).toDouble();

  test('supplier ka dena kam (claim katoti) — galla / bank nahi chhuta, live == stored', () async {
    final id = await supplier();
    await PaymentRepository.instance.saveAdjustment(isCustomer: false, partyId: id, amount: 540, note: 'Expiry claim');
    expect(await PartyRepository.instance.liveSupplierBalance(id), -540);
    expect(await stored('suppliers', id), -540);
    expect(await db.query('cash_transactions'), isEmpty);
    expect(await PaymentRepository.instance.report(), isEmpty); // Payments Report mein nahi
    final row = (await db.query('payments')).single;
    expect(row['method'], adjustmentMethod);
    expect((row['reference'] as String).startsWith('manual-adj-'), isTrue); // orphan cleanup se mehfooz
  });

  test('customer ka baqaya barhana (manfi) aur delete se wapas', () async {
    final id = await customer();
    await PaymentRepository.instance.saveAdjustment(isCustomer: true, partyId: id, amount: -300, note: 'purana hisaab');
    expect(await PartyRepository.instance.liveCustomerBalance(id), 300);
    expect(await stored('customers', id), 300);

    final pay = Payment.fromMap((await db.query('payments')).single);
    await PaymentRepository.instance.delete(payment: pay, isCustomer: true);
    expect(await PartyRepository.instance.liveCustomerBalance(id), 0);
    expect(await stored('customers', id), 0);
  });

  test('0 / NaN / non-admin rad', () async {
    final id = await customer();
    await expectLater(
        PaymentRepository.instance.saveAdjustment(isCustomer: true, partyId: id, amount: 0, note: ''), throwsArgumentError);
    await expectLater(PaymentRepository.instance.saveAdjustment(isCustomer: true, partyId: id, amount: double.nan, note: ''),
        throwsArgumentError);
    Session.role = 'cashier';
    await expectLater(
        PaymentRepository.instance.saveAdjustment(isCustomer: true, partyId: id, amount: 10, note: ''), throwsStateError);
    expect(await db.query('payments'), isEmpty);
  });
}
