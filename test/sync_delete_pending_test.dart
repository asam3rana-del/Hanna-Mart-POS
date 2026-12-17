import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/sync/sync_apply_rest.dart';

/// Doosre device se DELETE aaye aur yahan us cheez ka edit abhi upload na hua ho => chupke se na mite;
/// local copy rahe + conflict audit (sale / purchase jaisa). Payment, bijli bill, mazdoor.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  const now = 1764900000000;
  int nowMs() => now;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_sync_del_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  Future<void> pending(String type, String id) => db.insert('sync_queue', {
        'entityType': type,
        'entityId': id,
        'operation': 'update',
        'payloadJson': '{}',
        'createdAt': now,
      });

  Future<int> conflicts(String ref) async =>
      (await db.query('audit', where: "action = 'sync_conflict' AND reference = ?", whereArgs: [ref])).length;

  test('payment: pending edit ho to delete nahi, conflict likha', () async {
    await db.insert('payments', {
      'reference': 'P-1', 'partyType': 'customer', 'partyId': 1, 'amount': 500.0,
      'method': 'cash', 'note': '', 'billReference': '', 'createdAt': now, 'serverId': 'pay-1', 'dirty': 1,
    });
    await pending('payment', 'pay-1');
    await applyPayments(db, [
      {'serverId': 'pay-1', '_deleted': true},
    ], nowMs: nowMs);
    expect(await db.query('payments', where: "serverId = 'pay-1'"), hasLength(1));
    expect(await conflicts('payment:pay-1'), 1);
  });

  test('payment: pending na ho to delete ho jaye', () async {
    await db.insert('payments', {
      'reference': 'P-2', 'partyType': 'customer', 'partyId': 1, 'amount': 500.0,
      'method': 'cash', 'note': '', 'billReference': '', 'createdAt': now, 'serverId': 'pay-2', 'dirty': 0,
    });
    await applyPayments(db, [
      {'serverId': 'pay-2', '_deleted': true},
    ], nowMs: nowMs);
    expect(await db.query('payments', where: "serverId = 'pay-2'"), isEmpty);
  });

  test('mazdoor: pending edit ho to delete nahi', () async {
    await db.insert('workers', {'name': 'Bilal', 'phone': '', 'createdAt': now, 'serverId': 'w-1'});
    await pending('worker', 'w-1');
    await applyWorkers(db, [
      {'serverId': 'w-1', '_deleted': true},
    ], nowMs: nowMs);
    expect(await db.query('workers', where: "serverId = 'w-1'"), hasLength(1));
    expect(await conflicts('worker:w-1'), 1);
  });

  test('bijli bill: pending edit ho to delete nahi; na ho to mit jaye', () async {
    await db.insert('utility_bills', {'name': 'WAPDA', 'dueDay': 10, 'createdAt': now, 'serverId': 'ub-1'});
    await db.insert('utility_bills', {'name': 'Gas', 'dueDay': 12, 'createdAt': now, 'serverId': 'ub-2'});
    await pending('utility_bill', 'ub-1');
    await applyUtilityBills(db, [
      {'serverId': 'ub-1', '_deleted': true},
      {'serverId': 'ub-2', '_deleted': true},
    ], nowMs: nowMs);
    expect(await db.query('utility_bills', where: "serverId = 'ub-1'"), hasLength(1));
    expect(await conflicts('utility_bill:ub-1'), 1);
    expect(await db.query('utility_bills', where: "serverId = 'ub-2'"), isEmpty);
  });
}
