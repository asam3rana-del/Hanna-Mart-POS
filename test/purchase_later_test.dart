import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/purchase_later_repository.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';

/// "Baad mein aayega" (purchase_items.laterQty, v45): set (had ke andar), list supplier-war, mil gaya (poora / kuch),
/// returned bill bahar, bill ki raqam / supplier balance NAHI badalte, sync payload mein sirf jab ho.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final repo = PurchaseLaterRepository.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_purchase_later_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    await db.insert('suppliers', {'id': 1, 'name': 'Ibtisam Traders', 'balance': 700.0, 'updatedAt': 0, 'dirty': 0});
    for (final (bill, sup, at, inv) in [('P1', 1, 100, 'X-55'), ('P2', null, 200, '')]) {
      await db.insert('purchases', {
        'billNo': bill,
        'supplierId': sup,
        'total': 700.0,
        'paid': 0.0,
        'createdAt': at,
        'subtotal': 700.0,
        'supplierInvoiceNo': inv,
      });
    }
    await db.insert('purchase_items', {
      'id': 11, 'billNo': 'P1', 'barcode': 'A', 'qty': 12.0, 'unitCost': 40.0, 'amount': 480.0, 'unit': 'Bottle',
      'itemName': 'Water',
    });
    await db.insert('purchase_items', {
      'id': 12, 'billNo': 'P1', 'barcode': 'B', 'qty': 2.0, 'unitCost': 110.0, 'amount': 220.0, 'unit': 'kg',
      'itemName': 'Sugar',
    });
    await db.insert('purchase_items', {
      'id': 21, 'billNo': 'P2', 'barcode': 'A', 'qty': 10.0, 'unitCost': 70.0, 'amount': 700.0, 'unit': 'Bottle',
      'itemName': 'Water',
    });
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  test('setLater: had ke andar; list supplier-war; purchase sync queue mein', () async {
    expect(await repo.pendingCount(), 0);
    await repo.setLater(11, 99); // qty 12 se ziada => 12
    await repo.setLater(21, 4);
    final all = await repo.pending();
    expect(all.map((i) => (i.id, i.laterQty)), [(11, 12.0), (21, 4.0)]);
    expect(all.first.supplierName, 'Ibtisam Traders');
    expect(all.first.product, 'Water');
    expect(all.first.supplierInvoiceNo, 'X-55');
    expect((await repo.pending(supplierId: 1)).map((i) => i.id), [11]);
    expect(groupPurchaseLaterBySupplier(all).map((g) => g.$1), ['Ibtisam Traders', '']); // bina naam aakhir mein
    expect(await db.query('sync_queue', where: "entityType = 'purchase'"), isNotEmpty);
  });

  test('receive: kuch hissa, phir baqi; minus nahi', () async {
    await repo.setLater(11, 5);
    await repo.receive(11, 2);
    expect((await repo.pending()).single.laterQty, 3);
    await repo.receive(11, 10);
    expect(await repo.pendingCount(), 0);
  });

  test('sirf yaad dihani: bill ki raqam, paid aur supplier balance nahi badalte', () async {
    await repo.setLater(12, 2);
    final bill = (await db.query('purchases', where: "billNo = 'P1'")).single;
    expect(bill['total'], 700.0);
    expect(bill['paid'], 0.0);
    expect((await db.query('suppliers', where: 'id = 1')).single['balance'], 700.0);
    final line = (await db.query('purchase_items', where: 'id = 12')).single;
    expect(line['qty'], 2.0);
    expect(line['amount'], 220.0);
  });

  test('wapas hua bill (returned) list mein nahi', () async {
    await repo.setLater(21, 3);
    await db.update('purchases', {'status': 'returned'}, where: "billNo = 'P2'");
    expect(await repo.pendingCount(), 0);
  });

  test('billLines + billInfo', () async {
    await repo.setLater(12, 1);
    final lines = await repo.billLines('P1');
    expect(lines.map((l) => (l.id, l.name, l.laterQty)), [(11, 'Water', 0.0), (12, 'Sugar', 1.0)]);
    final info = await repo.billInfo('P1');
    expect(info?.supplier, 'Ibtisam Traders');
    expect(info?.invoiceNo, 'X-55');
    expect(await repo.billInfo('NAHI'), isNull);
  });

  test('sync payload: laterQty sirf jab > 0 (purana device / schema wese hi)', () {
    final p = {'billNo': 'P1', 'subtotal': 700.0, 'discount': 0.0, 'total': 700.0, 'paid': 0.0, 'createdAt': 1};
    final out = SyncQueueHelper.purchasePayload(p, [
      {'barcode': 'A', 'qty': 12.0, 'laterQty': 5.0},
      {'barcode': 'B', 'qty': 2.0, 'laterQty': 0.0},
    ], null);
    final items = (out['items'] as List).cast<Map>();
    expect(items[0]['laterQty'], 5.0);
    expect(items[1].containsKey('laterQty'), isFalse);
  });
}
