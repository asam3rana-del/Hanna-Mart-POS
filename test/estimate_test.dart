import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/estimate_repository.dart';
import 'package:ah_developer_kiryana_store/db/sale_repository.dart';
import 'package:ah_developer_kiryana_store/services/sale_hold_recall.dart';
import 'package:ah_developer_kiryana_store/utils/estimate_slip.dart';

/// ESTIMATE: sirf kaghaz — stock / khata / sales par koi asar nahi; Hold list mein nahi milta; hisaab Sale jaisa.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_estimate_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  HeldSaleDraft draft({String customer = 'Ali', String discount = '20.4'}) => HeldSaleDraft(
        customerName: customer,
        isWholesale: false,
        isCash: false,
        discountText: discount,
        lines: const [
          SaleLine(itemName: 'RICE', barcode: 'rice', qty: 2, unit: 'kg', unitPrice: 250, cost: 200, amount: 500),
          SaleLine(itemName: 'SUGAR', barcode: 'sugar', qty: 1.5, unit: 'kg', unitPrice: 160, cost: 140, amount: 240),
        ],
      );

  Future<int> count(String table) async => (await db.query(table)).length;

  test('save => list mein; stock / sales / khata / payments par koi asar nahi', () async {
    final before = {for (final t in ['sales', 'sale_items', 'payments', 'stock_movements']) t: await count(t)};
    final e = await EstimateRepository.instance.save(draft(), now: DateTime(2026, 12, 9, 14, 32));
    expect(e.number, 'EST-261209-1432');
    expect(e.id.startsWith(kEstimatePrefix), isTrue);
    final all = await EstimateRepository.instance.all();
    expect(all.single.customerName, 'Ali');
    expect(all.single.draft.lines.length, 2);
    for (final t in before.keys) {
      expect(await count(t), before[t], reason: '$t badla');
    }
  });

  test('Hold / Recall list mein estimate nahi; estimates list mein hold nahi', () async {
    await EstimateRepository.instance.save(draft());
    await SaleRepository.instance.holdBill(encodeHold(draft(customer: 'Hold wala')));
    expect((await SaleRepository.instance.heldBills()).length, 1);
    final ests = await EstimateRepository.instance.all();
    expect(ests.length, 1);
    expect(ests.single.customerName, 'Ali');
  });

  test('delete sirf estimate mitata hai (Hold id de kar bhi kuch nahi mit-ta)', () async {
    final e = await EstimateRepository.instance.save(draft());
    await SaleRepository.instance.holdBill(encodeHold(draft()));
    final hold = (await SaleRepository.instance.heldBills()).single;
    await EstimateRepository.instance.delete(hold.holdId);
    expect((await SaleRepository.instance.heldBills()).length, 1);
    await EstimateRepository.instance.delete(e.id);
    expect(await EstimateRepository.instance.all(), isEmpty);
  });

  test('ek hi waqt par do estimate => alag id', () async {
    final t = DateTime(2026, 12, 9, 10);
    final a = await EstimateRepository.instance.save(draft(), now: t);
    final b = await EstimateRepository.instance.save(draft(), now: t);
    expect(a.id == b.id, isFalse);
    expect((await EstimateRepository.instance.all()).length, 2);
  });

  test('khali estimate nahi banta', () async {
    expect(
      () => EstimateRepository.instance.save(
          const HeldSaleDraft(customerName: '', isWholesale: false, isCash: true, discountText: '', lines: [])),
      throwsArgumentError,
    );
  });

  test('totals Sale jaise (discount, poore rupay par) + PDF data', () async {
    final e = await EstimateRepository.instance.save(draft(), now: DateTime(2026, 12, 9, 9, 5));
    expect(e.totals.subtotal, 740);
    expect(e.totals.total, 720); // 740 - 20.4 = 719.6 => 720
    final d = estimateSlipData(e, shopName: 'Hanna Store');
    expect(d.title, 'ESTIMATE');
    expect(d.partyName, 'Ali');
    expect(d.footer, estimateFooter);
    expect(d.blocks.single.rows.length, 2);
    expect(d.blocks.single.lines.last.value, 'Rs 720');
    final txt = estimateText(e, shopName: 'Hanna Store');
    expect(txt, contains('EST-261209-0905'));
    expect(txt, contains('Estimated total: Rs 720'));
  });
}
