import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_ledger.dart';
import 'package:ah_developer_kiryana_store/mart/mart_config.dart';
import 'package:ah_developer_kiryana_store/mart/mart_repository.dart';
import 'package:ah_developer_kiryana_store/mart/offers.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/device_tag.dart';

/// Hanna Mart: asal DB par — loyalty points (bill / wapsi / istemal), counter report, category report,
/// aur `mart:` keys sync queue mein jati hain.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final now = DateTime.now().millisecondsSinceEpoch;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('mart_db_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    Session.username = 'mart-test-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  Future<int> addCustomer(String name) => db.insert('customers', {
        'name': name,
        'phone': '0300',
        'creditLimit': 0.0,
        'openingBalance': 0.0,
        'balance': 0.0,
        'stuckBalance': 0.0,
        'updatedAt': now,
        'dirty': 1,
      });

  Future<void> addProduct(String bc, String cat, {double cost = 50, double price = 100}) async {
    final p = Product(barcode: bc, name: bc, category: cat, unit: 'pcs', cost: cost, salePrice: price, stock: 100, openingStock: 100);
    await db.insert('products', p.toMap());
    await StockLedger.logOpeningStock(db, bc, 100, unitCost: cost, now: now);
  }

  SaleLine line(String bc, double qty, double rate, double cost) =>
      SaleLine(itemName: bc, barcode: bc, qty: qty, unit: 'pcs', unitPrice: rate, cost: cost * qty, amount: qty * rate);

  test('loyalty: bills se points, wapsi par kam, istemal minus', () async {
    final ali = await addCustomer('Ali');
    await addProduct('soap', 'Soap');
    final cfg = const MartConfig(loyaltyOn: true, loyaltyRsPerPoint: 100, loyaltyPointValue: 1, loyaltyStart: 1);

    final inv1 = await SaleRepository.instance.saveSale(
        lines: [line('soap', 12, 100, 50)], customerName: 'Ali', discountInput: 0, paidInput: 1200,
        saleType: 'retail', saleDateMillis: now);
    await SaleRepository.instance.saveSale(
        lines: [line('soap', 3, 100, 50)], customerName: 'Ali', discountInput: 0, paidInput: 300,
        saleType: 'retail', saleDateMillis: now);
    var b = await MartRepository.instance.loyaltyBalance(ali, cfg);
    expect(b.spent, 1500);
    expect(b.earned, 15);

    await MartRepository.instance.recordRedeem(customerId: ali, points: 5, invoice: inv1, value: 5);
    b = await MartRepository.instance.loyaltyBalance(ali, cfg);
    expect(b.used, 5);
    expect(b.balance, 10);

    await SaleRepository.instance.returnSale(inv1);
    b = await MartRepository.instance.loyaltyBalance(ali, cfg);
    expect(b.earned, 3);
    expect(b.balance, 0); // istemal kabhi minus balance nahi banata

    // Redeem record sync queue mein (mart: key)
    final q = await db.query('sync_queue', where: "entityType = 'app_setting'");
    expect(q.any((r) => (r['entityId'] as String).contains('mart:redeem:')), isTrue);

    final board = await MartRepository.instance.loyaltyBoard(cfg);
    expect(board.single.$2, 'Ali');
  });

  test('counter report: is device ka tag, naqad / udhaar', () async {
    await addCustomer('Bilal');
    await addProduct('oil', 'Oil');
    await MartRepository.instance.setMyCounterName('Counter 1');
    await SaleRepository.instance.saveSale(
        lines: [line('oil', 2, 500, 400)], customerName: '', discountInput: 0, paidInput: 1000,
        saleType: 'retail', saleDateMillis: now);
    await SaleRepository.instance.saveSale(
        lines: [line('oil', 1, 500, 400)], customerName: 'Bilal', discountInput: 0, paidInput: 200,
        saleType: 'retail', saleDateMillis: now);
    final r = await MartRepository.instance.counterReport(now - 60000, now + 60000);
    expect(r.length, 1);
    final c = r.single;
    expect(c.tag, DeviceTag.current);
    expect(c.label, 'Counter 1');
    expect(c.bills, 2);
    expect(c.sale, 1500);
    expect(c.cash, 1200);
    expect(c.credit, 300);

    final s = await MartRepository.instance.closeShift(from: now - 60000, totals: c, opening: 500, counted: 1690);
    expect(s.expected, 1700);
    expect(s.difference, -10);
    expect((await MartRepository.instance.shifts()).single.cashier, 'mart-test-admin');
    expect(await MartRepository.instance.myShiftStart(), greaterThanOrEqualTo(s.closedAt));
  });

  test('category report + offers save/delete', () async {
    await addProduct('soap', 'Soap');
    await addProduct('rice', 'Grocery', cost: 80, price: 100);
    await SaleRepository.instance.saveSale(
        lines: [line('soap', 2, 100, 50), line('rice', 5, 100, 80)], customerName: '', discountInput: 50, paidInput: 650,
        saleType: 'retail', saleDateMillis: now);
    final r = await MartRepository.instance.categoryReport(now - 60000, now + 60000);
    expect(r.rows.first.category, 'Grocery');
    expect(r.rows.first.amount, 500);
    expect(r.rows.first.profit, 100);
    expect(r.rows.last.profit, 100);
    expect(r.billDiscount, 50);

    const o = MartOffer(id: 'T-1', name: 'Eid', kind: 'percent', scope: 'category', target: 'Soap', percent: 10);
    await MartRepository.instance.saveOffer(o);
    expect((await MartRepository.instance.offers()).single.name, 'Eid');
    await MartRepository.instance.deleteOffer(o);
    expect(await MartRepository.instance.offers(), isEmpty);
  });

  test('config: save / load, loyalty ON par shuru ki tarikh khud', () async {
    await MartRepository.instance.saveConfig(const MartConfig(loyaltyOn: true, scalePrefixes: '22'));
    MartRepository.config.value = const MartConfig();
    final c = await MartRepository.instance.loadConfig();
    expect(c.scalePrefixes, '22');
    expect(c.loyaltyStart, greaterThan(0));
  });
}
