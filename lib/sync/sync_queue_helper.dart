import 'dart:async';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'branch_config_store.dart';
import 'device_tag.dart';

/// Product delete roki gayi (pending sync) — toString == message, taake toast mein "Bad state:" na aaye.
class ProductDeleteBlockedException implements Exception {
  final String message;
  const ProductDeleteBlockedException(this.message);
  @override
  String toString() => message;
}

/// Kotlin `SyncQueueHelper.kt` — Firestore schema Android jaisa (dono apps ek backend).
///
/// Har `enqueueX` DB se taaza row parh kar Android wala payload banata hai aur `sync_queue` mein likhta
/// hai. Hamesha usi transaction ke `DatabaseExecutor` par chalayein jis mein data badla ho (Kotlin ki
/// tarah: pehle likho, phir enqueue — payload row + items abhi ki halat se banta hai).
///
/// FARQ (Kotlin se, jaan boojh kar):
///  * Entity id "serverId-preferred": row par pehle se serverId ho to wahi (doosre device se pull hui
///    row ko edit karne par naya duplicate document nahi banta); warna `<type>:<DeviceTag>-<localId>`.
///    Kotlin ye sirf payment/expense/cash/shell ke liye karta hai, baqi ke liye har baar apne device ka
///    id dobara banata tha (pulled row edit => duplicate). Apni bani rows ke liye dono barabar hain.
///  * `saleUid` / `lineUid` / `purchaseUid` payload mein nahi (Flutter schema mein column nahi;
///    Android pull khali uid par naya random banata hai).
///  * Purchase payload mein extra `dueDate` + `supplierInvoiceNo`, sale mein `dueDate` (Android unhein
///    ignore karta hai; Flutter pull unhein wapas laata hai).
///  * Payment ka `partyServerId` local column mein nahi — enqueue ke waqt party ki row se nikalta hai.
class SyncQueueHelper {
  SyncQueueHelper._();

  /// Sirf yeh app_settings keys sync hoti hain (baaqi device-specific: printer, login_method ...).
  static const Set<String> syncedAppSettingKeys = {
    'shop_name', 'shop_owner', 'shop_phone', 'shop_address', 'receipt_footer', 'currency', 'tax_percent',
    'payment_info', // Raast / JazzCash / bank — wasooli reminders ke neeche (PaymentInfo)
    'books_closed_until', // Din band (BooksLock) — sab devices par ek hi had
  };

  /// Har customer order apni alag key (`customer_order:<deviceTag>-<millis>`) — dekhein models/customer_order.dart.
  static const String customerOrderKeyPrefix = 'customer_order:';

  /// Hanna Mart ka data (offers, loyalty, counters, shifts, config) — `lib/mart/mart_repository.dart`.
  static const String martKeyPrefix = 'mart:';

  /// Sync hone wali app_settings key? (fixed whitelist + customer orders + Mart).
  static bool isSyncedAppSettingKey(String key) =>
      syncedAppSettingKeys.contains(key) ||
      (key.startsWith(customerOrderKeyPrefix) && key.length > customerOrderKeyPrefix.length) ||
      (key.startsWith(martKeyPrefix) && key.length > martKeyPrefix.length);

  // ------------------------------------------------------------------ ids

  /// Recycle Bin restore ke dauran `runZoned(..., zoneValues: {kRestoreZoneKey: true})` se set hota hai.
  static const Symbol kRestoreZoneKey = #recycleBinRestore;

  static String _tag() => DeviceTag.current;

  /// serverId ho to wahi, warna `<prefix><tag>-<id>`.
  static String _own(String prefix, Map<String, Object?> row) {
    final sid = row['serverId'];
    if (sid is String && sid.trim().isNotEmpty) return sid;
    return '$prefix${_tag()}-${row['id']}';
  }

  static String customerEntityId(Map<String, Object?> r) => _own('customer:', r);
  static String supplierEntityId(Map<String, Object?> r) => _own('supplier:', r);
  static String productEntityId(Map<String, Object?> r) => r['barcode'] as String;
  static String saleEntityId(String invoice) => 'sale:$invoice';
  static String purchaseEntityId(String billNo) => 'purchase:$billNo';
  static String paymentEntityId(Map<String, Object?> r) => _own('payment:', r);
  static String expenseEntityId(Map<String, Object?> r) => _own('expense:', r);
  static String cashTransactionEntityId(Map<String, Object?> r) => _own('cash_transaction:', r);
  static String userEntityId(String username) => 'user:$username';
  static String zakatYearEntityId(Map<String, Object?> r) => _own('zakat_year:', r);
  static String zakatPaymentEntityId(Map<String, Object?> r) => _own('zakat_payment:', r);
  static String returnEntityId(Map<String, Object?> r) => _own('return:', r);
  static String stockMovementEntityId(Map<String, Object?> r) => _own('stock_movement:', r);
  static String cashRegisterEntityId(String date) => date;
  static String appSettingEntityId(String key) => key;
  static String unitEntityId(String name) => name;
  static String categoryEntityId(String name) => name;
  static String shellCustomerEntityId(Map<String, Object?> r) => _own('shell_customer:', r);
  static String shellTransactionEntityId(Map<String, Object?> r) => _own('shell_transaction:', r);
  static String shopEmptyShellLogEntityId(Map<String, Object?> r) => _own('shop_empty_shell_log:', r);
  static String workerEntityId(Map<String, Object?> r) => _own('worker:', r);
  static String workerAdvanceEntityId(Map<String, Object?> r) => _own('worker_advance:', r);
  static String workerSalaryPaymentEntityId(Map<String, Object?> r) => _own('worker_salary_payment:', r);

  /// Hazri ki chabi (worker + din) khud hi pehchan hai, is liye har device par ek jaisi id banti hai.
  static String workerAttendanceEntityId(String workerSid, String day) => 'worker_attendance:$workerSid|$day';

  static String shopRentEntityId(Map<String, Object?> r) => _own('shop_rent:', r);

  /// Mahine ka rent charge (dukaan + mahina) khud hi pehchan hai: do device ek hi mahine ka charge banayen to
  /// cloud par ek hi doc bane (do charge nahi). Baqi ledger entries (payment/advance/applied) `_own` id lete hain.
  static String shopRentChargeEntityId(String shopSid, String ym) => 'shop_rent_charge:$shopSid|$ym';

  static String utilityBillEntityId(Map<String, Object?> r) => _own('utility_bill:', r);

  /// Due Reminders follow-up entry (har baat / reminder / wada ek alag doc). Party ka local id doosre device par
  /// alag hota hai, is liye payload mein party ki `partyServerId` jati hai.
  static String dueFollowupEntityId(Map<String, Object?> r) => _own('due_followup:', r);

  /// Bill ka ek mahina (bill + `YYYY-MM`) khud hi pehchan hai: do device ek hi mahine ki payment karein to cloud
  /// par ek hi doc bane (double payment na ho).
  static String utilityBillPaymentEntityId(String billSid, String month) => 'utility_bill_payment:$billSid|$month';

  static String shopRentEntryEntityId(Map<String, Object?> r, String shopSid) =>
      _s(r['kind']) == 'charge' ? shopRentChargeEntityId(shopSid, _s(r['ym'])) : _own('shop_rent_entry:', r);

  // -------------------------------------------------------------- plumbing

  /// Test/main() inject karte hain; `now` aur `branch` payload stamp ke liye.
  static int Function() nowMs = () => DateTime.now().millisecondsSinceEpoch;
  static String Function() branchId = () => BranchConfigStore.current;

  /// Enqueue ke baad sync chalane ki koshish (Kotlin `trigger`). main() mein
  /// `SyncHelperHooks.onQueued = SyncWorker.instance.triggerNow`. Debounce: transaction khatam hone ka
  /// intezar (2 s), aur burst mein sirf ek baar.
  static void Function()? onQueued;
  static Timer? _debounce;
  static Duration triggerDelay = const Duration(seconds: 2);

  static void _scheduleTrigger() {
    final cb = onQueued;
    if (cb == null) return;
    _debounce?.cancel();
    _debounce = Timer(triggerDelay, cb);
  }

  static String _s(Object? v) => v is String ? v : '';
  static bool _b(Object? v) => v == 1 || v == true;

  /// Kotlin `enqueue()`. `payload` JSON ban kar `payloadJson` mein.
  static Future<void> enqueue(
    DatabaseExecutor ex,
    String entityType,
    String entityId,
    String operation,
    Map<String, Object?> payload,
  ) async {
    // Recycle Bin restore: upsert par `_restore` nishan (push par cloud ka tombstone hata deta hai) aur
    // isi record ka abhi tak push na hua delete queue se nikal do (warna restore ke baad cloud par delete jata).
    if (operation == 'upsert' && Zone.current[kRestoreZoneKey] == true) {
      await ex.delete(
        'sync_queue',
        where: "syncedAt IS NULL AND operation = 'delete' AND entityType = ? AND entityId = ?",
        whereArgs: [entityType, entityId],
      );
      payload = {...payload, '_restore': true};
    }
    await ex.insert('sync_queue', {
      'entityType': entityType,
      'entityId': entityId,
      'operation': operation,
      'payloadJson': jsonEncode(payload),
      'createdAt': nowMs(),
      'retryCount': 0,
    });
    _scheduleTrigger();
  }

  static Map<String, Object?> _stamp(Map<String, Object?> m) =>
      {...m, 'updatedAt': nowMs(), 'branchId': branchId()};

  static Future<Map<String, Object?>?> _row(
      DatabaseExecutor ex, String table, String col, Object value) async {
    final r = await ex.query(table, where: '$col = ?', whereArgs: [value], limit: 1);
    return r.isEmpty ? null : Map<String, Object?>.from(r.first);
  }

  /// Row par serverId nahi ya alag ho to `entityId` laga do (self-duplication FIX: apni push hui row
  /// agli pull par dobara "naye" ki tarah insert na ho). `dirty` ko nahi chhoota.
  static Future<void> _stampServerId(
      DatabaseExecutor ex, String table, Map<String, Object?> row, String entityId) async {
    if (row['serverId'] == entityId) return;
    await ex.update(table, {'serverId': entityId}, where: 'id = ?', whereArgs: [row['id']]);
    row['serverId'] = entityId;
  }

  // -------------------------------------------------------- payload builders

  static Map<String, Object?> customerPayload(Map<String, Object?> c) => _stamp({
        'serverId': customerEntityId(c),
        'name': c['name'],
        'phone': c['phone'],
        // "balance" jaan boojh kar nahi — sirf increment_balance se (conflict-safe sync).
        'creditLimit': c['creditLimit'],
        'openingBalance': c['openingBalance'],
        // Stuck Balance: plain snapshot (sales/payments se nahi hilta).
        'stuckBalance': c['stuckBalance'],
        'rateType': c['rateType'] ?? '',
        'dueDays': c['dueDays'] ?? 0,
        'kind': c['kind'] ?? '',
        'returnDate': c['returnDate'] ?? 0,
        'returnEntries': c['returnEntries'] ?? '',
        'returnLog': c['returnLog'] ?? '',
        'paySchedule': c['paySchedule'] ?? '',
        'qistPlan': c['qistPlan'] ?? '',
        'subAccounts': c['subAccounts'] ?? '',
      });

  static Map<String, Object?> supplierPayload(Map<String, Object?> s) => _stamp({
        'serverId': supplierEntityId(s),
        'name': s['name'],
        'phone': s['phone'],
        'openingBalance': s['openingBalance'],
      });

  static Map<String, Object?> productPayload(Map<String, Object?> p) => _stamp({
        'barcode': productEntityId(p),
        'name': p['name'],
        'category': p['category'],
        'cost': p['cost'],
        'salePrice': p['salePrice'],
        'wholesalePrice': p['wholesalePrice'],
        'shopkeeperPrice': p['shopkeeperPrice'] ?? 0,
        'ratesAt': p['ratesAt'] ?? 0,
        'bulkPrice': p['bulkPrice'] ?? 0,
        'bulkMinQty': p['bulkMinQty'] ?? 0,
        'wholesaleBulkPrice': p['wholesaleBulkPrice'] ?? 0,
        'wholesaleBulkMinQty': p['wholesaleBulkMinQty'] ?? 0,
        'reorderLevel': p['reorderLevel'],
        'expiry': p['expiry'],
        'unit': p['unit'],
        'unitSize': p['unitSize'],
        'unitNote': p['unitNote'],
        'secondaryUnit': p['secondaryUnit'],
        'secondaryUnitQty': p['secondaryUnitQty'],
        'tertiaryUnit': p['tertiaryUnit'],
        'tertiaryUnitQty': p['tertiaryUnitQty'],
        'defaultUnitIndex': p['defaultUnitIndex'],
        'quickSaleDefaultUnitIndex': p['quickSaleDefaultUnitIndex'],
        'searchTag': p['searchTag'],
        // "stock" / "openingStock" jaan boojh kar nahi — sirf increment_stock se.
      });

  static Map<String, Object?> unitPayload(String name) => _stamp({'name': name});
  static Map<String, Object?> categoryPayload(String name) => _stamp({'name': name});

  static Map<String, Object?> zakatYearPayload(Map<String, Object?> y) => _stamp({
        'serverId': zakatYearEntityId(y),
        'startDate': y['startDate'],
        'endDate': y['endDate'],
        'assetsSnapshot': y['assetsSnapshot'],
        'totalPayable': y['totalPayable'],
        'currency': y['currency'],
        'calendarType': y['calendarType'],
        'createdAt': y['createdAt'],
      });

  /// [yearServerId] = parent ZakatYear ki serverId (local id nahi).
  static Map<String, Object?> zakatPaymentPayload(Map<String, Object?> p, String yearServerId) => _stamp({
        'serverId': zakatPaymentEntityId(p),
        'zakatYearServerId': yearServerId,
        'amount': p['amount'],
        'method': p['method'],
        'note': p['note'],
        'category': p['category'],
        'paymentDate': p['paymentDate'],
        'createdAt': p['createdAt'],
      });

  static Map<String, Object?> returnPayload(Map<String, Object?> r) => _stamp({
        'serverId': returnEntityId(r),
        'reference': r['reference'],
        'type': r['type'],
        'barcode': r['barcode'],
        'qty': r['qty'],
        'amount': r['amount'],
        'createdAt': r['createdAt'],
        // v42: bill line ki unit / factor (purani row ya purana schema => nahi bhejte).
        if (((r['unit'] as String?) ?? '').isNotEmpty) 'unit': r['unit'],
        if (((r['lineFactor'] as num?) ?? 0) > 0) 'lineFactor': r['lineFactor'],
      });

  static Map<String, Object?> shellCustomerPayload(Map<String, Object?> c) => _stamp({
        'serverId': shellCustomerEntityId(c),
        'name': c['name'],
        'phone': c['phone'],
        'shellsOwed': c['shellsOwed'],
        'createdAt': c['createdAt'],
      });

  /// customerId local hai — doosre device ke liye shell customer ki serverId se link.
  static Map<String, Object?> shellTransactionPayload(Map<String, Object?> t, String? customerServerId) =>
      _stamp({
        'serverId': shellTransactionEntityId(t),
        'customerServerId': customerServerId,
        'type': t['type'],
        'qty': t['qty'],
        'note': t['note'],
        'createdAt': t['createdAt'],
      });

  static Map<String, Object?> shopEmptyShellLogPayload(Map<String, Object?> l) => _stamp({
        'serverId': shopEmptyShellLogEntityId(l),
        'delta': l['delta'],
        'reason': l['reason'],
        'note': l['note'],
        'createdAt': l['createdAt'],
      });

  static Map<String, Object?> workerPayload(Map<String, Object?> w) => _stamp({
        'serverId': workerEntityId(w),
        'name': w['name'],
        'phone': w['phone'],
        'payType': w['payType'],
        'rate': w['rate'],
        'active': w['active'],
        'createdAt': w['createdAt'],
        '_deleted': false,
      });

  /// Hazri: `_deleted:false` zaroori — nishan hata kar dobara lagane par purana tombstone doc zinda ho jaye.
  static Map<String, Object?> workerAttendancePayload(String entityId, String workerServerId, String day, String status) =>
      _stamp({
        'serverId': entityId,
        'workerServerId': workerServerId,
        'day': day,
        'status': status,
        '_deleted': false,
      });

  static Map<String, Object?> workerAdvancePayload(Map<String, Object?> a, String? workerServerId) => _stamp({
        'serverId': workerAdvanceEntityId(a),
        'workerServerId': workerServerId,
        'amount': a['amount'],
        'method': a['method'],
        'note': a['note'],
        'createdAt': a['createdAt'],
        '_deleted': false,
      });

  static Map<String, Object?> workerSalaryPaymentPayload(Map<String, Object?> p, String? workerServerId) => _stamp({
        'serverId': workerSalaryPaymentEntityId(p),
        'workerServerId': workerServerId,
        'month': p['month'],
        'earned': p['earned'],
        'advanceCut': p['advanceCut'],
        'net': p['net'],
        'method': p['method'],
        'expenseServerId': p['expenseServerId'],
        'createdAt': p['createdAt'],
        '_deleted': false,
      });

  /// Dukaan + uske rent terms (`{fromYm: monthlyRent}`) ek hi doc mein — terms ki apni id/alag collection nahi.
  static Map<String, Object?> shopRentPayload(Map<String, Object?> s, Map<String, double> terms) => _stamp({
        'serverId': shopRentEntityId(s),
        'shopName': s['shopName'],
        'landlord': s['landlord'],
        'phone': s['phone'],
        'dueDay': s['dueDay'],
        'startYm': s['startYm'],
        'autoApply': s['autoApply'],
        'active': s['active'],
        'note': s['note'],
        'createdAt': s['createdAt'],
        'terms': terms,
        '_deleted': false,
      });

  /// Ledger entry: dukaan, expense aur cash local ids ki jagah serverId se judte hain (doosre device ke liye).
  static Map<String, Object?> shopRentEntryPayload(
          Map<String, Object?> l, String shopServerId, String? expenseServerId, String? cashServerId) =>
      _stamp({
        'serverId': shopRentEntryEntityId(l, shopServerId),
        'shopServerId': shopServerId,
        'kind': l['kind'],
        'ym': l['ym'],
        'amount': l['amount'],
        'method': l['method'],
        'note': l['note'],
        'expenseServerId': expenseServerId,
        'cashServerId': cashServerId,
        'createdAt': l['createdAt'],
        '_deleted': false,
      });

  static Map<String, Object?> utilityBillPayload(Map<String, Object?> b) => _stamp({
        'serverId': utilityBillEntityId(b),
        'name': b['name'],
        'kind': b['kind'],
        'dueDay': b['dueDay'],
        'avgAmount': b['avgAmount'],
        'reminder': b['reminder'],
        'active': b['active'],
        'createdAt': b['createdAt'],
        '_deleted': false,
      });

  /// Payment: bill aur expense local ids ki jagah serverId se judte hain (doosre device ke liye).
  static Map<String, Object?> utilityBillPaymentPayload(
          Map<String, Object?> p, String billServerId, String? expenseServerId) =>
      _stamp({
        'serverId': utilityBillPaymentEntityId(billServerId, _s(p['month'])),
        'billServerId': billServerId,
        'month': p['month'],
        'amount': p['amount'],
        'method': p['method'],
        'note': p['note'],
        'expenseServerId': expenseServerId,
        'paidAt': p['paidAt'],
        '_deleted': false,
      });

  /// Follow-up: party local id ki jagah `partyServerId` (doosre device ke liye). `updatedAt` enqueue ke waqt ka
  /// (baqi sab payloads jaisa) — pull par purani copy naye ko nahi dabati (apply `updatedAt` dekhta hai).
  static Map<String, Object?> dueFollowupPayload(Map<String, Object?> f, String? partyServerId) => _stamp({
        'serverId': dueFollowupEntityId(f),
        'partyServerId': partyServerId,
        'partyName': f['partyName'],
        'method': f['method'],
        'outcome': f['outcome'],
        'amount': f['amount'],
        'promiseDate': f['promiseDate'],
        'nextFollowUp': f['nextFollowUp'],
        'note': f['note'],
        'staff': f['staff'],
        'createdAt': f['createdAt'],
        '_deleted': false,
      });

  static Map<String, Object?> stockMovementPayload(Map<String, Object?> m) => _stamp({
        'serverId': stockMovementEntityId(m),
        'barcode': m['barcode'],
        'type': m['type'],
        'qty': m['qty'],
        'unit': m['unit'],
        'cost': m['cost'],
        'reference': m['reference'],
        'note': m['note'],
        'createdAt': m['createdAt'],
        if (m['factor'] is num && (m['factor'] as num) > 0) 'factor': m['factor'],
      });

  static Map<String, Object?> cashRegisterPayload(Map<String, Object?> r) => _stamp({
        'date': r['date'],
        'openingCash': r['openingCash'],
        'closingCash': r['closingCash'],
        'openingBank': r['openingBank'],
        'closingBank': r['closingBank'],
        'closed': _b(r['closed']),
      });

  static Map<String, Object?> appSettingPayload(String key, String value) =>
      _stamp({'key': key, 'value': value});

  /// [items] = sale_items rows; [customerServerId] = customer ki entity id (local id nahi).
  static Map<String, Object?> salePayload(
      Map<String, Object?> sale, List<Map<String, Object?>> items, String? customerServerId) {
    final itemMaps = [
      for (final it in items)
        {
          'barcode': it['barcode'],
          'product': it['product'],
          'qty': it['qty'],
          'unit': it['unit'],
          'unitPrice': it['unitPrice'],
          'cost': it['cost'],
          'amount': it['amount'],
          // Transaction-time conversion factor (unit ladder badalne par purani sale ka reversal sahi).
          'conversionFactor': it['conversionFactor'],
          // costPending: purchase se na dhaki hui qty + andaza + backfill log (dono devices par same rahe).
          'pendingQty': it['pendingQty'] ?? 0,
          'pendingEst': it['pendingEst'] ?? 0,
          'backfillLog': it['backfillLog'] ?? '',
          // v44 "baad mein dena" — sirf jab ho (purana device / schema wese hi).
          if (it['laterQty'] is num && (it['laterQty'] as num) > 0) 'laterQty': it['laterQty'],
        }
    ];
    return _stamp({
      'serverId': saleEntityId(_s(sale['invoice'])),
      'invoice': sale['invoice'],
      'customerServerId': customerServerId,
      'subtotal': sale['subtotal'],
      'discount': sale['discount'],
      'total': sale['total'],
      'paid': sale['paid'],
      'paymentMethod': sale['paymentMethod'],
      'saleType': sale['saleType'],
      'createdAt': sale['createdAt'],
      'status': sale['status'],
      'dueDate': sale['dueDate'],
      'forWhom': sale['forWhom'] ?? '',
      'itemCount': items.length,
      'items': itemMaps,
      // Purana delete (tombstone) wala billNo dobara use ho to bill zinda ho jaye, agle pull mein delete na ho.
      '_deleted': false,
    });
  }

  static Map<String, Object?> purchasePayload(
      Map<String, Object?> p, List<Map<String, Object?>> items, String? supplierServerId) {
    final itemMaps = [
      for (final it in items)
        {
          'barcode': it['barcode'],
          'qty': it['qty'],
          'unit': it['unit'],
          'unitCost': it['unitCost'],
          'amount': it['amount'],
          'conversionFactor': it['conversionFactor'],
          // Item naam + retail/wholesale rate ka apna snapshot (product row na ho tab bhi dikhe).
          'itemName': it['itemName'],
          'retailRate': it['retailRate'],
          'wholesaleRate': it['wholesaleRate'],
          'shopkeeperRate': it['shopkeeperRate'] ?? 0,
          // v45 "baad mein aayega" — sirf jab ho (purana device / schema wese hi).
          if (it['laterQty'] is num && (it['laterQty'] as num) > 0) 'laterQty': it['laterQty'],
        }
    ];
    return _stamp({
      'serverId': purchaseEntityId(_s(p['billNo'])),
      'billNo': p['billNo'],
      'supplierServerId': supplierServerId,
      'subtotal': p['subtotal'],
      'discount': p['discount'],
      'total': p['total'],
      'paid': p['paid'],
      'createdAt': p['createdAt'],
      'status': p['status'],
      'dueDate': p['dueDate'],
      'supplierInvoiceNo': p['supplierInvoiceNo'],
      'itemCount': items.length,
      'items': itemMaps,
      // Purana delete (tombstone) wala billNo dobara use ho to bill zinda ho jaye, agle pull mein delete na ho.
      '_deleted': false,
    });
  }

  static Map<String, Object?> paymentPayload(Map<String, Object?> p, String? partyServerId) => _stamp({
        'serverId': paymentEntityId(p),
        'reference': p['reference'],
        'partyType': p['partyType'],
        'partyId': p['partyId'],
        // Doosra device party is stable id se dhoondta hai (partyId sirf purane docs ke liye).
        'partyServerId': partyServerId,
        'amount': p['amount'],
        'method': p['method'],
        'note': p['note'],
        'billReference': p['billReference'],
        'createdAt': p['createdAt'],
      });

  static Map<String, Object?> expensePayload(Map<String, Object?> e) => _stamp({
        'serverId': expenseEntityId(e),
        'category': e['category'],
        'description': e['description'],
        'amount': e['amount'],
        'method': e['method'],
        'createdAt': e['createdAt'],
      });

  static Map<String, Object?> cashTransactionPayload(Map<String, Object?> t) => _stamp({
        'serverId': cashTransactionEntityId(t),
        'type': t['type'],
        'method': t['method'],
        'amount': t['amount'],
        'reason': t['reason'],
        'reference': t['reference'],
        'createdAt': t['createdAt'],
      });

  /// passwordHash jaan boojh kar nahi (Firestore mein nahi jata).
  static Map<String, Object?> userPayload(Map<String, Object?> u) => _stamp({
        'serverId': userEntityId(_s(u['username'])),
        'username': u['username'],
        'displayName': u['displayName'],
        'role': u['role'],
        'phone': u['phone'],
        'permissions': u['permissions'] ?? '',
        'active': _b(u['active']),
      });

  static Map<String, Object?> deltaPayload(double delta) =>
      {'delta': delta, 'updatedAt': nowMs(), 'branchId': branchId()};

  // ------------------------------------------------------------- enqueueX

  static Future<void> enqueueCustomer(DatabaseExecutor ex, int id) async {
    final c = await _row(ex, 'customers', 'id', id);
    if (c == null) return;
    final eid = customerEntityId(c);
    await _stampServerId(ex, 'customers', c, eid);
    await enqueue(ex, 'customer', eid, 'upsert', customerPayload(c));
  }

  static Future<void> enqueueSupplier(DatabaseExecutor ex, int id) async {
    final s = await _row(ex, 'suppliers', 'id', id);
    if (s == null) return;
    final eid = supplierEntityId(s);
    await _stampServerId(ex, 'suppliers', s, eid);
    await enqueue(ex, 'supplier', eid, 'upsert', supplierPayload(s));
  }

  /// Product delete se pehle: is product ka koi unsynced upsert/stock ya is barcode wali pending
  /// sale/purchase ho to delete na ho (warna dusre device par stock/bill ka hisaab toot jata hai).
  static Future<void> assertProductDeletable(DatabaseExecutor ex, String barcode) async {
    final own = await ex.rawQuery(
      "SELECT 1 FROM sync_queue WHERE syncedAt IS NULL AND entityType = 'product' AND entityId = ? "
      "AND operation != 'delete' LIMIT 1",
      [barcode],
    );
    final bills = await ex.rawQuery(
      "SELECT 1 FROM sync_queue WHERE syncedAt IS NULL AND entityType IN ('sale','purchase') "
      "AND payloadJson LIKE ? LIMIT 1",
      ['%"barcode":"$barcode"%'],
    );
    if (own.isNotEmpty || bills.isNotEmpty) {
      throw const ProductDeleteBlockedException(
          'Is item ka sync abhi baqi hai. Internet par sync mukammal hone dein, phir delete karen.');
    }
  }

  static Future<void> enqueueProduct(DatabaseExecutor ex, String barcode) async {
    final p = await _row(ex, 'products', 'barcode', barcode);
    if (p == null) return;
    await enqueue(ex, 'product', productEntityId(p), 'upsert', productPayload(p));
  }

  static Future<void> enqueueSale(DatabaseExecutor ex, String invoice) async {
    final sale = await _row(ex, 'sales', 'invoice', invoice);
    if (sale == null) return;
    final items = await ex.query('sale_items', where: 'invoice = ?', whereArgs: [invoice], orderBy: 'id');
    String? custSid;
    final cid = sale['customerId'];
    if (cid is int) {
      final c = await _row(ex, 'customers', 'id', cid);
      if (c != null) custSid = customerEntityId(c);
    }
    // Party local mein nahi mili thi (pull par) => cloud ki mehfooz pehchan wapas bhejo, null nahi.
    if (custSid == null) {
      final stored = sale['customerServerId'];
      if (stored is String && stored.trim().isNotEmpty) custSid = stored;
    }
    await enqueue(ex, 'sale', saleEntityId(invoice), 'upsert',
        salePayload(sale, [for (final i in items) Map<String, Object?>.from(i)], custSid));
  }

  static Future<void> enqueuePurchase(DatabaseExecutor ex, String billNo) async {
    final p = await _row(ex, 'purchases', 'billNo', billNo);
    if (p == null) return;
    final items = await ex.query('purchase_items', where: 'billNo = ?', whereArgs: [billNo], orderBy: 'id');
    String? supSid;
    final sid = p['supplierId'];
    if (sid is int) {
      final s = await _row(ex, 'suppliers', 'id', sid);
      if (s != null) supSid = supplierEntityId(s);
    }
    if (supSid == null) {
      final stored = p['supplierServerId'];
      if (stored is String && stored.trim().isNotEmpty) supSid = stored;
    }
    await enqueue(ex, 'purchase', purchaseEntityId(billNo), 'upsert',
        purchasePayload(p, [for (final i in items) Map<String, Object?>.from(i)], supSid));
  }

  static Future<void> enqueuePayment(DatabaseExecutor ex, int id) async {
    final p = await _row(ex, 'payments', 'id', id);
    if (p == null) return;
    final eid = paymentEntityId(p);
    await _stampServerId(ex, 'payments', p, eid);
    String? partySid;
    final pid = p['partyId'];
    if (pid is int) {
      final table = p['partyType'] == 'customer'
          ? 'customers'
          : p['partyType'] == 'supplier'
              ? 'suppliers'
              : null;
      if (table != null) {
        final party = await _row(ex, table, 'id', pid);
        if (party != null) {
          partySid = table == 'customers' ? customerEntityId(party) : supplierEntityId(party);
        }
      }
    }
    if (partySid == null) {
      final stored = p['partyServerId'];
      if (stored is String && stored.trim().isNotEmpty) partySid = stored;
    }
    await enqueue(ex, 'payment', eid, 'upsert', paymentPayload(p, partySid));
  }

  static Future<void> enqueueExpense(DatabaseExecutor ex, int id) async {
    final e = await _row(ex, 'expenses', 'id', id);
    if (e == null) return;
    final eid = expenseEntityId(e);
    await _stampServerId(ex, 'expenses', e, eid);
    await enqueue(ex, 'expense', eid, 'upsert', expensePayload(e));
  }

  static Future<void> enqueueCashTransaction(DatabaseExecutor ex, int id) async {
    final t = await _row(ex, 'cash_transactions', 'id', id);
    if (t == null) return;
    final eid = cashTransactionEntityId(t);
    await _stampServerId(ex, 'cash_transactions', t, eid);
    await enqueue(ex, 'cash_transaction', eid, 'upsert', cashTransactionPayload(t));
  }

  static Future<void> enqueueUser(DatabaseExecutor ex, String username) async {
    final u = await _row(ex, 'users', 'username', username);
    if (u == null) return;
    await enqueue(ex, 'user', userEntityId(username), 'upsert', userPayload(u));
  }

  static Future<void> enqueueUnit(DatabaseExecutor ex, String name) =>
      enqueue(ex, 'unit', unitEntityId(name), 'upsert', unitPayload(name));

  static Future<void> enqueueCategory(DatabaseExecutor ex, String name) =>
      enqueue(ex, 'category', categoryEntityId(name), 'upsert', categoryPayload(name));

  /// Parent year ki serverId lauta deta hai (payments ko chahiye).
  static Future<String?> enqueueZakatYear(DatabaseExecutor ex, int id) async {
    final y = await _row(ex, 'zakat_years', 'id', id);
    if (y == null) return null;
    final eid = zakatYearEntityId(y);
    await _stampServerId(ex, 'zakat_years', y, eid);
    await enqueue(ex, 'zakat_year', eid, 'upsert', zakatYearPayload(y));
    return eid;
  }

  static Future<void> enqueueZakatPayment(DatabaseExecutor ex, int id) async {
    final p = await _row(ex, 'zakat_payments', 'id', id);
    if (p == null) return;
    final y = await _row(ex, 'zakat_years', 'id', p['zakatYearId'] as Object);
    if (y == null) return; // parent ke baghair payment ka koi matlab nahi (doosra device skip karega)
    final yearSid = zakatYearEntityId(y);
    await _stampServerId(ex, 'zakat_years', y, yearSid);
    final eid = zakatPaymentEntityId(p);
    await _stampServerId(ex, 'zakat_payments', p, eid);
    await enqueue(ex, 'zakat_payment', eid, 'upsert', zakatPaymentPayload(p, yearSid));
  }

  static Future<void> enqueueReturn(DatabaseExecutor ex, int id) async {
    final r = await _row(ex, 'returns', 'id', id);
    if (r == null) return;
    final eid = returnEntityId(r);
    await _stampServerId(ex, 'returns', r, eid);
    await enqueue(ex, 'return', eid, 'upsert', returnPayload(r));
  }

  static Future<void> enqueueStockMovement(DatabaseExecutor ex, int id) async {
    final m = await _row(ex, 'stock_movements', 'id', id);
    if (m == null) return;
    final eid = stockMovementEntityId(m);
    await _stampServerId(ex, 'stock_movements', m, eid);
    await enqueue(ex, 'stock_movement', eid, 'upsert', stockMovementPayload(m));
  }

  static Future<void> enqueueCashRegister(DatabaseExecutor ex, String date) async {
    final r = await _row(ex, 'cash_register', 'date', date);
    if (r == null) return;
    await enqueue(ex, 'cash_register', cashRegisterEntityId(date), 'upsert', cashRegisterPayload(r));
  }

  /// OPEN register: "create_if_absent" (do device ek hi din ka register khol dein to doosra drop ho).
  static Future<void> enqueueCashRegisterCreate(DatabaseExecutor ex, String date) async {
    final r = await _row(ex, 'cash_register', 'date', date);
    if (r == null) return;
    await enqueue(ex, 'cash_register', cashRegisterEntityId(date), 'create_if_absent', cashRegisterPayload(r));
  }

  /// Whitelist se bahar ki key par khamoshi se kuch nahi.
  static Future<void> enqueueAppSetting(DatabaseExecutor ex, String key, String value) async {
    if (!isSyncedAppSettingKey(key)) return;
    await enqueue(ex, 'app_setting', appSettingEntityId(key), 'upsert', appSettingPayload(key, value));
  }

  static Future<void> enqueueShellCustomer(DatabaseExecutor ex, int id) async {
    final c = await _row(ex, 'shell_customers', 'id', id);
    if (c == null) return;
    final eid = shellCustomerEntityId(c);
    await _stampServerId(ex, 'shell_customers', c, eid);
    await enqueue(ex, 'shell_customer', eid, 'upsert', shellCustomerPayload(c));
  }

  static Future<void> enqueueShellTransaction(DatabaseExecutor ex, int id) async {
    final t = await _row(ex, 'shell_transactions', 'id', id);
    if (t == null) return;
    final eid = shellTransactionEntityId(t);
    await _stampServerId(ex, 'shell_transactions', t, eid);
    String? custSid;
    final c = await _row(ex, 'shell_customers', 'id', t['customerId'] as Object);
    if (c != null) custSid = shellCustomerEntityId(c);
    await enqueue(ex, 'shell_transaction', eid, 'upsert', shellTransactionPayload(t, custSid));
  }

  static Future<void> enqueueShopEmptyShellLog(DatabaseExecutor ex, int id) async {
    final l = await _row(ex, 'shop_empty_shell_log', 'id', id);
    if (l == null) return;
    final eid = shopEmptyShellLogEntityId(l);
    await _stampServerId(ex, 'shop_empty_shell_log', l, eid);
    await enqueue(ex, 'shop_empty_shell_log', eid, 'upsert', shopEmptyShellLogPayload(l));
  }

  static Future<void> enqueueWorker(DatabaseExecutor ex, int id) async {
    final w = await _row(ex, 'workers', 'id', id);
    if (w == null) return;
    final eid = workerEntityId(w);
    await _stampServerId(ex, 'workers', w, eid);
    await enqueue(ex, 'worker', eid, 'upsert', workerPayload(w));
  }

  /// Ek din ki hazri. Row na ho (nishan hata diya) to kuch nahi — delete ke liye [enqueueWorkerAttendanceDelete].
  static Future<void> enqueueWorkerAttendance(DatabaseExecutor ex, int workerId, String day) async {
    final w = await _row(ex, 'workers', 'id', workerId);
    if (w == null) return;
    final r = await ex.query('worker_attendance', where: 'workerId = ? AND day = ?', whereArgs: [workerId, day], limit: 1);
    if (r.isEmpty) return;
    final wsid = workerEntityId(w);
    final eid = workerAttendanceEntityId(wsid, day);
    await enqueue(ex, 'worker_attendance', eid, 'upsert', workerAttendancePayload(eid, wsid, day, _s(r.first['status'])));
  }

  static Future<void> enqueueWorkerAttendanceDelete(DatabaseExecutor ex, int workerId, String day) async {
    final w = await _row(ex, 'workers', 'id', workerId);
    if (w == null) return;
    await enqueueDelete(ex, 'worker_attendance', workerAttendanceEntityId(workerEntityId(w), day));
  }

  static Future<void> enqueueWorkerAdvance(DatabaseExecutor ex, int id) async {
    final a = await _row(ex, 'worker_advances', 'id', id);
    if (a == null) return;
    final eid = workerAdvanceEntityId(a);
    await _stampServerId(ex, 'worker_advances', a, eid);
    String? wsid;
    final w = await _row(ex, 'workers', 'id', a['workerId'] as Object);
    if (w != null) wsid = workerEntityId(w);
    await enqueue(ex, 'worker_advance', eid, 'upsert', workerAdvancePayload(a, wsid));
  }

  static Future<void> enqueueWorkerSalaryPayment(DatabaseExecutor ex, int id) async {
    final p = await _row(ex, 'worker_salary_payments', 'id', id);
    if (p == null) return;
    final eid = workerSalaryPaymentEntityId(p);
    await _stampServerId(ex, 'worker_salary_payments', p, eid);
    String? wsid;
    final w = await _row(ex, 'workers', 'id', p['workerId'] as Object);
    if (w != null) wsid = workerEntityId(w);
    await enqueue(ex, 'worker_salary_payment', eid, 'upsert', workerSalaryPaymentPayload(p, wsid));
  }

  static Future<Map<String, double>> _shopRentTerms(DatabaseExecutor ex, Object shopId) async {
    final rows = await ex.query('shop_rent_terms', where: 'shopId = ?', whereArgs: [shopId]);
    return {for (final r in rows) r['fromYm'] as String: (r['monthlyRent'] as num).toDouble()};
  }

  /// Dukaan + uske terms. Terms badlen (rent badla) to bhi yahi dobara chalayen.
  static Future<void> enqueueShopRent(DatabaseExecutor ex, int id) async {
    final s = await _row(ex, 'shop_rents', 'id', id);
    if (s == null) return;
    final eid = shopRentEntityId(s);
    await _stampServerId(ex, 'shop_rents', s, eid);
    await enqueue(ex, 'shop_rent', eid, 'upsert', shopRentPayload(s, await _shopRentTerms(ex, id)));
  }

  /// Ledger ki ek entry (charge / payment / advance / applied). Dukaan na mile to kuch nahi.
  static Future<void> enqueueShopRentEntry(DatabaseExecutor ex, int id) async {
    final l = await _row(ex, 'shop_rent_ledger', 'id', id);
    if (l == null) return;
    final shop = await _row(ex, 'shop_rents', 'id', l['shopId'] as Object);
    if (shop == null) return;
    final shopSid = shopRentEntityId(shop);
    final eid = shopRentEntryEntityId(l, shopSid);
    await _stampServerId(ex, 'shop_rent_ledger', l, eid);
    String? expenseSid = l['expenseServerId'] is String ? l['expenseServerId'] as String : null;
    final expenseId = l['expenseId'];
    if (expenseId is int) {
      final e = await _row(ex, 'expenses', 'id', expenseId);
      if (e != null) expenseSid = expenseEntityId(e);
    }
    String? cashSid = l['cashServerId'] is String ? l['cashServerId'] as String : null;
    final cashId = l['cashId'];
    if (cashId is int) {
      final c = await _row(ex, 'cash_transactions', 'id', cashId);
      if (c != null) cashSid = cashTransactionEntityId(c);
    }
    await enqueue(ex, 'shop_rent_entry', eid, 'upsert', shopRentEntryPayload(l, shopSid, expenseSid, cashSid));
  }

  /// Ledger entry ki sahi entity id (charge ki mahine wali id samet) — row delete hone se PEHLE nikalen.
  /// Dukaan/entry na mile to null.
  static Future<String?> shopRentEntryEntityIdFor(DatabaseExecutor ex, int ledgerId) async {
    final l = await _row(ex, 'shop_rent_ledger', 'id', ledgerId);
    if (l == null) return null;
    final shop = await _row(ex, 'shop_rents', 'id', l['shopId'] as Object);
    if (shop == null) return null;
    return shopRentEntryEntityId(l, shopRentEntityId(shop));
  }

  /// Saari dukaneen + ledger queue mein (Resync / pehli baar). [onlyUnsynced] = sirf jin par abhi serverId nahi
  /// (yani is device ki wo rows jo kabhi push nahi hui) — doosre device se aayi rows dobara push nahi hoti.
  static Future<void> enqueueAllShopRents(DatabaseExecutor ex, {bool onlyUnsynced = false}) async {
    for (final s in await ex.query('shop_rents', where: onlyUnsynced ? "serverId IS NULL OR serverId = ''" : null)) {
      await enqueueShopRent(ex, s['id'] as int);
    }
    for (final l in await ex.query('shop_rent_ledger', where: onlyUnsynced ? "serverId IS NULL OR serverId = ''" : null)) {
      await enqueueShopRentEntry(ex, l['id'] as int);
    }
  }

  static Future<void> enqueueUtilityBill(DatabaseExecutor ex, int id) async {
    final b = await _row(ex, 'utility_bills', 'id', id);
    if (b == null) return;
    final eid = utilityBillEntityId(b);
    await _stampServerId(ex, 'utility_bills', b, eid);
    await enqueue(ex, 'utility_bill', eid, 'upsert', utilityBillPayload(b));
  }

  /// Bill ki ek mahine ki payment. Bill par abhi serverId nahi (kabhi push nahi hua) to pehle wo queue hota hai.
  static Future<void> enqueueUtilityBillPayment(DatabaseExecutor ex, int id) async {
    final p = await _row(ex, 'utility_bill_payments', 'id', id);
    if (p == null) return;
    final bill = await _row(ex, 'utility_bills', 'id', p['billId'] as Object);
    if (bill == null) return;
    final billUnsynced = _s(bill['serverId']).trim().isEmpty;
    final billSid = utilityBillEntityId(bill);
    if (billUnsynced) await enqueueUtilityBill(ex, bill['id'] as int);
    final eid = utilityBillPaymentEntityId(billSid, _s(p['month']));
    await _stampServerId(ex, 'utility_bill_payments', p, eid);
    String? expenseSid = p['expenseServerId'] is String ? p['expenseServerId'] as String : null;
    final expenseId = p['expenseId'];
    if (expenseId is int) {
      final e = await _row(ex, 'expenses', 'id', expenseId);
      if (e != null) expenseSid = expenseEntityId(e);
    }
    if (expenseSid != null && p['expenseServerId'] != expenseSid) {
      await ex.update('utility_bill_payments', {'expenseServerId': expenseSid}, where: 'id = ?', whereArgs: [id]);
      p['expenseServerId'] = expenseSid;
    }
    await enqueue(ex, 'utility_bill_payment', eid, 'upsert', utilityBillPaymentPayload(p, billSid, expenseSid));
  }

  /// Payment ki sahi entity id (bill + mahina) — row delete hone se PEHLE nikalen. Bill/payment na mile to null.
  static Future<String?> utilityBillPaymentEntityIdFor(DatabaseExecutor ex, int paymentId) async {
    final p = await _row(ex, 'utility_bill_payments', 'id', paymentId);
    if (p == null) return null;
    final bill = await _row(ex, 'utility_bills', 'id', p['billId'] as Object);
    if (bill == null) return null;
    return utilityBillPaymentEntityId(utilityBillEntityId(bill), _s(p['month']));
  }

  /// Saare bills + payments queue mein (Resync / pehli baar). [onlyUnsynced] = sirf jin par abhi serverId nahi.
  static Future<void> enqueueAllUtilityBills(DatabaseExecutor ex, {bool onlyUnsynced = false}) async {
    final where = onlyUnsynced ? "serverId IS NULL OR serverId = ''" : null;
    for (final b in await ex.query('utility_bills', where: where)) {
      await enqueueUtilityBill(ex, b['id'] as int);
    }
    for (final p in await ex.query('utility_bill_payments', where: where)) {
      await enqueueUtilityBillPayment(ex, p['id'] as int);
    }
  }

  /// Follow-up entry ko sync queue mein (naya ya badla hua). Party ki `serverId` customers row se nikalti hai
  /// (party abhi push nahi hui to uski `customer:<tag>-<id>` id, wahi jo party ka apna push use karega).
  static Future<void> enqueueDueFollowup(DatabaseExecutor ex, int id) async {
    final f = await _row(ex, 'due_followups', 'id', id);
    if (f == null) return;
    final eid = dueFollowupEntityId(f);
    await _stampServerId(ex, 'due_followups', f, eid);
    String? partySid;
    final pid = f['partyId'];
    if (pid is int && pid > 0) {
      final party = await _row(ex, 'customers', 'id', pid);
      if (party != null) partySid = customerEntityId(party);
    }
    if (partySid == null) {
      final stored = f['partyServerId'];
      if (stored is String && stored.trim().isNotEmpty) partySid = stored;
    }
    if (partySid != null && f['partyServerId'] != partySid) {
      await ex.update('due_followups', {'partyServerId': partySid}, where: 'id = ?', whereArgs: [id]);
      f['partyServerId'] = partySid;
    }
    await enqueue(ex, 'due_followup', eid, 'upsert', dueFollowupPayload(f, partySid));
  }

  /// Follow-up ki sahi entity id — row delete hone se PEHLE nikalen. Row na mile to null.
  static Future<String?> dueFollowupEntityIdFor(DatabaseExecutor ex, int id) async {
    final f = await _row(ex, 'due_followups', 'id', id);
    return f == null ? null : dueFollowupEntityId(f);
  }

  /// Saari follow-ups queue mein (Resync / pehli baar). [onlyUnsynced] = sirf jin par abhi serverId nahi.
  static Future<void> enqueueAllDueFollowups(DatabaseExecutor ex, {bool onlyUnsynced = false}) async {
    if (!await _hasTable(ex, 'due_followups')) return;
    final where = onlyUnsynced ? "serverId IS NULL OR serverId = ''" : null;
    for (final f in await ex.query('due_followups', where: where)) {
      await enqueueDueFollowup(ex, f['id'] as int);
    }
  }

  static Future<bool> _hasTable(DatabaseExecutor ex, String name) async =>
      (await ex.rawQuery("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [name])).isNotEmpty;

  /// Kisi bhi entity ka delete (tombstone). Row delete hone se PEHLE uski entity id nikal len
  /// ([entityIdFor]) warna doosre device se aayi row ki asal serverId kho jati hai.
  static Future<void> enqueueDelete(DatabaseExecutor ex, String entityType, String entityId) =>
      enqueue(ex, entityType, entityId, 'delete', const {});

  // ------------------------------------------------------- balance / stock

  /// Kotlin `adjustCustomerBalance/adjustSupplierBalance` ka queue hissa: balance ka DELTA
  /// (`FieldValue.increment`) — do offline device ek hi party par kaam karein to koi asar nahi khota.
  /// Local balance ka SQL update caller khud karta hai (repositories ka apna SQL).
  static Future<void> enqueueBalanceDelta(
      DatabaseExecutor ex, {required bool customer, required int partyId, required double delta}) async {
    if (delta == 0) return;
    final table = customer ? 'customers' : 'suppliers';
    final row = await _row(ex, table, 'id', partyId);
    if (row == null) return;
    final eid = customer ? customerEntityId(row) : supplierEntityId(row);
    await _stampServerId(ex, table, row, eid);
    await enqueue(ex, customer ? 'customer' : 'supplier', eid, 'increment_balance', deltaPayload(delta));
  }

  /// Kotlin `decreaseProductStock/increaseProductStock` ka queue hissa (stock ka DELTA).
  static Future<void> enqueueStockDelta(DatabaseExecutor ex, String barcode, double delta) async {
    if (delta == 0) return;
    await enqueue(ex, 'product', barcode, 'increment_stock', deltaPayload(delta));
  }

  /// "Cloud ka stock is device ke stock jaisa karo": har product ka ABSOLUTE stock `set_stock` se.
  /// Is device ke pehle se pending increment_stock/set_stock hata diye jate hain (un ka asar local
  /// stock mein pehle se hai — warna cloud par do baar lagta). Is ke BAAD ke naye sale/purchase deltas
  /// normal tarah upar lagte hain. Kitne products queue hue wo lautata hai.
  static Future<int> enqueueStockSetAll(Database db) async {
    var n = 0;
    await db.transaction((txn) async {
      for (final r in await txn.query('products', columns: ['barcode', 'stock'])) {
        final bc = r['barcode'] as String;
        final stock = (r['stock'] as num?)?.toDouble() ?? 0.0;
        await txn.delete(
          'sync_queue',
          where: "syncedAt IS NULL AND entityType = 'product' AND entityId = ? "
              "AND operation IN ('increment_stock', 'set_stock')",
          whereArgs: [bc],
        );
        await enqueue(txn, 'product', bc, 'set_stock',
            {'stock': stock, 'updatedAt': nowMs(), 'branchId': branchId()});
        n++;
      }
    });
    return n;
  }

  // ------------------------------------------------- delete helpers (Kotlin)

  /// Kotlin `deletePaymentsByReference`: rows padho (serverId samet), local delete, har ka sync delete.
  static Future<void> deletePaymentsByReference(DatabaseExecutor ex, String reference) async {
    final rows = await ex.query('payments', where: 'reference = ?', whereArgs: [reference]);
    if (rows.isEmpty) return;
    await ex.delete('payments', where: 'reference = ?', whereArgs: [reference]);
    for (final p in rows) {
      await enqueueDelete(ex, 'payment', paymentEntityId(Map<String, Object?>.from(p)));
    }
  }

  static Future<void> deletePaymentRow(DatabaseExecutor ex, Map<String, Object?> payment) async {
    await ex.delete('payments', where: 'id = ?', whereArgs: [payment['id']]);
    await enqueueDelete(ex, 'payment', paymentEntityId(payment));
  }

  static Future<void> deleteCashTransactionsByReference(DatabaseExecutor ex, String reference) async {
    final rows = await ex.query('cash_transactions', where: 'reference = ?', whereArgs: [reference]);
    if (rows.isEmpty) return;
    await ex.delete('cash_transactions', where: 'reference = ?', whereArgs: [reference]);
    for (final t in rows) {
      await enqueueDelete(ex, 'cash_transaction', cashTransactionEntityId(Map<String, Object?>.from(t)));
    }
  }

  // ------------------------------------------------------ one-off repairs

  /// Kotlin `mergeOwnDuplicateExpenses`: purani "expense do baar save" bug ki safai — bina serverId wali
  /// row ka twin (is device ke prefix wala, millisecond tak barabar) sirf LOCAL hata do (sync-delete
  /// nahi: wo shared document ko tombstone kar deta), original us document ki serverId apna le.
  static Future<int> mergeOwnDuplicateExpenses(Database db) async {
    final prefix = 'expense:${_tag()}-';
    var merged = 0;
    await db.transaction((txn) async {
      final unstamped = await txn.query('expenses', where: "serverId IS NULL OR serverId = ''");
      for (final o in unstamped) {
        final twins = await txn.query(
          'expenses',
          where: "serverId LIKE ? AND createdAt = ? AND amount = ? AND category = ? AND description = ? "
              "AND method = ? AND id != ?",
          whereArgs: ['$prefix%', o['createdAt'], o['amount'], o['category'], o['description'], o['method'], o['id']],
          limit: 1,
        );
        if (twins.isEmpty) continue;
        final twin = twins.first;
        await txn.delete('expenses', where: 'id = ?', whereArgs: [twin['id']]);
        final ou = (o['updatedAt'] as num?)?.toInt() ?? 0;
        final tu = (twin['updatedAt'] as num?)?.toInt() ?? 0;
        await txn.update(
          'expenses',
          {'serverId': twin['serverId'], 'updatedAt': ou > tu ? ou : tu, 'dirty': 0},
          where: 'id = ?',
          whereArgs: [o['id']],
        );
        merged++;
      }
    });
    return merged;
  }

  /// Kotlin `fixBackdatedCashTransactionDates`: "Purchase"/"Sale" cash row ki tareekh us bill ki
  /// createdAt se mila do (pehle wo "abhi" ki tareekh par thi). Kitni row badli.
  static Future<int> fixBackdatedCashTransactionDates(Database db) async {
    var fixed = 0;
    await db.transaction((txn) async {
      final rows = await txn.query('cash_transactions', where: "reason IN ('Purchase', 'Sale')");
      for (final t in rows) {
        final isSale = t['reason'] == 'Sale';
        final bill = await txn.query(
          isSale ? 'sales' : 'purchases',
          columns: ['createdAt'],
          where: isSale ? 'invoice = ?' : 'billNo = ?',
          whereArgs: [t['reference']],
          limit: 1,
        );
        if (bill.isEmpty) continue;
        final correct = (bill.first['createdAt'] as num).toInt();
        if (correct == (t['createdAt'] as num).toInt()) continue;
        await txn.update('cash_transactions', {'createdAt': correct, 'dirty': 1, 'updatedAt': nowMs()},
            where: 'id = ?', whereArgs: [t['id']]);
        await enqueueCashTransaction(txn, t['id'] as int);
        fixed++;
      }
    });
    return fixed;
  }

  /// Kotlin `resyncAllLocalData`: har local row dobara push ke liye queue (pehle kabhi synced ho ya
  /// nahi). Zakat: year pehle, phir uske payments. Kai baar chalana safe hai.
  static Future<void> resyncAllLocalData(Database db) async {
    await db.transaction((txn) async {
      for (final r in await txn.query('customers')) {
        await enqueueCustomer(txn, r['id'] as int);
      }
      for (final r in await txn.query('suppliers')) {
        await enqueueSupplier(txn, r['id'] as int);
      }
      for (final r in await txn.query('products')) {
        await enqueueProduct(txn, r['barcode'] as String);
      }
      for (final r in await txn.query('users')) {
        await enqueueUser(txn, r['username'] as String);
      }
      for (final r in await txn.query('sales')) {
        await enqueueSale(txn, r['invoice'] as String);
      }
      for (final r in await txn.query('purchases')) {
        await enqueuePurchase(txn, r['billNo'] as String);
      }
      for (final r in await txn.query('payments')) {
        await enqueuePayment(txn, r['id'] as int);
      }
      for (final r in await txn.query('expenses')) {
        await enqueueExpense(txn, r['id'] as int);
      }
      for (final r in await txn.query('cash_transactions')) {
        await enqueueCashTransaction(txn, r['id'] as int);
      }
      for (final r in await txn.query('units')) {
        await enqueueUnit(txn, r['name'] as String);
      }
      for (final r in await txn.query('categories')) {
        await enqueueCategory(txn, r['name'] as String);
      }
      for (final y in await txn.query('zakat_years')) {
        await enqueueZakatYear(txn, y['id'] as int);
        for (final p in await txn.query('zakat_payments', where: 'zakatYearId = ?', whereArgs: [y['id']])) {
          await enqueueZakatPayment(txn, p['id'] as int);
        }
      }
      for (final r in await txn.query('returns')) {
        await enqueueReturn(txn, r['id'] as int);
      }
      for (final r in await txn.query('stock_movements')) {
        await enqueueStockMovement(txn, r['id'] as int);
      }
      for (final key in syncedAppSettingKeys) {
        final v = await _row(txn, 'app_settings', 'key', key);
        if (v != null) await enqueueAppSetting(txn, key, _s(v['value']));
      }
      for (final v in await txn.query('app_settings', where: "key LIKE '$customerOrderKeyPrefix%'")) {
        await enqueueAppSetting(txn, v['key'] as String, _s(v['value']));
      }
      for (final r in await txn.query('cash_register')) {
        await enqueueCashRegister(txn, r['date'] as String);
      }
      for (final r in await txn.query('shell_customers')) {
        await enqueueShellCustomer(txn, r['id'] as int);
      }
      for (final r in await txn.query('shell_transactions')) {
        await enqueueShellTransaction(txn, r['id'] as int);
      }
      for (final r in await txn.query('shop_empty_shell_log')) {
        await enqueueShopEmptyShellLog(txn, r['id'] as int);
      }
      // Workers: worker pehle, phir uski hazri / advance / salary.
      for (final w in await txn.query('workers')) {
        final wid = w['id'] as int;
        await enqueueWorker(txn, wid);
        for (final a in await txn.query('worker_attendance', where: 'workerId = ?', whereArgs: [wid])) {
          await enqueueWorkerAttendance(txn, wid, a['day'] as String);
        }
        for (final a in await txn.query('worker_advances', where: 'workerId = ?', whereArgs: [wid])) {
          await enqueueWorkerAdvance(txn, a['id'] as int);
        }
        for (final p in await txn.query('worker_salary_payments', where: 'workerId = ?', whereArgs: [wid])) {
          await enqueueWorkerSalaryPayment(txn, p['id'] as int);
        }
      }
      // Shop Rents: dukaan (terms samet) pehle, phir uski ledger.
      await enqueueAllShopRents(txn);
      // Utility Bills: bill pehle, phir uski payments.
      await enqueueAllUtilityBills(txn);
      // Due Reminders follow-ups (party customers mein upar aa chuki).
      await enqueueAllDueFollowups(txn);
    });
  }

  // ------------------------------------------------------- legacy adapter

  /// Purane repositories ka `_enqueue(ex, type, id, op, payload)` yahan aata hai. Purani `payload` map
  /// ab IGNORE hoti hai (wo raw row/`toString()` thi, Android shape ki nahi) — asal payload row + items
  /// DB se abhi ki halat mein banta hai, is liye enqueue hamesha data likhne ke BAAD ho.
  ///
  /// `id` ki tashreeh type ke hisaab se: sale = invoice, purchase = billNo, product = barcode,
  /// unit/category = naam, baqi = local numeric id, ya serverId, ya `type:N`.
  ///
  /// Ops: create/update/upsert => enqueueX (row na mile to kuch nahi); delete => tombstone (row mile
  /// to us ki asal serverId, warna id); increment_balance => `payload['delta']`.
  static Future<void> enqueueLegacy(
    DatabaseExecutor ex,
    String type,
    String id,
    String op,
    Map<String, Object?> payload,
  ) async {
    if (op == 'increment_balance' && (type == 'customer' || type == 'supplier')) {
      final pid = await _localId(ex, type == 'customer' ? 'customers' : 'suppliers', id, type);
      final d = payload['delta'];
      if (pid != null && d is num) {
        await enqueueBalanceDelta(ex, customer: type == 'customer', partyId: pid, delta: d.toDouble());
      }
      return;
    }
    if (op == 'increment_stock' && type == 'product') {
      final d = payload['delta'];
      if (d is num) await enqueueStockDelta(ex, id, d.toDouble());
      return;
    }
    if (op == 'delete') {
      await enqueueDelete(ex, type, await entityIdFor(ex, type, id));
      return;
    }
    switch (type) {
      case 'customer':
        final n = await _localId(ex, 'customers', id, 'customer');
        if (n != null) await enqueueCustomer(ex, n);
      case 'supplier':
        final n = await _localId(ex, 'suppliers', id, 'supplier');
        if (n != null) await enqueueSupplier(ex, n);
      case 'product':
        await enqueueProduct(ex, id);
      case 'sale':
        await enqueueSale(ex, id);
      case 'purchase':
        await enqueuePurchase(ex, id);
      case 'payment':
        final n = await _localId(ex, 'payments', id, 'payment');
        if (n != null) await enqueuePayment(ex, n);
      case 'expense':
        final n = await _localId(ex, 'expenses', id, 'expense');
        if (n != null) await enqueueExpense(ex, n);
      case 'cash_transaction':
        final n = await _localId(ex, 'cash_transactions', id, 'cash_transaction');
        if (n != null) await enqueueCashTransaction(ex, n);
      case 'user':
        await enqueueUser(ex, id.startsWith('user:') ? id.substring(5) : id);
      case 'unit':
        await enqueueUnit(ex, id);
      case 'category':
        await enqueueCategory(ex, id);
      case 'zakat_year':
        final n = await _localId(ex, 'zakat_years', id, 'zakat_year');
        if (n != null) await enqueueZakatYear(ex, n);
      case 'zakat_payment':
        final n = await _localId(ex, 'zakat_payments', id, 'zakat_payment');
        if (n != null) await enqueueZakatPayment(ex, n);
      case 'return':
        final n = await _localId(ex, 'returns', id, 'return');
        if (n != null) await enqueueReturn(ex, n);
      case 'stock_movement':
        final n = await _localId(ex, 'stock_movements', id, 'stock_movement');
        if (n != null) await enqueueStockMovement(ex, n);
      case 'cash_register':
        await (op == 'create_if_absent' ? enqueueCashRegisterCreate(ex, id) : enqueueCashRegister(ex, id));
      case 'shell_customer':
        final n = await _localId(ex, 'shell_customers', id, 'shell_customer');
        if (n != null) await enqueueShellCustomer(ex, n);
      case 'shell_transaction':
        final n = await _localId(ex, 'shell_transactions', id, 'shell_transaction');
        if (n != null) await enqueueShellTransaction(ex, n);
      case 'shop_empty_shell_log':
        final n = await _localId(ex, 'shop_empty_shell_log', id, 'shop_empty_shell_log');
        if (n != null) await enqueueShopEmptyShellLog(ex, n);
      case 'worker':
        final n = await _localId(ex, 'workers', id, 'worker');
        if (n != null) await enqueueWorker(ex, n);
      case 'worker_advance':
        final n = await _localId(ex, 'worker_advances', id, 'worker_advance');
        if (n != null) await enqueueWorkerAdvance(ex, n);
      case 'worker_salary_payment':
        final n = await _localId(ex, 'worker_salary_payments', id, 'worker_salary_payment');
        if (n != null) await enqueueWorkerSalaryPayment(ex, n);
      case 'shop_rent':
        final n = await _localId(ex, 'shop_rents', id, 'shop_rent');
        if (n != null) await enqueueShopRent(ex, n);
      case 'shop_rent_entry':
        final n = await _localId(ex, 'shop_rent_ledger', id, 'shop_rent_entry');
        if (n != null) await enqueueShopRentEntry(ex, n);
      case 'utility_bill':
        final n = await _localId(ex, 'utility_bills', id, 'utility_bill');
        if (n != null) await enqueueUtilityBill(ex, n);
      case 'utility_bill_payment':
        final n = await _localId(ex, 'utility_bill_payments', id, 'utility_bill_payment');
        if (n != null) await enqueueUtilityBillPayment(ex, n);
      case 'due_followup':
        final n = await _localId(ex, 'due_followups', id, 'due_followup');
        if (n != null) await enqueueDueFollowup(ex, n);
      case 'app_setting':
        final v = await _row(ex, 'app_settings', 'key', id);
        if (v != null) await enqueueAppSetting(ex, id, _s(v['value']));
      default:
        break; // anjaan type: kuch nahi (SyncApi.push bhi false lautata)
    }
  }

  /// `id` (numeric string / serverId / `type:N`) => local integer id. Row na mile to null.
  static Future<int?> _localId(DatabaseExecutor ex, String table, String id, String type) async {
    final byServer = await _row(ex, table, 'serverId', id);
    if (byServer != null) return (byServer['id'] as num).toInt();
    final direct = int.tryParse(id);
    final n = direct ?? int.tryParse(id.contains(':') ? id.substring(id.lastIndexOf(RegExp(r'[:-]')) + 1) : '');
    if (n == null) return null;
    final r = await _row(ex, table, 'id', n);
    return r == null ? null : n;
  }

  /// Delete ke liye entity id: row abhi maujood ho to us ki asal (serverId-preferred) id, warna
  /// caller ka `id` agar wo pehle se entity id lagti hai, warna `type:<tag>-<n>`.
  static Future<String> entityIdFor(DatabaseExecutor ex, String type, String id) async {
    switch (type) {
      case 'product':
      case 'unit':
      case 'category':
      case 'cash_register':
      case 'app_setting':
        return id;
      case 'sale':
        return id.startsWith('sale:') ? id : saleEntityId(id);
      case 'purchase':
        return id.startsWith('purchase:') ? id : purchaseEntityId(id);
      case 'user':
        return id.startsWith('user:') ? id : userEntityId(id);
    }
    final table = _tableFor[type];
    if (table == null) return id;
    final byServer = await _row(ex, table, 'serverId', id);
    if (byServer != null) return id;
    final n = int.tryParse(id);
    if (n != null) {
      final r = await _row(ex, table, 'id', n);
      if (r != null) return _own('$type:', r);
      return '$type:${_tag()}-$n';
    }
    return id; // pehle se "<type>:<tag>-<n>" ya foreign serverId
  }

  static const Map<String, String> _tableFor = {
    'customer': 'customers',
    'supplier': 'suppliers',
    'payment': 'payments',
    'expense': 'expenses',
    'cash_transaction': 'cash_transactions',
    'zakat_year': 'zakat_years',
    'zakat_payment': 'zakat_payments',
    'return': 'returns',
    'stock_movement': 'stock_movements',
    'shell_customer': 'shell_customers',
    'shell_transaction': 'shell_transactions',
    'shop_empty_shell_log': 'shop_empty_shell_log',
    'worker': 'workers',
    'worker_advance': 'worker_advances',
    'worker_salary_payment': 'worker_salary_payments',
    'shop_rent': 'shop_rents',
    'shop_rent_entry': 'shop_rent_ledger',
    'utility_bill': 'utility_bills',
    'utility_bill_payment': 'utility_bill_payments',
    'due_followup': 'due_followups',
  };
}
