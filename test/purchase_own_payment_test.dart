import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_repository.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Purchase bill ki APNI payment row (reference == billNo, billReference khali) ko Payments se badalna / mitana:
/// supplier ka balance aur bill ka `paid` saath badlein => khata == balance (fuzz test, seed 29/47/83, Dec 2026).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_own_pay_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    Session.username = 'own-pay-admin';
    Session.role = 'admin';
    await db.insert('suppliers', {
      'name': 'Bashir', 'phone': '', 'openingBalance': 0.0, 'balance': 0.0, 'updatedAt': 0, 'dirty': 1,
    });
    await db.insert(
        'products',
        Product(barcode: 'rice', name: 'RICE', category: 'General', unit: 'pcs', cost: 40, salePrice: 60, stock: 0)
            .toMap());
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  Future<Payment> ownRow() async {
    final bill = (await db.query('purchases')).single['billNo'] as String;
    return Payment.fromMap((await db.query('payments', where: 'reference = ?', whereArgs: [bill])).single);
  }

  Future<(double, double)> state() async {
    final bal = ((await db.query('suppliers')).single['balance'] as num).toDouble();
    final paid = ((await db.query('purchases')).single['paid'] as num).toDouble();
    return (bal, paid);
  }

  Future<void> expectInSync() async {
    final r = await PartyRepository.instance.recalculateBalances(dryRun: true);
    expect((r.customersFixed, r.suppliersFixed), (0, 0), reason: 'balance != khata');
  }

  Future<void> buy() => PurchaseRepository.instance.savePurchase(
        supplierName: 'Bashir',
        lines: [PurchaseLine(itemName: 'X', barcode: 'rice', qty: 10, unit: 'pcs', rate: 100, amount: 1000)],
        amountPaid: 600,
        purchaseDateMillis: DateTime(2026, 12, 1).millisecondsSinceEpoch,
      );

  test('apni row ki raqam badli => bill paid bhi badla, khata == balance', () async {
    await buy();
    expect(await state(), (400.0, 600.0));
    final p = await ownRow();
    expect(p.billReference, '');
    await PaymentRepository.instance.update(
        original: p, isCustomer: false, partyName: 'Bashir', newAmount: 500, newMethod: 'Cash', newNote: '',
        newDateMillis: p.createdAt, newBillRef: p.billReference);
    expect(await state(), (500.0, 500.0));
    await expectInSync();
  });

  test('apni row bill ke baaqi se ziada nahi ho sakti', () async {
    await buy();
    final p = await ownRow();
    await expectLater(
        PaymentRepository.instance.update(
            original: p, isCustomer: false, partyName: 'Bashir', newAmount: 1200, newMethod: 'Cash', newNote: '',
            newDateMillis: p.createdAt, newBillRef: ''),
        throwsArgumentError);
    expect(await state(), (400.0, 600.0));
    await expectInSync();
  });

  test('apni row mitayi => bill paid 0, poora baqaya, khata == balance', () async {
    await buy();
    await PaymentRepository.instance.delete(payment: await ownRow(), isCustomer: false);
    expect(await state(), (1000.0, 0.0));
    await expectInSync();
  });
}
