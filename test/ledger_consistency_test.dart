import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/db/daily_bills_repository.dart';
import 'package:ah_developer_kiryana_store/db/party_reports_repository.dart';
import 'package:ah_developer_kiryana_store/db/party_repository.dart';
import 'package:ah_developer_kiryana_store/db/read_scope.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';

/// HISAAB KA CROSS-CHECK: customer ka baqaya 3 jagah alag code se banta hai —
///  (1) khata / party list (live ledger + opening + stuck),
///  (2) bill par "pichhla baqaya" (balanceBeforeBill),
///  (3) Daily Bill (buildDailyParty; stuck jaan kar shamil NAHI).
/// Teeno ek hi qaide par chalne chahiyen: wapas bill nahi, bill se juri payment dobara nahi. Kabhi ek badla aur
/// doosra nahi to ye test pakarta hai (number user ko alag alag na dikhen).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;
  late Database db;
  final today = DateTime(2026, 12, 8, 12);
  int at(int daysAgo) => today.subtract(Duration(days: daysAgo)).millisecondsSinceEpoch;

  setUp(() async {
    // Party reports (Daily Bill ka data) sirf admin / manager — app jaisa.
    Session.username = 'ledger-test-admin';
    Session.role = 'admin';
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('ah_ledger_');
    await AppDatabase.instance.close();
    await databaseFactory.setDatabasesPath(tempDir.path);
    db = await AppDatabase.instance.database;
    await db.insert('customers', {'id': 1, 'name': 'Ali', 'phone': '', 'openingBalance': 500.0, 'stuckBalance': 100.0});
    Future<void> sale(String inv, int when, double total, double paid, {String status = 'active'}) =>
        db.insert('sales', {
          'invoice': inv,
          'customerId': 1,
          'subtotal': total,
          'discount': 0.0,
          'tax': 0.0,
          'total': total,
          'paid': paid,
          'paymentMethod': 'cash',
          'createdAt': when,
          'status': status,
        });
    Future<void> pay(String ref, int when, double amount, {String billRef = ''}) => db.insert('payments', {
          'reference': ref,
          'billReference': billRef,
          'partyType': 'customer',
          'partyId': 1,
          'amount': amount,
          'method': 'cash',
          'createdAt': when,
        });
    await sale('S1', at(2), 1000, 300); // +700
    await sale('S2', at(1), 400, 400, status: 'returned'); // wapas: shumar nahi
    await pay('PAY-1', at(1), 200); // alag payment: -200
    await sale('S3', at(0), 600, 100); // aaj: +500
    await pay('PAY-2', at(0), 100, billRef: 'S3'); // S3 ke andar wali — paid mein pehle se, dobara nahi
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  tearDown(() {
    Session.username = null;
    Session.role = 'cashier';
  });

  test('khata = pichhla baqaya + bill = Daily Bill + stuck', () async {
    final live = (await PartyRepository.instance.liveCustomerBalances())[1]!;
    final closing = partyClosing(opening: 500, running: live, stuck: 100);
    expect(closing, 1600); // 500 + 100 + 700 - 200 + 500

    final before = await PartyRepository.instance
        .balanceBeforeBill(isCustomer: true, partyId: 1, billRef: 'S3', billDate: today);
    expect(before, 1100);
    expect(before + (600 - 100), closing, reason: 'bill par pichhla + is bill ka baqi = khata');

    final daily = buildDailyParty(
      id: 1,
      name: 'Ali',
      opening: 500,
      bills: await PartyReportsRepository.instance.bills(isCustomer: true, id: 1),
      payments: await PartyReportsRepository.instance.payments(isCustomer: true, id: 1),
      dayStart: DateTime(2026, 12, 8).millisecondsSinceEpoch,
      dayEnd: DateTime(2026, 12, 9).millisecondsSinceEpoch,
    )!;
    expect(daily.previousBalance, 1000);
    expect(daily.closingBalance, closing - 100, reason: 'Daily Bill mein stuck jaan kar nahi (pehle jaisa)');
    expect(daily.bills.map((b) => b.invoice), ['S3']);
    expect(daily.payments, isEmpty, reason: 'S3 wali payment bill ke andar gini gayi');
  });

  test('ReadScope ke andar bhi wahi number (Dashboard / party list ka tez rasta)', () async {
    final outside = (await PartyRepository.instance.liveCustomerBalances())[1];
    final inside = await ReadScope.run(() async {
      final a = (await PartyRepository.instance.liveCustomerBalances())[1];
      final b = (await PartyRepository.instance.liveCustomerBalances())[1];
      expect(a, b);
      return a;
    });
    expect(inside, outside);
  });

  test('ReadScope khatam => naya data taza parha jata hai (purana number nahi)', () async {
    final first = await ReadScope.run(() async => (await PartyRepository.instance.liveCustomerBalances())[1]);
    await db.insert('payments', {
      'reference': 'PAY-3', 'billReference': '', 'partyType': 'customer', 'partyId': 1, 'amount': 50.0,
      'method': 'cash', 'createdAt': at(0),
    });
    final second = await ReadScope.run(() async => (await PartyRepository.instance.liveCustomerBalances())[1]);
    expect(second, first! - 50);
  });
}
