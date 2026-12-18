@Tags(['smoke'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:ah_developer_kiryana_store/db/app_database.dart';
import 'package:ah_developer_kiryana_store/models/product.dart';
import 'package:ah_developer_kiryana_store/screens/galla_screen.dart';
import 'package:ah_developer_kiryana_store/screens/purchase_later_screen.dart';
import 'package:ah_developer_kiryana_store/screens/balance_history_screen.dart';
import 'package:ah_developer_kiryana_store/screens/shop_setup_screen.dart';
import 'package:ah_developer_kiryana_store/screens/estimates_screen.dart';
import 'package:ah_developer_kiryana_store/screens/customer_orders_screen.dart';
import 'package:ah_developer_kiryana_store/screens/supplier_performance_screen.dart';
import 'package:ah_developer_kiryana_store/screens/daily_report_screen.dart';
import 'package:ah_developer_kiryana_store/screens/amanat_loan_screen.dart';
import 'package:ah_developer_kiryana_store/screens/cash_screen.dart';
import 'package:ah_developer_kiryana_store/screens/day_book_screen.dart';
import 'package:ah_developer_kiryana_store/screens/expense_screen.dart';
import 'package:ah_developer_kiryana_store/screens/expiry_report_screen.dart';
import 'package:ah_developer_kiryana_store/screens/items_screen.dart';
import 'package:ah_developer_kiryana_store/screens/party_dashboard_screen.dart';
import 'package:ah_developer_kiryana_store/screens/party_transaction_screen.dart';
import 'package:ah_developer_kiryana_store/screens/payments_screen.dart';
import 'package:ah_developer_kiryana_store/screens/reports_screen.dart';
import 'package:ah_developer_kiryana_store/screens/stock_report_screen.dart';
import 'package:ah_developer_kiryana_store/screens/collection_hub_screen.dart';
import 'package:ah_developer_kiryana_store/screens/wasooli_run_screen.dart';
import 'package:ah_developer_kiryana_store/screens/expiry_claim_screen.dart';
import 'package:ah_developer_kiryana_store/screens/label_print_screen.dart';
import 'package:ah_developer_kiryana_store/screens/purchase_screen.dart';
import 'package:ah_developer_kiryana_store/screens/sale_screen.dart';
import 'package:ah_developer_kiryana_store/lan/lan_screen.dart';
import 'package:ah_developer_kiryana_store/mart/category_report_screen.dart';
import 'package:ah_developer_kiryana_store/mart/counter_screen.dart';
import 'package:ah_developer_kiryana_store/mart/loyalty_screen.dart';
import 'package:ah_developer_kiryana_store/mart/mart_hub_screen.dart';
import 'package:ah_developer_kiryana_store/mart/offers_screen.dart';
import 'package:ah_developer_kiryana_store/mart/scale_items_screen.dart';
import 'package:ah_developer_kiryana_store/services/session.dart';
import 'package:ah_developer_kiryana_store/theme/app_theme.dart';
import 'package:ah_developer_kiryana_store/theme/theme_manager.dart';

/// SMOKE: har ahem screen asal (khali + ek product) DB par KHULTI hai — koi exception / laal screen nahi.
/// Sale / Purchase ko part files mein todne (2026-12) ke baad ki hifazat: koi tabdeeli screen tode to yahan pakra jaye.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Session.username = 'smoke-admin';
    Session.role = 'admin';
  });

  tearDown(() async {
    Session.username = null;
    Session.role = 'cashier';
  });

  Future<void> openDb(WidgetTester tester) => tester.runAsync(() async {
        tempDir = await Directory.systemTemp.createTemp('ah_smoke_');
        await AppDatabase.instance.close();
        await databaseFactory.setDatabasesPath(tempDir.path);
        final db = await AppDatabase.instance.database;
        await db.insert('customers', {
          'id': 1,
          'name': 'Ali',
          'phone': '',
          'creditLimit': 0.0,
          'openingBalance': 500.0,
          'balance': 500.0,
          'stuckBalance': 0.0,
          'updatedAt': 0,
          'dirty': 1,
        });
        await db.insert(
            'products',
            const Product(barcode: 'P1', name: 'Sugar', category: 'General', unit: 'pcs', cost: 100, salePrice: 120, stock: 10)
                .toMap());
      });

  Future<void> closeDb(WidgetTester tester) => tester.runAsync(() async {
        await AppDatabase.instance.close();
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      });

  /// Screen kholo, DB ke async kaam ko asal waqt do, phir dekho koi exception to nahi aaya.
  /// [widthDp]: chhota phone 360, aam 415, tablet / PC 1280.
  Future<void> openScreen(WidgetTester tester, Widget screen, {double widthDp = 415, bool premium = false}) async {
    ThemeManager.mode.value = premium ? ThemeManager.darkMode : ThemeManager.lightMode;
    addTearDown(() => ThemeManager.mode.value = ThemeManager.lightMode);
    tester.view.devicePixelRatio = 2.6;
    tester.view.physicalSize = Size(widthDp * 2.6, (widthDp < 700 ? 900 : 800) * 2.6);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openDb(tester);
    // Ghaltiyan khud pakro: "overflow" (test ka font asal se bohat chaura hota hai — har huroof ek square,
    // is liye test mein overflow phone par zaroori nahi) sirf LOG mein `[OVERFLOW]` ke saath (kahan, kitna);
    // asal ghalti (exception / crash) par test fail.
    final errors = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.build(ThemeManager.palette, ThemeManager.palette != ThemeManager.light),
        home: screen,
      ));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    } finally {
      FlutterError.onError = previous;
    }
    bool isOverflow(FlutterErrorDetails e) => e.exceptionAsString().contains('overflowed');
    for (final e in errors.where(isOverflow)) {
      final where = e.toString().split('\n').where((l) => l.contains('file:///') && l.contains('/lib/')).take(2).join(' ');
      // ignore: avoid_print
      print('[OVERFLOW] ${screen.runtimeType} @${widthDp.round()}dp: ${e.exceptionAsString()} $where');
    }
    final real = errors.where((e) => !isOverflow(e)).toList();
    expect(real, isEmpty, reason: real.map((e) => e.toString()).join('\n\n'));
    expect(tester.takeException(), isNull);
    expect(find.byType(Scaffold), findsWidgets);
    // Band karo (dispose: timers / streams) aur draft-save jaise der wale timers nikal jane do.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
    await closeDb(tester);
  }

  testWidgets('Sale screen khulti hai', (t) => openScreen(t, const SaleScreen()));
  // Premium (Executive) theme — gehre rang / sunehre button: koi screen na toote.
  testWidgets('Premium: Sale', (t) => openScreen(t, const SaleScreen(), premium: true));
  testWidgets('Supplier Performance khulti hai', (t) => openScreen(t, const SupplierPerformanceScreen()));
  testWidgets('Premium: Reports', (t) => openScreen(t, const ReportsScreen(), premium: true));
  testWidgets('Premium: Customer ka khata', (t) => openScreen(t,
      const PartyTransactionScreen(partyId: 1, partyName: 'Ali', isCustomer: true), premium: true));
  testWidgets('Purchase screen khulti hai', (t) => openScreen(t, const PurchaseScreen()));
  testWidgets('Expiry Claim screen khulti hai', (t) => openScreen(t, const ExpiryClaimScreen()));
  testWidgets('Stickers screen khulti hai', (t) => openScreen(t, const LabelPrintScreen()));
  testWidgets('Din / Hafta / Mahina report khulti hai', (t) => openScreen(t, const DailyReportScreen()));

  // Chhota phone (360dp) — tang jagah par overflow pakarne ke liye.
  testWidgets('Sale screen chhote phone par', (t) => openScreen(t, const SaleScreen(), widthDp: 360));
  testWidgets('Purchase screen chhote phone par', (t) => openScreen(t, const PurchaseScreen(), widthDp: 360));
  // Tablet / PC chaurai.
  testWidgets('Sale screen tablet par', (t) => openScreen(t, const SaleScreen(), widthDp: 1280));

  testWidgets('Items', (t) => openScreen(t, const ItemsScreen()));
  testWidgets('Reports', (t) => openScreen(t, const ReportsScreen()));
  testWidgets('Customers & Suppliers', (t) => openScreen(t, const PartyDashboardScreen()));
  testWidgets('Customer ka khata', (t) => openScreen(t,
      const PartyTransactionScreen(partyId: 1, partyName: 'Ali', isCustomer: true)));
  testWidgets('Cash & Bank', (t) => openScreen(t, const CashScreen()));
  testWidgets('Expense', (t) => openScreen(t, const ExpenseScreen()));
  testWidgets('Stock report', (t) => openScreen(t, const StockReportScreen()));
  testWidgets('Low stock', (t) => openScreen(t, const StockReportScreen(lowStockOnly: true)));
  testWidgets('Expiry report', (t) => openScreen(t, const ExpiryReportScreen()));
  // WasooliScreen ka apna Scaffold nahi — app mein hamesha Collections (CollectionHubScreen) ke andar khulti hai.
  testWidgets('Wasooli (Collections)', (t) => openScreen(t, const CollectionHubScreen()));
  testWidgets('Wasooli shuru karo (ek ek party)', (t) => openScreen(t, const WasooliRunScreen()));
  testWidgets('Day book', (t) => openScreen(t, const DayBookScreen()));
  testWidgets('Galla (Cash + Register + Day book tabs)', (t) => openScreen(t, const GallaScreen()));
  testWidgets('Galla: Cash tab se', (t) => openScreen(t, const GallaScreen(initial: GallaTab.cash)));
  testWidgets('Goods to receive (purchase baad mein aayega)', (t) => openScreen(t, const PurchaseLaterScreen()));
  testWidgets('Goods coming later: ek bill', (t) => openScreen(t, const PurchaseLaterMarkScreen(billNo: 'NAHI')));
  testWidgets('Balance history (audit trail)', (t) => openScreen(t, const BalanceHistoryScreen(isCustomer: true, partyId: 1)));
  testWidgets('Shop setup wizard', (t) => openScreen(t, const ShopSetupScreen()));
  testWidgets('Estimates', (t) => openScreen(t, const EstimatesScreen()));
  testWidgets('Orders', (t) => openScreen(t, const CustomerOrdersScreen()));
  testWidgets('Payments report', (t) => openScreen(t, const PaymentsScreen()));
  testWidgets('Amanat / Qarz', (t) => openScreen(t, const AmanatLoanScreen()));

  // Hanna Mart
  testWidgets('Mart Tools', (t) => openScreen(t, const MartHubScreen()));
  testWidgets('Mart Settings', (t) => openScreen(t, const MartSettingsScreen()));
  testWidgets('Offers', (t) => openScreen(t, const OffersScreen()));
  testWidgets('New offer', (t) => openScreen(t, const OfferEditScreen()));
  testWidgets('Loyalty', (t) => openScreen(t, const LoyaltyScreen()));
  testWidgets('Counter & Shift', (t) => openScreen(t, const CounterScreen()));
  testWidgets('Category report', (t) => openScreen(t, const CategoryReportScreen()));
  testWidgets('Scale items', (t) => openScreen(t, const ScaleItemsScreen()));
  testWidgets('Premium: Counter & Shift', (t) => openScreen(t, const CounterScreen(), premium: true));
  testWidgets('WiFi Server', (t) => openScreen(t, const LanScreen()));
}
