import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/books_lock.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_ledger.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/sync/sync_queue_helper.dart';

/// Din band (books lock): band din tak ka bill / payment na bane, na badle, na wapas ho; naya din chalta rahe.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('PURE', () {
    test('isClosedAt: 0 = kuch band nahi; had shamil', () {
      expect(BooksLock.isClosedAt(100, 0), isFalse);
      expect(BooksLock.isClosedAt(100, 100), isTrue);
      expect(BooksLock.isClosedAt(99, 100), isTrue);
      expect(BooksLock.isClosedAt(101, 100), isFalse);
    });
    test('endOfDay: us din ka aakhri lamha', () {
      final e = BooksLock.endOfDay(DateTime(2026, 12, 5, 15, 30));
      expect(DateTime.fromMillisecondsSinceEpoch(e), DateTime(2026, 12, 5, 23, 59, 59, 999));
    });
    test('sab devices par sync hone wali setting', () {
      expect(SyncQueueHelper.isSyncedAppSettingKey(BooksLock.key), isTrue);
    });
  });

  group('repositories', () {
    late Directory tempDir;
    late Database db;
    final oldDay = DateTime(2026, 12, 1, 12).millisecondsSinceEpoch;
    final newDay = DateTime(2026, 12, 8, 12).millisecondsSinceEpoch;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = await Directory.systemTemp.createTemp('ah_books_lock_');
      await AppDatabase.instance.close();
      await databaseFactory.setDatabasesPath(tempDir.path);
      db = await AppDatabase.instance.database;
      Session.username = 'lock-admin';
      Session.role = 'admin';
      await db.insert('customers', {
        'name': 'Ali', 'phone': '', 'creditLimit': 0.0, 'openingBalance': 0.0, 'balance': 0.0, 'stuckBalance': 0.0,
        'updatedAt': 0, 'dirty': 1,
      });
      await db.insert('products',
          Product(barcode: 'rice', name: 'Rice', category: 'General', unit: 'pcs', cost: 40, salePrice: 60, stock: 100, openingStock: 100)
              .toMap());
      await StockLedger.logOpeningStock(db, 'rice', 100, unitCost: 40, now: oldDay - 1000);
    });

    tearDown(() async {
      await AppDatabase.instance.close();
      Session.username = null;
      Session.role = 'cashier';
      await tempDir.delete(recursive: true);
    });

    SaleLine line() => const SaleLine(itemName: 'Rice', barcode: 'rice', qty: 2, unit: 'pcs', unitPrice: 60, cost: 40, amount: 120);

    Future<String> sale(int at) => SaleRepository.instance.saveSale(
        lines: [line()], customerName: 'Ali', discountInput: 0, paidInput: 0, saleType: 'retail', saleDateMillis: at,
        overrideCreditLimit: true);

    Future<void> pay(int at, {String billRef = ''}) => PaymentRepository.instance.save(
        isCustomer: true, partyId: 1, partyName: 'Ali', amount: 20, method: 'Cash', note: '', dateMillis: at, billRef: billRef);

    test('band din: return / edit / purani tareekh ki payment / payment badalna — sab mana; hisaab wahi', () async {
      final oldInv = await sale(oldDay);
      await pay(oldDay);
      final balanceBefore = (await db.query('customers')).single['balance'];

      await BooksLock.closeThrough(DateTime(2026, 12, 5));
      expect(await BooksLock.closedUntil(), BooksLock.endOfDay(DateTime(2026, 12, 5)));

      await expectLater(SaleRepository.instance.returnSale(oldInv), throwsA(isA<BooksClosedException>()));
      await expectLater(
          SaleRepository.instance.saveSale(
              lines: [line()], customerName: 'Ali', discountInput: 0, paidInput: 0, saleType: 'retail',
              saleDateMillis: oldDay, overrideCreditLimit: true, editInvoice: oldInv),
          throwsA(isA<BooksClosedException>()));
      await expectLater(sale(oldDay), throwsA(isA<BooksClosedException>()), reason: 'band din par naya bill nahi');
      await expectLater(pay(oldDay), throwsA(isA<BooksClosedException>()));
      final p = Payment.fromMap((await db.query('payments')).single);
      await expectLater(
          PaymentRepository.instance.update(
              original: p, isCustomer: true, partyName: 'Ali', newAmount: 5, newMethod: 'Cash', newNote: '',
              newDateMillis: newDay, newBillRef: ''),
          throwsA(isA<BooksClosedException>()));
      await expectLater(PaymentRepository.instance.delete(payment: p, isCustomer: true), throwsA(isA<BooksClosedException>()));

      expect((await db.query('customers')).single['balance'], balanceBefore, reason: 'kuch nahi badla');
      expect((await db.query('sales', where: 'invoice = ?', whereArgs: [oldInv])).single['status'], 'active');
    });

    test('naya din chalta rahe; dobara kholne par purana bhi', () async {
      final oldInv = await sale(oldDay);
      await BooksLock.closeThrough(DateTime(2026, 12, 5));
      final newInv = await sale(newDay);
      await pay(newDay, billRef: newInv);
      await SaleRepository.instance.returnSale(newInv);

      await BooksLock.reopen();
      expect(await BooksLock.closedUntil(), 0);
      await SaleRepository.instance.returnSale(oldInv);
      expect((await db.query('sales', where: 'invoice = ?', whereArgs: [oldInv])).single['status'], 'returned');
    });

    test('sirf Admin band / khol sakta hai', () async {
      Session.role = 'cashier';
      await expectLater(BooksLock.closeThrough(DateTime(2026, 12, 5)), throwsStateError);
      await expectLater(BooksLock.reopen(), throwsStateError);
      expect(await BooksLock.closedUntil(), 0);
    });
  });
}
