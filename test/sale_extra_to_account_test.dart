import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_ledger.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Bill se zyada raqam "purane khate mein": bill aur wasooli EK transaction mein; baqaya / cash sahi.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final now = DateTime(2026, 10, 12).millisecondsSinceEpoch;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_sale_extra_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    Session.username = 'extra-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  double n(Map<String, Object?> row, String key) => (row[key] as num).toDouble();

  Future<int> addCustomer(String name) => db.insert('customers', {
        'name': name,
        'phone': '',
        'creditLimit': 0.0,
        'openingBalance': 0.0,
        'balance': 0.0,
        'stuckBalance': 0.0,
        'updatedAt': now,
        'dirty': 1,
      });

  Future<void> addProduct() async {
    await db.insert(
        'products',
        Product(
          barcode: 'rice',
          name: 'Rice',
          category: 'General',
          unit: 'pcs',
          cost: 50,
          salePrice: 100,
          stock: 10,
          openingStock: 10,
        ).toMap());
    await StockLedger.logOpeningStock(db, 'rice', 10, unitCost: 50, now: now);
  }

  SaleLine line(double qty, double rate) => SaleLine(
        itemName: 'Rice',
        barcode: 'rice',
        qty: qty,
        unit: 'pcs',
        unitPrice: rate,
        cost: qty * 50,
        amount: qty * rate,
      );

  test('4000 ka bill, 6000 diye, 2000 purane khate mein: baqaya -2000, cash +6000, alag payment row', () async {
    final id = await addCustomer('Ali');
    await db.update('customers', {'balance': 5000.0}, where: 'id = ?', whereArgs: [id]); // purana baqaya
    await addProduct();
    final invoice = await SaleRepository.instance.saveSale(
      lines: [line(4, 100)], // total 400
      customerName: 'Ali',
      discountInput: 0,
      paidInput: 600,
      saleType: 'retail',
      saleDateMillis: now,
      extraToAccount: 200,
    );
    final c = (await db.query('customers', where: 'id = ?', whereArgs: [id])).single;
    expect(n(c, 'balance'), closeTo(4800, 0.001)); // 5000 + 0 (bill poora ada) - 200
    final sale = (await db.query('sales', where: 'invoice=?', whereArgs: [invoice])).single;
    expect(n(sale, 'paid'), closeTo(400, 0.001));
    final pays = await db.query('payments', where: 'partyId = ? AND reference = ?', whereArgs: [id, '$invoice-old']);
    expect(pays, hasLength(1));
    expect(n(pays.single, 'amount'), 200);
    expect(pays.single['billReference'], '');
    final cash = await db.rawQuery('SELECT COALESCE(SUM(amount),0) AS s FROM cash_transactions WHERE type = ?', ['IN']);
    expect((cash.single['s'] as num).toDouble(), closeTo(600, 0.001));
  });

  test('walk-in par extra kuch nahi karta', () async {
    await addProduct();
    await SaleRepository.instance.saveSale(
      lines: [line(1, 100)],
      customerName: '',
      discountInput: 0,
      paidInput: 150,
      saleType: 'retail',
      saleDateMillis: now,
      extraToAccount: 50,
    );
    expect(await db.query('payments', where: "reference LIKE '%-old'"), isEmpty);
  });
}
