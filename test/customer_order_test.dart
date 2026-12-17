import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/customer_order_repository.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/models/customer_order.dart';
import 'package:ah_developer_kiryana_store/services/sale_hold_recall.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';
import 'package:ah_developer_kiryana_store/utils/estimate_slip.dart';

/// ORDER + ADVANCE: advance = aam customer payment (khata sahi), order app_settings key (sync), cancel / deliver.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_order_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    Session.username = 'order-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  HeldSaleDraft draft({String customer = 'Ali Traders'}) => HeldSaleDraft(
        customerName: customer,
        isWholesale: false,
        isCash: false,
        discountText: '',
        lines: const [
          SaleLine(itemName: 'CHAIR', barcode: 'chair', qty: 4, unit: 'pcs', unitPrice: 1000, cost: 800, amount: 4000),
          SaleLine(itemName: 'TABLE', barcode: 'table', qty: 1, unit: 'pcs', unitPrice: 1000, cost: 700, amount: 1000),
        ],
      );

  Future<int> customerId(String name) async =>
      (await db.query('customers', where: 'name = ?', whereArgs: [name])).single['id'] as int;

  Future<double> liveBalance(String name) async =>
      (await PartyRepository.instance.liveCustomerBalances())[await customerId(name)] ?? 0.0;

  Future<void> expectInSync() async {
    final r = await PartyRepository.instance.recalculateBalances(dryRun: true);
    expect((r.customersFixed, r.suppliersFixed), (0, 0), reason: 'balance != khata');
  }

  test('advance ke saath order: naya customer, aam payment (khata -2000), sync queue mein order', () async {
    final o = await CustomerOrderRepository.instance.create(
        draft: draft(), advance: 2000, deliveryDate: DateTime(2026, 12, 15).millisecondsSinceEpoch,
        now: DateTime(2026, 12, 10, 16, 53));
    expect(o.number, 'ORD-261210-1653');
    expect(o.total, 5000);
    expect(o.remaining, 3000);
    expect(o.advanceRef, isNotEmpty);
    final pay = (await db.query('payments', where: 'reference = ?', whereArgs: [o.advanceRef])).single;
    expect((pay['amount'] as num).toDouble(), 2000);
    expect(pay['partyType'], 'customer');
    expect(await liveBalance('Ali Traders'), -2000); // advance
    await expectInSync();
    final q = await db.query('sync_queue', where: "entityType = 'app_setting' AND entityId = ?", whereArgs: [o.key]);
    expect(q, isNotEmpty, reason: 'order doosre devices par jana chahiye');
    final back = (await CustomerOrderRepository.instance.all()).single;
    expect(back.id, o.id);
    expect(back.isOpen, isTrue);
    expect(back.draft.lines.length, 2);
  });

  test('advance 0: koi payment nahi, sirf order', () async {
    final o = await CustomerOrderRepository.instance.create(draft: draft());
    expect(o.advanceRef, '');
    expect(await db.query('payments'), isEmpty);
    expect(await CustomerOrderRepository.instance.openCount(), 1);
  });

  test('ghalat: naam khali / advance order se ziada / minus', () async {
    expect(() => CustomerOrderRepository.instance.create(draft: draft(customer: ' ')), throwsArgumentError);
    expect(() => CustomerOrderRepository.instance.create(draft: draft(), advance: 5001), throwsArgumentError);
    expect(() => CustomerOrderRepository.instance.create(draft: draft(), advance: -1), throwsArgumentError);
    expect(await db.query('payments'), isEmpty);
  });

  test('deliver => status delivered + invoice; advance khata mein wese hi', () async {
    final o = await CustomerOrderRepository.instance.create(draft: draft(), advance: 1500);
    await CustomerOrderRepository.instance.markDelivered(o.id, 'INV-77');
    final d = (await CustomerOrderRepository.instance.byId(o.id))!;
    expect(d.status, CustomerOrder.delivered);
    expect(d.saleInvoice, 'INV-77');
    expect(await liveBalance('Ali Traders'), -1500);
    expect(await CustomerOrderRepository.instance.openCount(), 0);
  });

  test('cancel + advance wapas => payment hazf, khata 0', () async {
    final o = await CustomerOrderRepository.instance.create(draft: draft(), advance: 2000);
    await CustomerOrderRepository.instance.cancel(o.id, refundAdvance: true);
    expect((await CustomerOrderRepository.instance.byId(o.id))!.status, CustomerOrder.cancelled);
    expect(await db.query('payments', where: 'reference = ?', whereArgs: [o.advanceRef]), isEmpty);
    expect(await liveBalance('Ali Traders'), 0);
    await expectInSync();
  });

  test('cancel, advance wapas nahi => advance khata mein jama', () async {
    final o = await CustomerOrderRepository.instance.create(draft: draft(), advance: 2000);
    await CustomerOrderRepository.instance.cancel(o.id, refundAdvance: false);
    expect(await liveBalance('Ali Traders'), -2000);
  });

  test('pehle se customer => wahi (naya nahi banta)', () async {
    await PartyRepository.instance.addCustomer(name: 'Ali Traders', phone: '', creditLimit: 0, openingBalance: 0);
    await CustomerOrderRepository.instance.create(draft: draft(customer: '  ali traders '), advance: 100);
    expect((await db.query('customers')).length, 1);
  });

  test('sync key whitelist + kharab value se app na gire', () async {
    expect(SyncQueueHelper.isSyncedAppSettingKey('customer_order:AB12-1'), isTrue);
    expect(SyncQueueHelper.isSyncedAppSettingKey('customer_order:'), isFalse);
    expect(SyncQueueHelper.isSyncedAppSettingKey('printer_name'), isFalse);
    await db.insert('app_settings', {'key': 'customer_order:bad', 'value': 'not json'});
    expect(await CustomerOrderRepository.instance.all(), isEmpty);
    expect(CustomerOrder.tryDecode('{}'), isNull);
  });

  test('tarteeb: khule pehle (pehli tareekh upar), phir baqi', () {
    CustomerOrder o(String id, int created, {int delivery = 0, String status = CustomerOrder.open}) => CustomerOrder(
        id: id, createdAt: created, updatedAt: created, customerName: id, draft: draft(), deliveryDate: delivery, status: status);
    final s = sortOrders([
      o('done', 50, status: CustomerOrder.delivered),
      o('nodate', 40),
      o('late', 10, delivery: 100),
      o('soon', 20, delivery: 200),
    ]);
    expect(s.map((x) => x.id), ['late', 'soon', 'nodate', 'done']);
  });

  test('raseed (PDF data + text)', () async {
    final o = await CustomerOrderRepository.instance.create(draft: draft(), advance: 2000);
    final d = orderSlipData(o, shopName: 'Hanna Store');
    expect(d.title, 'ORDER');
    expect(d.blocks.single.lines.last.value, 'Rs 3,000');
    expect(orderText(o), contains('Advance received: Rs 2,000'));
  });

  test('alert: sirf aaj dene wale (guzri tareekh wale bhi), naam ki likhai', () {
    final now = DateTime(2026, 12, 11, 23, 30);
    CustomerOrder o(String name, DateTime? d, {String status = CustomerOrder.open}) => CustomerOrder(
        id: name, createdAt: 1, updatedAt: 1, customerName: name, draft: draft(),
        deliveryDate: d?.millisecondsSinceEpoch ?? 0, status: status);
    final due = ordersDueToday([
      o('Ali', DateTime(2026, 12, 9)), // guzar gayi, abhi nahi diya => aaj
      o('Bilal', DateTime(2026, 12, 11, 8)), // aaj
      o('Chand', DateTime(2026, 12, 12)), // kal => nahi
      o('Esa', null), // tareekh nahi => nahi
      o('Faiz', DateTime(2026, 12, 11), status: CustomerOrder.delivered), // de diya => nahi
    ], now);
    expect(due.map((x) => x.customerName), ['Ali', 'Bilal']);
    expect(orderAlertBody(due), 'Ali, Bilal');
    expect(orderAlertBody([for (var i = 0; i < 6; i++) o('C$i', DateTime(2026, 12, 11))]), 'C0, C1, C2, C3 +2');
  });
}
