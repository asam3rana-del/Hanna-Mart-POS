import 'dart:async';

import 'package:sqflite/sqflite.dart' show Transaction;

import '../utils/qty_math.dart';
import '../models/held_bill.dart';
import '../models/misc_entities.dart';
import '../models/product.dart';
import '../models/party.dart' show Customer;
import '../models/sale.dart';
import '../services/credit_guard.dart';
import '../services/credit_override_policy.dart';
import '../services/session.dart';
import '../utils/split_payment.dart';
import '../utils/stock_touch_policy.dart';
import '../models/stock_movement.dart' show MovementType;
import '../models/pack_check.dart' show clampLater;
import 'app_database.dart';
import 'cost_backfill.dart';
import 'customer_repository.dart';
import 'party_repository.dart' show PartyRepository, partyClosing;
import 'payment_repository.dart';
import 'product_repository.dart';
import 'return_undo_repository.dart';
import 'recycle_bin_repository.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import 'stock_ledger.dart';
import '../utils/stock_policy.dart';
import 'watch_util.dart';
import 'unit_cost.dart';
import 'balance_writer.dart';
import 'balance_audit_repository.dart' show BalanceReason;
import 'books_lock.dart';
part 'sale_quick.dart';
part 'sale_returns.dart';
part 'sale_models.dart';

class SaleRepository {
  SaleRepository._();
  static final SaleRepository instance = SaleRepository._();

  final _controller = StreamController<List<Sale>>.broadcast();

  /// Har naye subscriber ko PEHLE current list milti hai, phir live updates.
  /// (Pehle sirf pehla subscriber list pata tha — screen dobara khulne par list khali reh jati thi.)
  Stream<List<Sale>> watchAll() => watchWithInitial(_controller, listAll);

  /// Recycle Bin restore ke baad list live refresh.
  Future<void> refreshAfterRestore() => _notify();

  Future<void> _notify() async {
    final rows = await listAll();
    if (!_controller.isClosed) _controller.add(rows);
  }

  Future<List<Sale>> listAll() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('sales', orderBy: 'createdAt DESC');
    return rows.map(Sale.fromMap).toList();
  }

  /// Mirrors invoice generation in `saveSale()`: MMyy + last 8 digits of the
  /// current time in milliseconds + `-<deviceTag>`.
  ///
  /// [nowMillis] / [deviceTag] sirf tests ke liye (do devices ka ek hi millisecond simulate karne ke liye).
  String nextInvoiceNumber(int saleDateMillis, {int? nowMillis, String? deviceTag}) {
    final date = DateTime.fromMillisecondsSinceEpoch(saleDateMillis);
    final mmYY = '${date.month.toString().padLeft(2, '0')}${(date.year % 100).toString().padLeft(2, '0')}';
    final suffix = (nowMillis ?? DateTime.now().millisecondsSinceEpoch).toString();
    // Device tag (purchase `nextBillNo()` jaisa): invoice hi primary key aur cloud doc id hai, aur akele
    // 8-digit ms suffix har ~27.7 ghante baad dohrate hain — do devices ka bill sync par ek dusre ko
    // overwrite kar sakta tha.
    return '${mmYY + suffix.substring(suffix.length - 8)}-${deviceTag ?? DeviceTag.current}';
  }

  // ------------------------------------------------------------ Admin guard

  /// Edit / delete / return of a SAVED bill is admin-only. Checked here too
  /// (not just by hiding buttons) so no other screen can bypass it.
  void _requireAdmin() {
    if (!Session.isAdmin) {
      throw ArgumentError('Saved sale mein tabdeeli sirf Admin kar sakta hai');
    }
  }

  Future<void> _logAudit(String action, String reference, String details) async {
    try {
      final db = await AppDatabase.instance.database;
      await db.insert('audit', {
        'username': Session.username ?? 'unknown',
        'action': action,
        'reference': reference,
        'details': details,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {
      // Audit must never break a save that already committed.
    }
  }

  /// Stock wapas + ledger row (SALE_REVERSAL / SALE_EDIT_REVERSAL), ek hi transaction mein.
  Future<void> _increaseStock(Transaction txn, String barcode, double smallest, int now,
      {required String type, required String reference}) async {
    await txn.rawUpdate(
      'UPDATE products SET stock = stock + ?, dirty = 1, updatedAt = ? WHERE barcode = ?',
      [smallest, now, barcode],
    );
    await SyncQueueHelper.enqueueStockDelta(txn, barcode, smallest);
    await StockLedger.log(txn, barcode: barcode, type: type, signedQty: smallest, reference: reference, now: now);
  }

  Future<void> _adjustCustomerBalance(Transaction txn, int customerId, double delta, int now, {String reference = ''}) async {
    await BalanceWriter.add(txn,
        customer: true, partyId: customerId, delta: delta, touchAt: now, reason: BalanceReason.sale, reference: reference);
  }

  /// Deletes the cash-drawer rows of [invoice] AND queues each removal so
  /// other devices drop them too (Kotlin deleteCashTransactionsByReference).
  Future<void> _deleteCashByReference(Transaction txn, String invoice) =>
      SyncQueueHelper.deleteCashTransactionsByReference(txn, invoice);

  /// Kotlin `PaymentDao.linkedPaidForBill()`: standalone payments recorded via
  /// "Receive Payment > link to bill" (billReference == bill, but NOT the bill's
  /// own embedded row, whose reference == bill). They are already inside the
  /// bill's `paid`, so an edit must not record that money again in the cash book.
  Future<double> _linkedPaidForBill(Transaction txn, String bill) async {
    final r = await txn.rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS s FROM payments WHERE billReference = ? AND reference != ?',
      [bill, bill],
    );
    if (r.isEmpty) return 0.0;
    return (r.first['s'] as num?)?.toDouble() ?? 0.0;
  }

  /// Kotlin `reverseCashByReference()`: the original cash rows stay untouched;
  /// a new dated reversal row (`return:<ref>`) is written instead, split across
  /// the original methods in proportion.
  Future<void> _reverseCash(Transaction txn, String reference, double amount, String type,
      String label, int now) async {
    if (amount <= 0.009) return;
    final rows = await txn.query('cash_transactions', where: 'reference=?', whereArgs: [reference]);
    if (rows.isEmpty) return;
    final originalTotal = rows.fold<double>(0, (sum, r) => sum + (r['amount'] as num).toDouble());
    if (originalTotal <= 0.009) return;
    final ratio = (amount / originalTotal).clamp(0.0, 1.0);
    for (final r in rows) {
      final portion = (r['amount'] as num).toDouble() * ratio;
      if (portion <= 0.009) continue;
      final reversal = CashTransaction(
        type: type,
        method: (r['method'] as String?) ?? 'cash',
        amount: portion,
        reason: label,
        reference: 'return:$reference',
        createdAt: now,
      );
      final id = await txn.insert('cash_transactions', reversal.toMap());
      await _enqueueSync(txn, 'cash_transaction', id.toString(), 'create', reversal.toMap());
    }
  }

  /// Kotlin `SyncQueueHelper.voidLinkedPayments()`: bill-linked payments would
  /// otherwise live on as orphan "standalone" payments after a return/delete.
  ///  - [refundType] != null (RETURN): money goes back -> dated reversal of each
  ///    linked payment's cash row, then the payment row is dropped.
  ///  - [refundType] == null (DELETE): payment row + its cash rows are dropped.
  /// Party balance is NOT touched: the bill's own reversal uses total - paid and
  /// `paid` already includes these payments.
  Future<void> _voidLinkedPayments(Transaction txn, String billRef, int now,
      {String? refundType, String refundLabel = ''}) async {
    final rows = await txn.query('payments',
        where: 'billReference = ? AND reference != ?', whereArgs: [billRef, billRef]);
    for (final p in rows) {
      final ref = (p['reference'] as String?) ?? '';
      if (refundType != null) {
        await _reverseCash(txn, ref, (p['amount'] as num).toDouble(), refundType, refundLabel, now);
      } else {
        await _deleteCashByReference(txn, ref);
      }
      await SyncQueueHelper.deletePaymentRow(txn, Map<String, Object?>.from(p));
    }
  }

  // ---------------------------------------------------------------- Load edit

  /// Re-opens a saved bill. Mirrors `LoadSaleForEditUseCase`.
  Future<SaleForEdit?> loadForEdit(String invoice) async {
    _requireAdmin();
    final db = await AppDatabase.instance.database;
    final saleRows = await db.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
    if (saleRows.isEmpty) return null;
    final sale = Sale.fromMap(saleRows.first);
    final itemRows = await db.query('sale_items', where: 'invoice=?', whereArgs: [invoice], orderBy: 'id ASC');
    final items = itemRows.map(SaleItem.fromMap).toList();

    var customerName = '';
    if (sale.customerId != null) {
      final c = await db.query('customers', where: 'id=?', whereArgs: [sale.customerId], limit: 1);
      if (c.isNotEmpty) customerName = (c.first['name'] as String?) ?? '';
    }

    final lines = <SaleLine>[];
    for (final si in items) {
      final pr = await db.query('products', where: 'barcode=?', whereArgs: [si.barcode], limit: 1);
      final product = pr.isEmpty ? null : Product.fromMap(pr.first);
      lines.add(SaleLine(
        itemName: si.product,
        barcode: si.barcode,
        qty: si.qty,
        unit: si.unit.isEmpty ? (product?.unit ?? '') : si.unit,
        unitPrice: si.unitPrice,
        cost: si.cost,
        amount: si.amount,
        mainUnit: product?.unit ?? '',
        secondaryUnit: product?.secondaryUnit ?? '',
        secondaryUnitQty: product?.secondaryUnitQty ?? 0.0,
        tertiaryUnit: product?.tertiaryUnit ?? '',
        tertiaryUnitQty: product?.tertiaryUnitQty ?? 0.0,
      ));
    }
    // Mirrors paymentsForInvoice(): the bill's own cash-in rows, oldest first.
    // Only 2+ rows count as a split (a single row is the normal method+paid).
    final cashRows = await db.query('cash_transactions',
        where: 'reference=? AND type=? AND reason=?', whereArgs: [invoice, 'IN', 'Sale'], orderBy: 'id ASC');
    final payments = cashRows
        .map((r) => PayEntry(_methodTitle((r['method'] as String?) ?? 'cash'), (r['amount'] as num).toDouble()))
        .toList();
    return SaleForEdit(sale, items, customerName, lines, payments.length >= 2 ? payments : const <PayEntry>[]);
  }

  static String _methodTitle(String m) => m.toLowerCase() == 'bank' ? 'Bank' : 'Cash';

  /// Double-bill alert: an existing, non-returned bill for the same customer
  /// (blank = Walk-in), same total, on the same calendar day as [saleDateMillis].
  /// [excludeInvoice] skips the bill being edited. Returns null when none.
  Future<Sale?> findDuplicateSale({
    required String customerName,
    required double total,
    required int saleDateMillis,
    String? excludeInvoice,
  }) async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery(
      'SELECT s.*, c.name AS _cname FROM sales s LEFT JOIN customers c ON c.id = s.customerId '
      "WHERE s.status != 'returned' ORDER BY s.createdAt DESC",
    );
    final wantedDate = DateTime.fromMillisecondsSinceEpoch(saleDateMillis);
    for (final r in rows) {
      final sale = Sale.fromMap(r);
      if (excludeInvoice != null && sale.invoice == excludeInvoice) continue;
      if (isDuplicateSale(
        candidateCustomer: (r['_cname'] as String?) ?? '',
        candidateTotal: sale.total,
        candidateDate: DateTime.fromMillisecondsSinceEpoch(sale.createdAt),
        wantedCustomer: customerName,
        wantedTotal: total,
        wantedDate: wantedDate,
      )) {
        return sale;
      }
    }
    return null;
  }

  /// Mirrors `saveSale()` (RoomSaleRepository) for BOTH a new bill and — when
  /// [editInvoice] is given — an edit of a saved one (admin only).
  ///
  /// New bill: checks stock for every line against current product state,
  /// creates the customer if new, inserts the sale + items, decreases stock,
  /// adds any due to the customer's balance and records a cash-in.
  ///
  /// Edit: inside the SAME transaction it first gives back stock only for the
  /// original rows that were actually changed/removed ([saleEditDiff]),
  /// reverses the original due, replaces the items and cash rows, updates the
  /// sale row IN PLACE (status is kept), then re-applies stock only for
  /// changed lines. A line left untouched never touches stock, so an edit of
  /// e.g. just the customer can't fail with a false "stock badal gaya".
  ///
  /// Throws [SaleStockException] if a line's stock is no longer available,
  /// [SaleCreditLimitException] (unless [overrideCreditLimit]) or
  /// [ArgumentError] for bad input / a non-admin edit.
  Future<String> saveSale({
    required List<SaleLine> lines,
    required String customerName,
    required double discountInput,
    required double paidInput,
    required String saleType, // 'retail' or 'wholesale'
    required int saleDateMillis,
    String paymentMethod = 'Cash',
    List<PayEntry> payments = const [],
    bool overrideCreditLimit = false,
    String? editInvoice,
    // Kotlin SaleSaveResult.stockWarnings: agar kisi line ka stock update na ho saka
    // (product nahi mila / 0 rows) to yahan warning aati hai; caller dikhata hai.
    List<String>? stockWarnings,
    // Udhaar bill ki payment date (din ki shuruaat, millis). null = pehle wali (edit) ya 0 (naya) rakho.
    int? dueDateMillis,
    // "Kis ke liye" (customer kisi aur ke naam par le gaya). null = edit par pehle wala, naye par ''.
    String? forWhom,
    // Bill se zyada diya aur "purane khate mein jama" chuna: is raqam ki general wasooli ISI transaction mein
    // (sirf naya bill + customer). [extraMethod]: cash / bank.
    double extraToAccount = 0,
    String extraMethod = 'cash',
  }) async {
    final isEdit = editInvoice != null;
    if (isEdit) _requireAdmin();

    if (lines.isEmpty) {
      throw ArgumentError('Add at least one item');
    }
    if (!discountInput.isFinite || discountInput < 0) {
      throw ArgumentError('Discount finite aur zero ya us se zyada hona chahiye');
    }
    if (!paidInput.isFinite || paidInput < 0) {
      throw ArgumentError('Paid amount finite aur zero ya us se zyada hona chahiye');
    }
    for (final line in lines) {
      if (!line.qty.isFinite || line.qty <= 0.0) {
        throw ArgumentError('"${line.itemName}" ki qty finite aur 0 se zyada honi chahiye');
      }
      if (!line.unitPrice.isFinite || line.unitPrice < 0.0) {
        throw ArgumentError('"${line.itemName}" ka rate finite aur negative nahi ho sakta');
      }
      if (!line.amount.isFinite || line.amount < 0.0 || !line.cost.isFinite || line.cost < 0.0) {
        throw ArgumentError('"${line.itemName}" ka amount/cost valid hona chahiye');
      }
    }

    final subtotal = lines.fold<double>(0, (sum, l) => sum + l.amount);
    if (!subtotal.isFinite) throw ArgumentError('Sale total finite hona chahiye');
    // Mirrors DiscountCalculator.compute() inline (kept in sync with
    // lib/utils/discount_calculator.dart).
    final safeSubtotal = subtotal < 0 ? 0.0 : subtotal;
    final discount = discountInput.clamp(0.0, safeSubtotal);
    // Bill total poore rupee par (nearest Rs), same as DiscountCalculator.
    final rawTotal = safeSubtotal - discount;
    final total = rawTotal < 0 ? 0.0 : rawTotal.roundToDouble();
    // Split Payment: when rows exist their sum IS the paid amount.
    final cleanRows = cleanPayments(payments);
    final paid = effectivePaidInput(cleanRows, paidInput).clamp(0.0, total);
    final due = (total - paid) < 0 ? 0.0 : (total - paid);

    if (due > 0.009 && customerName.trim().isEmpty) {
      throw ArgumentError('Due amount ke liye Customer zaroori hai');
    }

    // Books lock (din band): band hisse ka bill / tareekh na badle. Validation ke BAAD (ghalat input par pehle wahi
    // ghalti, DB chhuye baghair) aur DB ka kaam shuru hone se PEHLE.
    if (editInvoice != null) await BooksLock.ensureSaleOpen(editInvoice);
    await BooksLock.ensureOpen(saleDateMillis);
    final db = await AppDatabase.instance.database;

    // `final` so they stay promotable (non-null) inside the transaction closure.
    final Sale? original;
    final List<SaleItem> originalItems;
    if (isEdit) {
      final rows = await db.query('sales', where: 'invoice=?', whereArgs: [editInvoice], limit: 1);
      if (rows.isEmpty) {
        throw ArgumentError('Ye bill nahi mila — shayad delete ho chuka hai');
      }
      original = Sale.fromMap(rows.first);
      if (original.status == 'returned') {
        throw ArgumentError('Returned sale edit nahi ho sakti (stock aur balance do baar ulta ho jate hain)');
      }
      final itemRows =
          await db.query('sale_items', where: 'invoice=?', whereArgs: [editInvoice], orderBy: 'id ASC');
      originalItems = itemRows.map(SaleItem.fromMap).toList();
    } else {
      original = null;
      originalItems = const <SaleItem>[];
    }

    final method = paymentMethodLabel(paid: paid, payments: cleanRows, singleMethod: paymentMethod);
    final customers = await CustomerRepository.instance.listAll();
    final customer =
        customers.where((c) => c.name.toLowerCase() == customerName.trim().toLowerCase()).firstOrNull;

    // A bill-linked payment belongs to the original party ledger. Reassigning
    // the bill alone would leave that payment attached to the old customer while
    // its amount is carried into the new customer's paid total. Refuse the edit
    // until the payment is explicitly unlinked/reassigned in the payment flow.
    if (original != null && original.customerId != customer?.id) {
      final linked = await db.rawQuery(
        'SELECT COALESCE(SUM(amount), 0) AS total FROM payments WHERE billReference = ? AND reference != ?',
        [original.invoice, original.invoice],
      );
      final linkedAmount = (linked.first['total'] as num?)?.toDouble() ?? 0.0;
      if (linkedAmount > 0.009) {
        throw ArgumentError('Linked payment maujood hai. Pehle payment ko unlink/reassign karen, phir customer badlein.');
      }
    }

    // Bill-linked payments (Receive Payment > link to bill) already hold real money with their own cash rows.
    // Total unse neeche ho jaye to `paid` clamp hota hai aur extra raqam na cash book mein rehti hai, na party
    // balance (advance) mein — chupke se gayab. Is liye aisa edit rok do; pehle payment edit/delete ho.
    if (original != null) {
      final linkedRows = await db.rawQuery(
        'SELECT COALESCE(SUM(amount), 0) AS total FROM payments WHERE billReference = ? AND reference != ?',
        [original.invoice, original.invoice],
      );
      final linkedPaid = (linkedRows.first['total'] as num?)?.toDouble() ?? 0.0;
      if (total + 0.009 < linkedPaid) {
        throw ArgumentError(
            'Is bill par Rs ${linkedPaid.toStringAsFixed(0)} ki linked payment maujood hai, bill total (Rs ${total.toStringAsFixed(0)}) us se kam nahi ho sakta. Pehle payment ko edit ya delete karen.');
      }
    }

    // Credit-limit validation is performed against the transaction snapshot below.

    final invoice = editInvoice ?? nextInvoiceNumber(saleDateMillis);
    final now = DateTime.now().millisecondsSinceEpoch;

    if (overrideCreditLimit && !await CreditOverridePolicy.currentUserMayOverride()) {
      throw ArgumentError('Credit limit se upar ka bill save karne ke liye admin ya manager ki ijazat zaroori hai.');
    }

    // Cross-device check (opt-in, fail-open). Runs before anything is written; the local transaction check
    // below still runs afterwards.
    if (customer != null && customer.creditLimit > 0.0 && !overrideCreditLimit) {
      var net = due;
      if (original != null && original.customerId == customer.id) net -= (original.total - original.paid);
      await _serverCreditCheck(
          customer: customer, amount: net, reservationId: 'sale:$invoice:${DeviceTag.current}');
    }

    await db.transaction((txn) async {
      // Same-device concurrent saves are serialized and validated against the
      // ledger snapshot used by this write. Cross-device enforcement still
      // requires a server-authoritative transaction when cloud writes are enabled.
      if (customer?.id != null && !overrideCreditLimit) {
        final freshRows = await txn.query('customers', where: 'id = ?', whereArgs: [customer!.id], limit: 1);
        if (freshRows.isNotEmpty) {
          final freshCustomer = Customer.fromMap(freshRows.first);
          if (freshCustomer.creditLimit > 0.0) {
            final liveRunning = await PartyRepository.instance.liveCustomerBalanceIn(txn, freshCustomer.id!);
            var projected = partyClosing(opening: freshCustomer.openingBalance, running: liveRunning,
                stuck: freshCustomer.stuckBalance) + due;
            if (original != null && original.customerId == freshCustomer.id) {
              projected -= (original.total - original.paid);
            }
            if (projected > freshCustomer.creditLimit + 0.009) {
              throw SaleCreditLimitException(freshCustomer.name, freshCustomer.creditLimit, projected);
            }
          }
        }
      }

      final diff = original != null ? saleEditDiff(lines, originalItems) : null;
      bool needsStock(int index) => diff == null || diff.changedLineIndices.contains(index);

      // Dart 3.13: baad mein assign hone wala `final Sale? original` closure ke andar promote nahi hota —
      // initializer wala local copy promote hota hai.
      final orig = original;
      final laterByKey = <String, double>{};
      if (orig != null) {
        // Only original rows that were changed/removed give stock back —
        // untouched rows keep the stock they already deducted.
        for (final si in diff!.itemsToReverse) {
          final pr = await txn.query('products', where: 'barcode=?', whereArgs: [si.barcode], limit: 1);
          final product = pr.isEmpty ? null : Product.fromMap(pr.first);
          await _increaseStock(txn, si.barcode, saleItemSmallestQty(si, product), now,
              type: MovementType.saleEditReversal, reference: invoice);
        }
        // Reverse the original due (or advance) — nonzero either way.
        final originalOutstanding = orig.total - orig.paid;
        final origCustomerId = orig.customerId;
        if (origCustomerId != null && originalOutstanding.abs() > 0.009) {
          await _adjustCustomerBalance(txn, origCustomerId, -originalOutstanding, now, reference: invoice);
        }
        // "Baad mein dena" (v44) edit ke baad bhi yaad rahe: barcode|unit => qty (lines dobara bante hain).
        for (final r in await txn.query('sale_items', where: 'invoice=?', whereArgs: [invoice])) {
          final later = (r['laterQty'] as num?)?.toDouble() ?? 0;
          if (later > 0) {
            final k = '${r['barcode']}|${r['unit']}';
            laterByKey[k] = (laterByKey[k] ?? 0) + later;
          }
        }
        await txn.delete('sale_items', where: 'invoice=?', whereArgs: [invoice]);
        await _deleteCashByReference(txn, invoice);
      }

      // Stock availability check per product (after any reversal above) —
      // aborts the whole save if short. Only lines that will deduct stock
      // are checked, so an untouched line whose product was since deleted
      // can't block an unrelated edit.
      final indicesByBarcode = <String, List<int>>{};
      for (var i = 0; i < lines.length; i++) {
        indicesByBarcode.putIfAbsent(lines[i].barcode, () => <int>[]).add(i);
      }
      final productByBarcode = <String, Product>{};
      final allowShort = await StockPolicy.readFrom(txn);
      for (final entry in indicesByBarcode.entries) {
        final anyNeedsStock = entry.value.any(needsStock);
        final rows = await txn.query('products', where: 'barcode=?', whereArgs: [entry.key], limit: 1);
        if (rows.isEmpty) {
          if (anyNeedsStock) {
            throw SaleStockException('Stock badal gaya hai — item nahi mila. Bill dobara check karen.');
          }
          continue;
        }
        final product = Product.fromMap(rows.first);
        if (anyNeedsStock) {
          final needed = entry.value
              .where(needsStock)
              .fold<double>(0, (sum, i) => sum + product.toSmallestUnits(lines[i].qty, lines[i].unit));
          if (!hasEnoughStock(product.stock, needed)) {
            if (!allowShort) {
              throw SaleStockException(
                'Stock badal gaya hai — "${product.name}" mein sirf ${_trimNum(product.stock)} ${product.smallestUnitName()} available hai. Bill dobara check karen.',
              );
            }
            // Setting ON: sale rukti nahi — stock minus mein jata hai, sirf warning.
            stockWarnings?.add(StockPolicy.shortWarning(product.name, product.stock, needed, product.smallestUnitName()));
          }
        }
        productByBarcode[entry.key] = product;
      }

      int? customerId = customer?.id;
      if (customerId == null && customerName.trim().isNotEmpty) {
        customerId = await txn.insert('customers', {
          'name': customerName.trim(),
          'phone': '',
          'creditLimit': 0.0,
          'openingBalance': 0.0,
          'balance': 0.0,
          'updatedAt': now,
          'dirty': 1,
        });
        // FIX: naya customer cloud par bhi jaye (pehle sirf due wale bill ka increment_balance jata tha;
        // poora paid bill hone par ye customer doosre devices par kabhi nahi pahunchta tha).
        await SyncQueueHelper.enqueueCustomer(txn, customerId);
      }

      // A brand-new bill must not reuse an invoice number (double-tap /
      // retry); an edit reuses its own row, so it is exempt.
      if (original == null) {
        final dup = await txn.query('sales', where: 'invoice=?', whereArgs: [invoice], limit: 1);
        if (dup.isNotEmpty) {
          throw SaleStockException('Invoice number "$invoice" pehle se mojood hai. Dobara try karen.');
        }
      }

      final sale = Sale(
        invoice: invoice,
        customerId: customerId,
        subtotal: subtotal,
        discount: discount,
        tax: 0.0,
        total: total,
        paid: paid,
        paymentMethod: method.toLowerCase(),
        saleType: saleType,
        createdAt: saleDateMillis,
        // A returned sale stays returned through an edit.
        status: original?.status ?? 'active',
        updatedAt: now,
        // Edit par dueDate reset na ho (Kotlin: "reset-to-0 dueDate on every edit" FIX).
        dueDate: dueDateMillis ?? original?.dueDate ?? 0,
        forWhom: (forWhom ?? original?.forWhom ?? '').trim(),
      );
      if (original != null) {
        // True in-place UPDATE keyed by invoice (never delete + re-insert).
        await txn.update('sales', sale.toMap(), where: 'invoice=?', whereArgs: [invoice]);
        // Edit par "kis ke liye" hataya gaya (toMap khali naam nahi bhejta).
        if (sale.forWhom.isEmpty && (original?.forWhom ?? '').isNotEmpty) {
          await txn.update('sales', {'forWhom': ''}, where: 'invoice=?', whereArgs: [invoice]);
        }
      } else {
        await txn.insert('sales', sale.toMap());
      }

      // costPending: har barcode ka stock deduct hone se PEHLE (edit mein reversal ke baad), line ba line ghatta hua.
      final runningStock = <String, double>{
        for (final e in productByBarcode.entries) e.key: e.value.stock,
      };
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        // An untouched line keeps the factor frozen when it was first sold;
        // re-stamping it with today's ladder would make a later
        // delete/return reverse a different qty than was deducted.
        final unchangedOriginal = diff?.unchangedOriginalByIndex[i];
        final factor = unchangedOriginal != null
            ? unchangedOriginal.conversionFactor
            : (productByBarcode[line.barcode]?.smallestPerUnitOf(line.unit) ?? 0.0);
        var lineCost = line.cost;
        var pendingQty = 0.0;
        var pendingEst = 0.0;
        var backfillLog = '';
        if (unchangedOriginal != null) {
          // Bilkul na badli line: pending status aur bhari hui cost jaisi thi waisi (stock dobara touch nahi hota).
          pendingQty = unchangedOriginal.pendingQty;
          pendingEst = unchangedOriginal.pendingEst;
          backfillLog = unchangedOriginal.backfillLog;
          if (pendingQty > kPendingEpsilon || backfillLog.isNotEmpty) lineCost = unchangedOriginal.cost;
        } else {
          final prod = productByBarcode[line.barcode];
          if (prod != null) {
            final needed = prod.toSmallestUnits(line.qty, line.unit);
            final before = runningStock[line.barcode] ?? prod.stock;
            final fac = prod.smallestUnitFactor();
            final p = CostBackfill.pendingForSale(
              needed: needed,
              stockBefore: before,
              costPerSmallest: costPerSmallestOf(prod.cost, fac),
              lineCost: line.cost,
            );
            pendingQty = p.pendingQty;
            pendingEst = p.pendingEst;
            runningStock[line.barcode] = before - needed;
          }
        }
        // Edit: pehle "baad mein" thi to wapas (nayi qty tak); ek hi item ki kai lines mein baant kar.
        final laterKey = '${line.barcode}|${line.unit}';
        final laterLeft = laterByKey[laterKey] ?? 0;
        final later = laterLeft > 0 ? clampLater(laterLeft, line.qty) : 0.0;
        if (later > 0) laterByKey[laterKey] = laterLeft - later;
        await txn.insert('sale_items', {
          'invoice': invoice,
          'barcode': line.barcode,
          'product': line.itemName,
          'qty': line.qty,
          'unit': line.unit,
          'unitPrice': line.unitPrice,
          'cost': lineCost,
          'amount': line.amount,
          'conversionFactor': factor,
          'pendingQty': pendingQty,
          'pendingEst': pendingEst,
          'backfillLog': backfillLog,
          if (later > 0) 'laterQty': later,
        });
      }

      await _enqueueSync(txn, 'sale', invoice, original != null ? 'update' : 'create', {
        'invoice': invoice,
        'customerId': customerId,
        'total': total,
        'paid': paid,
        'itemCount': lines.length,
      });

      for (var i = 0; i < lines.length; i++) {
        if (!needsStock(i)) continue;
        final line = lines[i];
        final product = productByBarcode[line.barcode];
        if (product == null) continue;
        final smallest = product.toSmallestUnits(line.qty, line.unit);
        final rowsAffected = await txn.rawUpdate(
          'UPDATE products SET stock = stock - ?, dirty = 1, updatedAt = ? WHERE barcode = ?',
          [smallest, now, line.barcode],
        );
        if (rowsAffected != 1) {
          // Warning nahi: poori sale rollback, warna bill ban jata hai aur stock kam nahi hota.
          throw SaleStockException('"${line.itemName}" ka stock update nahi ho saka. Sale save nahi hui — dobara try karen.');
        }
        await SyncQueueHelper.enqueueStockDelta(txn, line.barcode, -smallest);
        await StockLedger.log(txn,
            barcode: line.barcode,
            type: original != null ? MovementType.saleEdit : MovementType.sale,
            signedQty: -smallest,
            reference: invoice,
            now: now);
      }

      if (customerId != null && (total - paid).abs() > 0.009) {
        await _adjustCustomerBalance(txn, customerId, total - paid, now, reference: invoice);
      }

      // One cash-in row per payment method (Split Payment); the single-method
      // path is exactly the old one-row behaviour. Dated with the SALE's date
      // (not today) so a back-dated bill shows in the Cash Register on its own
      // day.
      final effectiveRows = cleanRows.isNotEmpty
          ? cleanRows
          : (paid > 0.009 ? [PayEntry(paymentMethod, paid)] : const <PayEntry>[]);
      if (paid > 0.009) {
        // Editing a bill that already had bill-linked payments: `paid` (pre-filled
        // from sale.paid) already includes them and they keep their own cash row,
        // so re-creating a full-`paid` cash-in would count that money twice.
        final linkedPaid = original != null ? await _linkedPaidForBill(txn, invoice) : 0.0;
        // Rows can add up to more than the bill (paid was clamped to total):
        // trim the overshoot off the last rows so cash-in == paid exactly.
        var remaining = paid;
        final trimmed = <PayEntry>[];
        for (final row in effectiveRows) {
          if (remaining <= 0.009) break;
          final amount = row.amount > remaining ? remaining : row.amount;
          remaining -= amount;
          trimmed.add(PayEntry(row.method, amount));
        }
        final cashRows = subtractLinkedPaid(trimmed, linkedPaid);
        for (final row in cashRows) {
          final amount = row.amount;
          final cashTx = CashTransaction(
            type: 'IN',
            method: row.method.toLowerCase(),
            amount: amount,
            reason: 'Sale',
            reference: invoice,
            createdAt: saleDateMillis,
          );
          final cashTxId = await txn.insert('cash_transactions', cashTx.toMap());
          await _enqueueSync(txn, 'cash_transaction', cashTxId.toString(), 'create', cashTx.toMap());
        }
      }

      // Zaid raqam purane khate mein — bill ke saath hi (adhi save kabhi nahi).
      if (original == null && customerId != null && extraToAccount > 0.009) {
        await PaymentRepository.instance.insertGeneralInTxn(txn,
            isCustomer: true,
            partyId: customerId,
            partyName: customerName.trim(),
            amount: extraToAccount,
            method: extraMethod.toLowerCase() == 'bank' ? 'bank' : 'cash',
            note: 'Purana baqaya (bill $invoice ke saath)',
            dateMillis: saleDateMillis,
            reference: '$invoice-old');
      }
    });

    await ProductRepository.instance.refresh();
    await CustomerRepository.instance.refresh();
    await _notify();
    await _logAudit(
      isEdit ? 'sale_edit' : 'sale_create',
      invoice,
      'total=$total paid=$paid method=$method customer=${customerName.trim().isEmpty ? 'walk-in' : customerName.trim()}',
    );
    return invoice;
  }

}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
