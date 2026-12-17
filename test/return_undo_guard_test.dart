import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/return_undo_repository.dart';

/// Return undo ki hifazat: return ke BAAD bill badla (payment / edit / sync se aaya) => undo ruk jaye, kuch na mite.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_undo_guard_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    await db.insert('sales', {
      'invoice': 'INV1',
      'subtotal': 500.0,
      'discount': 0.0,
      'tax': 0.0,
      'total': 500.0,
      'paid': 0.0,
      'paymentMethod': 'cash',
      'createdAt': 1,
      'status': 'returned',
    });
    await db.insert('sale_items', {
      'invoice': 'INV1', 'barcode': 'A', 'product': 'Water', 'qty': 10.0, 'unit': 'Bottle',
      'unitPrice': 50.0, 'cost': 40.0, 'amount': 500.0,
    });
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  Future<String> fp() => ReturnUndoRepository.billFingerprint(db, isSale: true, ref: 'INV1');

  test('nishan: sync ke khane (dirty / updatedAt / customerServerId) se nahi badalta; asal tabdeeli se badalta', () async {
    final a = await fp();
    // sales mein serverId column nahi (pehchaan invoice se) — sync sirf dirty / updatedAt / customerServerId badalta hai.
    await db.update('sales', {'dirty': 0, 'updatedAt': 99, 'customerServerId': 'cust-1'}, where: "invoice = 'INV1'");
    expect(await fp(), a);
    await db.insert('payments', {
      'reference': 'PAY-1', 'billReference': 'INV1', 'partyType': 'customer', 'amount': 200.0, 'method': 'cash',
      'createdAt': 2,
    });
    final b = await fp();
    expect(b, isNot(a));
    await db.update('sales', {'paid': 200.0}, where: "invoice = 'INV1'");
    expect(await fp(), isNot(b));
  });

  test('undo: nishan na mile => ReturnUndoBlocked, bill wese ka wesa', () async {
    await db.insert('return_undo', {
      'ref': 'INV1',
      'type': 'sale',
      'payload': jsonEncode({'type': 'sale', 'ref': 'INV1', 'at': 0, 'fingerprint': 'purani-halat'}),
      'createdAt': 0,
    });
    await expectLater(ReturnUndoRepository.instance.undo('INV1', 'sale'), throwsA(isA<ReturnUndoBlocked>()));
    final s = await db.query('sales', where: "invoice = 'INV1'");
    expect(s.single['status'], 'returned');
    expect(await db.query('sale_items', where: "invoice = 'INV1'"), hasLength(1));
    expect(await db.query('return_undo'), hasLength(1)); // snapshot rehta hai
  });
}
