import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/later_goods_repository.dart';

/// "Baad mein dena" (sale_items.laterQty, v44): set (had ke andar), list, de diya (poora / kuch), sync.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final repo = LaterGoodsRepository.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_later_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    await db.insert('customers', {'id': 1, 'name': 'Ali', 'phone': '', 'updatedAt': 0, 'dirty': 0});
    for (final (inv, cust, at) in [('INV1', 1, 100), ('INV2', null, 200)]) {
      await db.insert('sales', {
        'invoice': inv,
        'customerId': cust,
        'subtotal': 500.0,
        'discount': 0.0,
        'tax': 0.0,
        'total': 500.0,
        'paid': 500.0,
        'paymentMethod': 'cash',
        'createdAt': at,
      });
    }
    await db.insert('sale_items', {
      'id': 11, 'invoice': 'INV1', 'barcode': 'A', 'product': 'Water', 'qty': 6.0, 'unit': 'Bottle',
      'unitPrice': 50.0, 'cost': 40.0, 'amount': 300.0,
    });
    await db.insert('sale_items', {
      'id': 12, 'invoice': 'INV1', 'barcode': 'B', 'product': 'Sugar', 'qty': 2.0, 'unit': 'kg',
      'unitPrice': 100.0, 'cost': 90.0, 'amount': 200.0,
    });
    await db.insert('sale_items', {
      'id': 21, 'invoice': 'INV2', 'barcode': 'A', 'product': 'Water', 'qty': 10.0, 'unit': 'Bottle',
      'unitPrice': 50.0, 'cost': 40.0, 'amount': 500.0,
    });
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  test('setLater: had ke andar; list customer-war; sale sync queue mein', () async {
    expect(await repo.pendingCount(), 0);
    await repo.setLater(11, 99); // qty 6 se ziada => 6
    await repo.setLater(21, 4);
    final all = await repo.pending();
    expect(all.map((i) => (i.id, i.laterQty)), [(11, 6.0), (21, 4.0)]);
    expect(all.first.customerName, 'Ali');
    expect((await repo.pending(customerId: 1)).map((i) => i.id), [11]);
    final groups = groupLaterByCustomer(all);
    expect(groups.map((g) => g.$1), ['Ali', '']); // walk-in aakhir mein
    final q = await db.query('sync_queue', where: "entityType = 'sale'");
    expect(q, isNotEmpty);
  });

  test('give: kuch hissa, phir baqi; minus nahi', () async {
    await repo.setLater(11, 5);
    await repo.give(11, 2);
    expect((await repo.pending()).single.laterQty, 3);
    await repo.give(11, 10);
    expect(await repo.pendingCount(), 0);
  });

  test('wapas hua bill (returned) list mein nahi', () async {
    await repo.setLater(21, 3);
    await db.update('sales', {'status': 'returned'}, where: "invoice = 'INV2'");
    expect(await repo.pendingCount(), 0);
  });

  test('billLines + billInfo', () async {
    await repo.setLater(12, 1);
    final lines = await repo.billLines('INV1');
    expect(lines.map((l) => (l.id, l.toPack)), [(11, 6.0), (12, 1.0)]);
    final info = await repo.billInfo('INV1');
    expect(info!.customer, 'Ali');
    expect(await repo.billInfo('NOPE'), isNull);
  });
}
