import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/expiry_claim_repository.dart';
import 'package:ah_developer_kiryana_store/db/reports_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_ledger.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// Expiry Claim asal DB par: stock nikla / wapas aaya, ledger aur galla (cash) theek.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final now = DateTime(2026, 12, 1).millisecondsSinceEpoch;
  const milk = Product(barcode: 'milk', name: 'Doodh', category: 'Dairy', unit: 'pcs', cost: 120, salePrice: 150, stock: 20, openingStock: 20);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_expiry_claim_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    Session.username = 'claim-test-admin';
    Session.role = 'admin';
    await db.insert('products', milk.toMap());
    await StockLedger.logOpeningStock(db, 'milk', 20, unitCost: 120, now: now);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  Future<double> stock() async =>
      ((await db.query('products', where: 'barcode = ?', whereArgs: ['milk'])).first['stock'] as num).toDouble();

  Future<double> ledgerSum() async =>
      ((await db.rawQuery("SELECT COALESCE(SUM(qty),0) AS s FROM stock_movements WHERE barcode='milk'")).first['s'] as num)
          .toDouble();

  test('claim => stock kam; maal wapas => stock wapas; ledger == stock', () async {
    await ExpiryClaimRepository.instance.create(milk, 5, supplier: 'Nestle', pct: 10);
    expect(await stock(), 15);
    var claims = await ExpiryClaimRepository.instance.list();
    expect(claims, hasLength(1));
    final c = claims.single;
    expect(c.settled, isFalse);
    expect(c.value, 600);
    expect(c.expected, 540);
    expect(c.supplier, 'Nestle');

    await ExpiryClaimRepository.instance.settleGoods(c, 5);
    expect(await stock(), 20);
    expect(await ledgerSum(), 20);
    claims = await ExpiryClaimRepository.instance.list();
    expect(claims.single.settled, isTrue);
    expect(claims.single.loss, 0);
  });

  test('paise mile => galle mein Cash IN (income nahi); zaaya => poora nuqsan', () async {
    await ExpiryClaimRepository.instance.create(milk, 5, supplier: 'Nestle', pct: 10);
    await ExpiryClaimRepository.instance.create(milk, 2);
    final list = await ExpiryClaimRepository.instance.list();
    final big = list.firstWhere((x) => x.qty == 5);
    final small = list.firstWhere((x) => x.qty == 2);

    await ExpiryClaimRepository.instance.settleMoney(big, 540);
    await ExpiryClaimRepository.instance.settleMoney(small, 0);

    final cash = await db.query('cash_transactions', where: "type = 'IN'");
    expect(cash, hasLength(1));
    expect((cash.single['amount'] as num).toDouble(), 540);
    expect(await db.query('expenses'), isEmpty);

    final after = await ExpiryClaimRepository.instance.list();
    expect(after.firstWhere((x) => x.qty == 5).loss, 60);
    expect(after.firstWhere((x) => x.qty == 2).loss, 240);
    expect(await stock(), 13);
    expect(await ledgerSum(), 13);
  });

  test('stock se zyada claim nahi', () async {
    await expectLater(ExpiryClaimRepository.instance.create(milk, 50), throwsA(anything));
    expect(await stock(), 20);
  });

  test('report ka munafa: claim ka nuqsan katta, wapsi wapas judti', () async {
    final range = ReportRange(0, DateTime.now().millisecondsSinceEpoch + 60000);
    await ExpiryClaimRepository.instance.create(milk, 5, supplier: 'Nestle', pct: 10); // 600
    var pl = (await ReportsRepository.instance.load(range)).pl;
    expect(pl.stockLoss, 600);
    expect(pl.netProfit, -600);
    final c = (await ExpiryClaimRepository.instance.list()).single;
    await ExpiryClaimRepository.instance.settleMoney(c, 540);
    pl = (await ReportsRepository.instance.load(range)).pl;
    expect(pl.stockLoss, closeTo(60, 0.001));
    expect(pl.otherIncome, 0); // claim ke paise income nahi
  });
}
