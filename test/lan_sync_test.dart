import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_ledger.dart';
import 'package:ah_developer_kiryana_store/lan/lan_config.dart';
import 'package:ah_developer_kiryana_store/lan/lan_doc_store.dart';
import 'package:ah_developer_kiryana_store/lan/lan_discovery.dart';
import 'package:ah_developer_kiryana_store/lan/lan_relay.dart';
import 'package:ah_developer_kiryana_store/lan/lan_server.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/branch_config_store.dart';
import 'package:ah_developer_kiryana_store/sync/device_tag.dart';
import 'package:ah_developer_kiryana_store/sync/firestore_rest.dart';
import 'package:ah_developer_kiryana_store/sync/settings_sync.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';
import 'package:ah_developer_kiryana_store/sync/sync_repository.dart';

/// WiFi (LAN) sync: main PC ka server + counters — asal sync code (RestSyncApi / FirestoreRest) ke saath.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // asli HTTP (test binding warna har request ko 400 deta hai)
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const key = 'TESTKEY9';
  late Directory tmp;
  late LanServer server;
  late LanDocStore store;

  Future<void> useDevice(String tag) async {
    SharedPreferences.setMockInitialValues({
      DeviceTag.prefsKey: tag,
      BranchConfigStore.keyBranchId: 'MART1',
    });
    await DeviceTag.init();
    await BranchConfigStore.init();
    LanConfig.setForTest(mode: 'client', host: '127.0.0.1', port: server.boundPort!, key: key);
    installSyncWiring();
    await AppDatabase.instance.close();
    final dir = Directory('${tmp.path}/$tag')..createSync(recursive: true);
    await databaseFactory.setDatabasesPath(dir.path);
    await AppDatabase.instance.database;
    Session.username = 'admin';
    Session.role = 'admin';
  }

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('lan_sync_');
    store = await LanDocStore.open(path: '${tmp.path}/server.db');
    server = LanServer.separate()..keyProvider = () => key;
    LanConfig.setForTest(mode: 'client', host: '127.0.0.1', port: 0, key: key);
    await server.start(port: 0, store: store, discovery: false);
  });

  tearDown(() async {
    await server.stop();
    await store.close();
    await AppDatabase.instance.close();
    FirestoreRest.testCloudBase = null;
    LanConfig.setForTest();
    await tmp.delete(recursive: true);
  });

  group('LanDocStore', () {
    test('mask merge, increment, precondition, query', () async {
      Map<String, Object?> upd(String id, Map<String, Object?> f, {List<String>? mask}) => {
            'update': {'name': 'projects/lan/databases/(default)/documents/products/$id', 'fields': f},
            if (mask != null) 'updateMask': {'fieldPaths': mask},
          };
      await store.commit([
        upd('A', {
          'branchId': {'stringValue': 'MART1'},
          'name': {'stringValue': 'Soap'},
          'stock': {'integerValue': '10'},
          'updatedAt': {'integerValue': '100'},
        })
      ]);
      // mask: sirf name badlo, stock wahi
      await store.commit([
        upd('A', {'name': {'stringValue': 'Soap 2'}}, mask: ['name'])
      ]);
      var d = (await store.get('products', 'A'))!;
      expect(d.fields['name'], {'stringValue': 'Soap 2'});
      expect(d.fields['stock'], {'integerValue': '10'});
      // increment
      await store.commit([
        {
          ...upd('A', {}, mask: []),
          'updateTransforms': [
            {'fieldPath': 'stock', 'increment': {'integerValue': '-3'}}
          ]
        }
      ]);
      d = (await store.get('products', 'A'))!;
      expect(d.fields['stock'], {'integerValue': '7'});
      // precondition: purana updateTime => FAILED_PRECONDITION, kuch nahi likha
      await expectLater(
        store.commit([
          {
            ...upd('A', {'name': {'stringValue': 'X'}}, mask: ['name']),
            'currentDocument': {'updateTime': '2000-01-01T00:00:00.000000Z'}
          }
        ]),
        throwsA(isA<LanStoreError>().having((e) => e.status, 'status', 'FAILED_PRECONDITION')),
      );
      expect((await store.get('products', 'A'))!.fields['name'], {'stringValue': 'Soap 2'});
      // exists:false par maujood document => rad
      await expectLater(
        store.commit([
          {...upd('A', {}), 'currentDocument': {'exists': false}}
        ]),
        throwsA(isA<LanStoreError>()),
      );
      // query
      final hits = await store.query('products', {
        'compositeFilter': {
          'op': 'AND',
          'filters': [
            {'fieldFilter': {'field': {'fieldPath': 'branchId'}, 'op': 'EQUAL', 'value': {'stringValue': 'MART1'}}},
            {'fieldFilter': {'field': {'fieldPath': 'updatedAt'}, 'op': 'GREATER_THAN', 'value': {'integerValue': '50'}}},
          ]
        }
      });
      expect(hits.map((e) => e.id), ['A']);
      expect(
          await store.query('products', {
            'fieldFilter': {'field': {'fieldPath': 'updatedAt'}, 'op': 'GREATER_THAN', 'value': {'integerValue': '100'}}
          }),
          isEmpty);
      expect(LanDocStore.splitPath('a.`b-c`.d'), ['a', 'b-c', 'd']);
    });
  });

  test('FirestoreRest LAN mode: transaction, query, ghalat password', () async {
    LanConfig.setForTest(mode: 'client', host: '127.0.0.1', port: server.boundPort!, key: key);
    final fs = FirestoreRest.instance;
    expect(fs.isLan, isTrue);
    expect(await fs.currentUid(), startsWith('lan-'));
    var runs = 0;
    await fs.runTransaction((tx) async {
      runs++;
      final d = await tx.get('customers', 'c1');
      if (runs == 1) {
        // Beech mein "doosre counter" ne likh diya => precondition fail => dobara
        await store.commit([
          {
            'update': {
              'name': 'projects/lan/databases/(default)/documents/customers/c1',
              'fields': {'balance': {'integerValue': '5'}}
            }
          }
        ]);
      }
      final bal = (d.data()?['balance'] as num?) ?? 0;
      tx.set('customers', 'c1', {'balance': bal + 10, 'branchId': 'MART1', 'updatedAt': 1});
    });
    expect(runs, 2);
    final got = await fs.getDoc('customers', 'c1');
    expect(got.data()!['balance'], 15);
    final q = await fs.query('customers', [RestFilter('branchId', 'EQUAL', 'MART1')]);
    expect(q.single.id, 'c1');

    LanConfig.setForTest(mode: 'client', host: '127.0.0.1', port: server.boundPort!, key: 'WRONG');
    await expectLater(fs.getDoc('customers', 'c1'),
        throwsA(isA<RestFirebaseException>().having((e) => e.code, 'code', 'permission-denied')));

    final info = await LanDiscovery.info('127.0.0.1', server.boundPort!, key);
    expect(info?['app'], 'Hanna Mart');
    expect((await LanDiscovery.info('127.0.0.1', server.boundPort!, 'NOPE'))?['error'], 'password');
  });

  test('do counters: ek ka bill / stock doosre ko WiFi server se, phir Relay se "cloud" tak', () async {
    // ---- Counter A: item + bill
    await useDevice('AAAA');
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    const soap = Product(barcode: 'soap', name: 'Soap', unit: 'pcs', cost: 50, salePrice: 100, stock: 20, openingStock: 20);
    await db.insert('products', soap.toMap());
    await StockLedger.logOpeningStock(db, 'soap', 20, unitCost: 50, now: now);
    final dbA = db;
    await SyncQueueHelper.resyncAllLocalData(dbA);
    await SyncQueueHelper.enqueueStockSetAll(dbA); // 'is device ka stock cloud par' (opening stock)
    final inv = await SaleRepository.instance.saveSale(
      lines: const [SaleLine(itemName: 'Soap', barcode: 'soap', qty: 3, unit: 'pcs', unitPrice: 100, cost: 150, amount: 300)],
      customerName: '',
      discountInput: 0,
      paidInput: 300,
      saleType: 'retail',
      saleDateMillis: now,
    );
    var r = await SyncRepository.syncNow();
    expect(r.error, isNull, reason: '${r.error}');
    expect(r.failedCount, 0);
    final sDocs = await store.query('sales', null);
    expect(sDocs.where((d) => (d.fields['invoice'] as Map?)?['stringValue'] == inv), hasLength(1), reason: sDocs.map((d) => d.id).join(','));

    // ---- Counter B: khaali device, sirf server se
    await useDevice('BBBB');
    await SyncRepository.resetSyncCheckpoint(0);
    r = await SyncRepository.syncNow();
    expect(r.error, isNull, reason: '${r.error}');
    final dbB = await AppDatabase.instance.database;
    final sale = await dbB.query('sales', where: 'invoice = ?', whereArgs: [inv]);
    expect(sale, hasLength(1));
    final p = await dbB.query('products', where: 'barcode = ?', whereArgs: ['soap']);
    expect((p.single['stock'] as num).toDouble(), 17);

    // ---- Relay: WiFi server => "cloud" (doosra server), aur cloud ka naya document wapas
    final cloudStore = await LanDocStore.open(path: '${tmp.path}/cloud.db');
    final cloud = LanServer.separate()..keyProvider = () => key;
    await cloud.start(port: 0, store: cloudStore, discovery: false);
    FirestoreRest.testCloudBase = 'http://127.0.0.1:${cloud.boundPort}';
    FirestoreRest.testCloudToken = key;
    await LanRelay.instance.runWith(store);
    expect((await cloudStore.query('sales', null)).where((d) => (d.fields['invoice'] as Map?)?['stringValue'] == inv), hasLength(1));
    expect(LanRelay.instance.status.value, startsWith('ok'));
    // Malik ne ghar se (cloud par) naya customer banaya
    await cloudStore.commit([
      {
        'update': {
          'name': 'projects/testcloud/databases/(default)/documents/customers/customer:HOME-1',
          'fields': {
            'branchId': {'stringValue': 'MART1'},
            'name': {'stringValue': 'Ghar wala gahak'},
            'updatedAt': {'integerValue': '${DateTime.now().millisecondsSinceEpoch}'},
          }
        }
      },
      {
        'update': {
          'name': 'projects/testcloud/databases/(default)/documents/branch_sync/MART1',
          'fields': {'branchId': {'stringValue': 'MART1'}, 'at': {'integerValue': '1'}, 'n': {'integerValue': '99'}}
        }
      },
    ]);
    await LanRelay.instance.runWith(store);
    final fromCloud = await store.get('customers', 'customer:HOME-1');
    expect(fromCloud, isNotNull);
    expect(fromCloud!.fromCloud, isTrue);
    // Dobara chalao: kuch wapas cloud nahi jata (echo nahi)
    final before = cloudStore.seq;
    await LanRelay.instance.runWith(store);
    expect(cloudStore.seq, before);
    await cloud.stop();
    await cloudStore.close();
  });
}
