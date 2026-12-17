import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/payment_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_history_repository.dart';
import 'package:ah_developer_kiryana_store/db/purchase_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/db/stock_ledger.dart';
import 'package:ah_developer_kiryana_store/models/misc_entities.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// HISAAB FUZZ TEST (Dec 2026): asal repositories ke zariye random kaam — sale (nayi / edit), poori / aadhi
/// return, delete, payment (alag / bill se judi, badalna, mitana), purchase, purchase return, supplier payment —
/// aashariya raqam ke saath. HAR qadam ke baad do qaide:
///  1) har customer / supplier ka stored balance == bills + payments se bana khata (recalculate dry-run: 0 farq);
///  2) har product ka stock == stock_movements ka jor.
/// Koi kaam qaide se mana ho (exception) to bhi dono qaide wese hi (transaction wapas). Seed pakke — CI par
/// hamesha wahi silsila; fail ho to seed + qadam + kaam message mein.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final t0 = DateTime(2026, 11, 1).millisecondsSinceEpoch;
  const customers = ['Ali', 'Bilal', 'Chand'];
  const suppliers = ['Bashir Traders', 'Daud & Sons'];
  const products = ['rice', 'dal'];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_ledger_fuzz_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    Session.username = 'fuzz-admin';
    Session.role = 'admin';
    for (final (i, n) in customers.indexed) {
      await db.insert('customers', {
        'name': n, 'phone': '', 'creditLimit': 0.0, 'openingBalance': i * 125.5, 'balance': 0.0, // app jaisa: stored = sirf running, opening alag
        'stuckBalance': 0.0, 'updatedAt': t0, 'dirty': 1,
      });
    }
    for (final (i, n) in suppliers.indexed) {
      await db.insert('suppliers', {
        'name': n, 'phone': '', 'openingBalance': i * 300.25, 'balance': 0.0, 'updatedAt': t0, 'dirty': 1,
      });
    }
    for (final b in products) {
      await db.insert(
          'products',
          Product(barcode: b, name: b.toUpperCase(), category: 'General', unit: 'pcs', cost: 40, salePrice: 60,
                  stock: 100000, openingStock: 100000)
              .toMap());
      await StockLedger.logOpeningStock(db, b, 100000, unitCost: 40, now: t0);
    }
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    Session.username = null;
    Session.role = 'cashier';
    await tempDir.delete(recursive: true);
  });

  Future<void> checkInvariants(String where) async {
    final r = await PartyRepository.instance.recalculateBalances(dryRun: true);
    expect((r.customersFixed, r.suppliersFixed), (0, 0), reason: 'Balance != khata @ $where');
    for (final t in const ['customers', 'suppliers']) {
      final bad = await db.rawQuery('SELECT id FROM $t WHERE balance IS NULL');
      expect(bad, isEmpty, reason: '$t balance NULL @ $where');
    }
    for (final b in products) {
      final stock = ((await db.query('products', columns: ['stock'], where: 'barcode = ?', whereArgs: [b])).single['stock']
              as num)
          .toDouble();
      final moves = ((await db.rawQuery('SELECT COALESCE(SUM(qty), 0) AS s FROM stock_movements WHERE barcode = ?', [b]))
              .single['s'] as num)
          .toDouble();
      expect((stock - moves).abs() < 1e-6, isTrue, reason: 'Stock $b: $stock != movements $moves @ $where');
    }
  }

  for (final seed in const [11, 29, 47, 83]) {
    test('random silsila (seed $seed): har qadam par balance == khata, stock == movements', () async {
      final rnd = Random(seed);
      double money(int maxQuarter) => (rnd.nextInt(maxQuarter) + 1) / 4; // 0.25 ke qadam — aashariya raqam
      T pick<T>(List<T> l) => l[rnd.nextInt(l.length)];
      var ok = 0;
      final log = <String>[];

      for (var step = 0; step < 60; step++) {
        final when = t0 + (step + 1) * 60000;
        final op = rnd.nextInt(10);
        String what = 'op$op';
        try {
          final sales = await db.query('sales', where: "status = 'active' AND customerId IS NOT NULL");
          final purchases = await db.query('purchases', where: "status = 'active'");
          final payments = await db.query('payments');
          switch (op) {
            case 0 || 1: // nayi sale (udhaar / aadha / poora paid)
              final lines = [
                for (var i = 0; i < 1 + rnd.nextInt(2); i++)
                  () {
                    final qty = (1 + rnd.nextInt(4)).toDouble();
                    final rate = money(800);
                    return SaleLine(
                        itemName: 'X', barcode: pick(products), qty: qty, unit: 'pcs', unitPrice: rate, cost: 40,
                        amount: qty * rate);
                  }(),
              ];
              final total = lines.fold<double>(0, (s, l) => s + l.amount);
              final paid = (total * rnd.nextInt(3) / 2).floorToDouble();
              what = 'sale total=$total paid=$paid';
              await SaleRepository.instance.saveSale(
                  lines: lines, customerName: pick(customers), discountInput: 0, paidInput: paid, saleType: 'retail',
                  saleDateMillis: when, overrideCreditLimit: true);
            case 2: // sale edit (wahi customer, nayi lines / paid)
              if (sales.isEmpty) continue;
              final s = pick(sales);
              final cust = (await db.query('customers', where: 'id = ?', whereArgs: [s['customerId']])).single['name']
                  as String;
              final qty = (1 + rnd.nextInt(5)).toDouble();
              final rate = money(600);
              what = 'edit ${s['invoice']}';
              await SaleRepository.instance.saveSale(
                  lines: [
                    SaleLine(itemName: 'X', barcode: pick(products), qty: qty, unit: 'pcs', unitPrice: rate, cost: 40,
                        amount: qty * rate)
                  ],
                  customerName: cust,
                  discountInput: 0,
                  paidInput: (qty * rate / 3).floorToDouble(),
                  saleType: 'retail',
                  saleDateMillis: s['createdAt'] as int,
                  overrideCreditLimit: true,
                  editInvoice: s['invoice'] as String);
            case 3: // poori ya aadhi sale return
              if (sales.isEmpty) continue;
              final inv = pick(sales)['invoice'] as String;
              if (rnd.nextBool()) {
                what = 'return all $inv';
                await SaleRepository.instance.returnSale(inv);
              } else {
                final items = await db.query('sale_items', where: 'invoice = ?', whereArgs: [inv]);
                final it = pick(items);
                final q = (it['qty'] as num).toDouble();
                what = 'return part $inv';
                await SaleRepository.instance.returnSaleItems(inv, {(it['id'] as num).toInt(): q > 1 ? q - 1 : q});
              }
            case 4: // customer payment (alag ya bill se judi)
              final cid = 1 + rnd.nextInt(customers.length);
              final linked = sales.where((s) => s['customerId'] == cid).toList();
              final billRef = linked.isNotEmpty && rnd.nextBool() ? pick(linked)['invoice'] as String : '';
              what = 'pay customer $cid bill=$billRef';
              await PaymentRepository.instance.save(
                  isCustomer: true, partyId: cid, partyName: customers[cid - 1], amount: money(400), method: 'Cash',
                  note: '', dateMillis: when, billRef: billRef);
            case 5: // payment badlo
              if (payments.isEmpty) continue;
              final p = Payment.fromMap(pick(payments));
              what = 'update payment ${p.reference}';
              await PaymentRepository.instance.update(
                  original: p, isCustomer: p.partyType == 'customer', partyName: 'x', newAmount: money(300),
                  newMethod: 'Cash', newNote: '', newDateMillis: p.createdAt, newBillRef: p.billReference);
            case 6: // payment mitao
              if (payments.isEmpty) continue;
              final p = Payment.fromMap(pick(payments));
              what = 'delete payment ${p.reference}';
              await PaymentRepository.instance.delete(payment: p, isCustomer: p.partyType == 'customer');
            case 7: // purchase
              final qty = (1 + rnd.nextInt(6)).toDouble();
              final rate = money(300);
              what = 'purchase';
              await PurchaseRepository.instance.savePurchase(
                  supplierName: pick(suppliers),
                  lines: [PurchaseLine(itemName: 'X', barcode: pick(products), qty: qty, unit: 'pcs', rate: rate, amount: qty * rate)],
                  amountPaid: (qty * rate * rnd.nextInt(3) / 2).floorToDouble(),
                  purchaseDateMillis: when);
            case 8: // purchase return (aadhi / poori line)
              if (purchases.isEmpty) continue;
              final bill = pick(purchases)['billNo'] as String;
              final items = await db.query('purchase_items', where: 'billNo = ?', whereArgs: [bill]);
              final it = pick(items);
              final q = (it['qty'] as num).toDouble();
              what = 'purchase return $bill';
              await PurchaseHistoryRepository.instance.returnItems(bill, {(it['id'] as num).toInt(): rnd.nextBool() ? q : 1});
            default: // supplier payment
              final sid = 1 + rnd.nextInt(suppliers.length);
              final linked = purchases.where((p) => p['supplierId'] == sid).toList();
              final billRef = linked.isNotEmpty && rnd.nextBool() ? pick(linked)['billNo'] as String : '';
              what = 'pay supplier $sid bill=$billRef';
              await PaymentRepository.instance.save(
                  isCustomer: false, partyId: sid, partyName: suppliers[sid - 1], amount: money(400), method: 'Cash',
                  note: '', dateMillis: when, billRef: billRef);
          }
          ok++;
          log.add('$step ✓ $what');
        } catch (e) {
          // Qaide se mana (e.g. ziada return) — theek, lekin hisaab bigarna NAHI chahiye.
          log.add('$step ✗ $what: ${e.toString().split('\n').first}');
        }
        await checkInvariants('seed $seed, qadam $step ($what)\n${log.skip(log.length > 8 ? log.length - 8 : 0).join('\n')}');
      }
      expect(ok, greaterThan(30), reason: 'Kaafi kaam kamyab hone chahiye (warna test kuch nahi parakh raha):\n${log.join('\n')}');
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}
