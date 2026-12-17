import 'package:sqflite/sqflite.dart';

import '../models/due_renewal.dart';
import '../models/misc_entities.dart';
import '../services/session.dart';
import 'app_database.dart';
import 'customer_repository.dart';
import 'recycle_bin_repository.dart';
import 'supplier_repository.dart';
import '../sync/device_tag.dart';
import '../sync/sync_queue_helper.dart';
import 'balance_writer.dart';
import 'balance_audit_repository.dart' show BalanceReason;
import 'books_lock.dart';

/// A bill a payment can be linked to (Kotlin `BillOption`).
class BillOption {
  final String label;
  final String ref;
  const BillOption(this.label, this.ref);
}

/// One row of the payments report (Kotlin `ReportRow`).
class PaymentRow {
  final Payment payment;
  final String partyName;
  final int? partyId;
  final bool isCustomer;
  const PaymentRow(this.payment, this.partyName, this.partyId, this.isCustomer);
}

/// Khata adjustment (credit / debit note) ka `payments.method`. CASH NAHI: na galla, na bank, na bill —
/// sirf party ka hisaab. Payments Report, wasooli aur "aaj ki wasooli" mein nahi ginta.
const String adjustmentMethod = 'adjustment';

/// Ports the payment logic of PartyTransactionActivity.kt
/// (savePayment / updatePayment / deletePayment / applyBillPaidDelta) and the
/// query of PaymentsReportActivity.kt. Every write that touches balance +
/// cash + bill runs in ONE transaction.
class PaymentRepository {
  PaymentRepository._();
  static final PaymentRepository instance = PaymentRepository._();

  static String _reason(bool isCustomer, String partyName, String note) =>
      (isCustomer ? 'Payment received from $partyName' : 'Payment made to $partyName') +
      (note.isNotEmpty ? ' | $note' : '');

  /// SyncQueueHelper.enqueueLegacy: asal payload DB se (Android shape) — hamesha data likhne ke BAAD.
  Future<void> _enqueue(DatabaseExecutor txn, String type, String id, String op, Map<String, Object?> payload) =>
      SyncQueueHelper.enqueueLegacy(txn, type, id, op, payload);

  Future<void> _adjustBalance(DatabaseExecutor txn, bool isCustomer, int partyId, double delta,
      {String reference = ''}) async {
    await BalanceWriter.add(txn,
        customer: isCustomer, partyId: partyId, delta: delta, reason: BalanceReason.payment, reference: reference);
  }

  /// Recycle Bin restore: delete ka ulta — party balance wapas ghata (payment dubara lagi) aur bill ka `paid` barhao.
  Future<void> reapplyRestored(DatabaseExecutor txn,
      {required bool isCustomer, int? partyId, required double amount, String billReference = ''}) async {
    if (partyId != null) await _adjustBalance(txn, isCustomer, partyId, -amount, reference: billReference);
    await _applyBillPaidDelta(txn, isCustomer, billReference, amount);
  }

  /// Payment kis bill ke `paid` mein gini jati hai: linked ([Payment.billReference]) ya bill ki APNI row
  /// (purchase save par banti hai: reference == billNo, billReference khali). Dono na hon => '' (alag payment).
  /// FIX (Dec 2026, fuzz test): apni row badalne / mitane par supplier ka balance badalta tha magar bill ka
  /// `paid` nahi => khata != balance.
  Future<String> _effectiveBill(DatabaseExecutor txn, bool isCustomer, Payment p) async {
    if (p.billReference.isNotEmpty) return p.billReference;
    final table = isCustomer ? 'sales' : 'purchases';
    final key = isCustomer ? 'invoice' : 'billNo';
    final r = await txn.query(table, columns: [key], where: '$key = ?', whereArgs: [p.reference], limit: 1);
    return r.isEmpty ? '' : p.reference;
  }

  /// Applies [delta] to the linked bill's `paid`, clamped to [0, total].
  Future<void> _applyBillPaidDelta(DatabaseExecutor txn, bool isCustomer, String billRef, double delta) async {
    if (billRef.isEmpty || delta == 0) return;
    final table = isCustomer ? 'sales' : 'purchases';
    final key = isCustomer ? 'invoice' : 'billNo';
    final rows = await txn.query(table, where: '$key = ?', whereArgs: [billRef], limit: 1);
    if (rows.isEmpty) return;
    final total = (rows.first['total'] as num).toDouble();
    final paid = (rows.first['paid'] as num).toDouble();
    final newPaid = (paid + delta).clamp(0.0, total).toDouble();
    await txn.update(
      table,
      {'paid': newPaid, 'dirty': 1, 'updatedAt': DateTime.now().millisecondsSinceEpoch},
      where: '$key = ?',
      whereArgs: [billRef],
    );
    await _enqueue(txn, isCustomer ? 'sale' : 'purchase', billRef, 'update', {'paid': newPaid});
  }

  /// Customer ne partial payment di (bill abhi baqi) => us ke open bills ki due date aage (aaj + muddat).
  /// Sirf wo bills jin par date set thi; poora ada bill open nahi hota isliye na chhua jata.
  Future<void> _renewDueDates(DatabaseExecutor txn, int partyId) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = await txn.rawQuery(
      'SELECT s.invoice AS invoice, s.dueDate AS dueDate, s.createdAt AS createdAt, c.dueDays AS dueDays '
      'FROM sales s LEFT JOIN customers c ON c.id = s.customerId '
      "WHERE s.customerId = ? AND s.status = 'active' AND (s.total - s.paid) > 0.009 AND s.dueDate > 0",
      [partyId],
    );
    for (final r in rows) {
      final old = (r['dueDate'] as num).toInt();
      final next = renewedDueDate(
        nowMillis: now,
        oldDue: old,
        createdAt: (r['createdAt'] as num).toInt(),
        customerDays: (r['dueDays'] as num?)?.toInt() ?? 0,
      );
      if (next <= 0 || next == old) continue;
      final invoice = r['invoice'] as String;
      await txn.update('sales', {'dueDate': next, 'dirty': 1, 'updatedAt': now},
          where: 'invoice = ?', whereArgs: [invoice]);
      await _enqueue(txn, 'sale', invoice, 'update', {'dueDate': next});
    }
  }

  /// Bill ka baaqi (total - paid); bill na mile to null.
  Future<double?> _billRemaining(DatabaseExecutor txn, bool isCustomer, String billRef) async {
    if (billRef.isEmpty) return null;
    final rows = await txn.query(isCustomer ? 'sales' : 'purchases',
        columns: ['total', 'paid'], where: '${isCustomer ? 'invoice' : 'billNo'} = ?', whereArgs: [billRef], limit: 1);
    if (rows.isEmpty) return null;
    final left = (rows.first['total'] as num).toDouble() - (rows.first['paid'] as num).toDouble();
    return left < 0 ? 0.0 : left;
  }

  /// Dropdown label: "INV-1 \u2022 Rs 5000 \u2022 baqi Rs 2000" (poora ada ho to "ada").
  static String _billLabel(String ref, Map<String, Object?> r) {
    final total = (r['total'] as num).toDouble();
    final left = total - ((r['paid'] as num?) ?? 0).toDouble();
    return '$ref \u2022 Rs ${total.round()} \u2022 ${left > 0.009 ? 'baqi Rs ${left.round()}' : 'ada'}';
  }

  /// Recent (unreturned) bills of one party, newest first, max 50.
  ///
  /// [alsoInclude]: edit karte waqt payment ka maujooda bill (agar wo naye 50 mein na aaye, ya returned ho)
  /// bhi list mein aaye — warna dropdown use khali kar deta hai aur save par bill ka `paid` ghalat ghat jata hai.
  Future<List<BillOption>> billOptions({
    required bool isCustomer,
    required int partyId,
    String alsoInclude = '',
  }) async {
    final db = await AppDatabase.instance.database;
    final rows = isCustomer
        ? await db.query('sales',
            where: "customerId = ? AND status != 'returned'", whereArgs: [partyId], orderBy: 'createdAt DESC', limit: 50)
        : await db.query('purchases',
            where: "supplierId = ? AND status != 'returned'", whereArgs: [partyId], orderBy: 'createdAt DESC', limit: 50);
    final key = isCustomer ? 'invoice' : 'billNo';
    final out = rows.map((r) {
      final ref = (r[key] as String);
      return BillOption(_billLabel(ref, r), ref);
    }).toList();
    if (alsoInclude.isNotEmpty && !out.any((b) => b.ref == alsoInclude)) {
      final extra = await db.query(isCustomer ? 'sales' : 'purchases',
          where: '$key = ?', whereArgs: [alsoInclude], limit: 1);
      if (extra.isNotEmpty) {
        out.add(BillOption(_billLabel(alsoInclude, extra.first), alsoInclude));
      }
    }
    return out;
  }

  /// Mirrors savePayment(): payment row + party balance + cash entry + bill.
  Future<void> save({
    required bool isCustomer,
    required int partyId,
    required String partyName,
    required double amount,
    required String method,
    required String note,
    required int dateMillis,
    String billRef = '',
  }) =>
      saveSplit(
        isCustomer: isCustomer,
        partyId: partyId,
        partyName: partyName,
        parts: [(method, amount)],
        note: note,
        dateMillis: dateMillis,
        billRef: billRef,
      );

  /// Ek hi payment ko kai ذریعہ mein baantna (misal 120000 cash + 20000 bank). EK transaction mein:
  /// ya sab parts save hote hain ya koi nahi (beech mein fail hone par aadhi payment nahi bachti).
  /// Har part apni alag payment row + cash/bank entry banata hai (Payments Report mein alag method).
  /// Bill se jorne par har part bill ke baaqi ke hisab se hota hai (pehla part pehle bill mein jata hai).
  Future<void> saveSplit({
    required bool isCustomer,
    required int partyId,
    required String partyName,
    required List<(String, double)> parts,
    required String note,
    required int dateMillis,
    String billRef = '',
  }) async {
    if (parts.isEmpty) throw ArgumentError('Amount must be greater than 0');
    // Repository par bhi guard (Cash/Expense jaisa): NaN / Infinity / <= 0 se party balance kharab na ho.
    for (final (_, a) in parts) {
      if (!a.isFinite || a <= 0) throw ArgumentError('Amount must be greater than 0');
    }
    // Books lock (din band): band hisse ka bill / tareekh na badle.
    await BooksLock.ensureOpen(dateMillis);
    final db = await AppDatabase.instance.database;
    final partyType = isCustomer ? 'customer' : 'supplier';
    // Device-unique (Expense jaisa): do devices par ek hi ms mein ek hi party ka payment ho to reference na takraye.
    final baseRef = 'manual-$partyType-$partyId-${DeviceTag.current}-${DateTime.now().millisecondsSinceEpoch}';
    await db.transaction((txn) async {
      for (var i = 0; i < parts.length; i++) {
        final (method, amount) = parts[i];
        final reference = i == 0 ? baseRef : '$baseRef-s$i';
        // Bill ke baaqi se zyada payment: bill ka `paid` total par ruk jata hai, is liye poori raqam
        // bill se jorne par party balance aur bill alag ho jate (advance chupke se gayab). Isliye
        // bill ke baaqi jitna hissa bill se juray, extra hissa alag (general) payment banay.
        final remaining = await _billRemaining(txn, isCustomer, billRef);
        var linked = amount;
        var extra = 0.0;
        var linkRef = billRef;
        if (remaining != null && amount > remaining + 0.009) {
          linked = remaining;
          extra = amount - remaining;
          if (linked <= 0.009) {
            linked = 0.0;
            linkRef = '';
          }
        }
        if (linked > 0.009 || extra <= 0.009) {
          await _insertPayment(txn,
              isCustomer: isCustomer,
              partyType: partyType,
              partyId: partyId,
              partyName: partyName,
              amount: linked > 0.009 ? linked : amount,
              method: method,
              note: note,
              billRef: linkRef,
              dateMillis: dateMillis,
              reference: reference);
        }
        if (extra > 0.009) {
          await _insertPayment(txn,
              isCustomer: isCustomer,
              partyType: partyType,
              partyId: partyId,
              partyName: partyName,
              amount: extra,
              method: method,
              note: linked > 0.009 ? (note.isEmpty ? 'Extra (bill se zyada)' : '$note | Extra (bill se zyada)') : note,
              billRef: '',
              dateMillis: dateMillis,
              reference: linked > 0.009 ? '$reference-x' : reference);
        }
      }
      if (isCustomer) await _renewDueDates(txn, partyId);
    });
    await _refreshParties();
  }


  /// Customer ki ek raqam KAI bills par (purane pehle) — ek transaction, har bill ka alag payment row
  /// (bill ka `paid` + party balance + cash entry sab theek). [shares] ke baad bachi [generalAmount] bina bill
  /// ke (previous balance / advance) payment banti hai.
  Future<void> saveAllocated({
    required bool isCustomer,
    required int partyId,
    required String partyName,
    required List<MapEntry<String, double>> shares,
    required double generalAmount,
    required String method,
    required String note,
    required int dateMillis,
  }) async {
    final total = shares.fold<double>(0.0, (s, e) => s + e.value) + generalAmount;
    if (!total.isFinite || total <= 0) throw ArgumentError('Amount must be greater than 0');
    // Books lock (din band): band hisse ka bill / tareekh na badle.
    await BooksLock.ensureOpen(dateMillis);
    final db = await AppDatabase.instance.database;
    final partyType = isCustomer ? 'customer' : 'supplier';
    final base = 'manual-$partyType-$partyId-${DeviceTag.current}-${DateTime.now().millisecondsSinceEpoch}';
    await db.transaction((txn) async {
      var i = 0;
      for (final s in shares) {
        if (s.value <= 0.009) continue;
        await _insertPayment(txn,
            isCustomer: isCustomer,
            partyType: partyType,
            partyId: partyId,
            partyName: partyName,
            amount: s.value,
            method: method,
            note: note,
            billRef: s.key,
            dateMillis: dateMillis,
            reference: i == 0 ? base : '$base-b$i');
        i++;
      }
      if (generalAmount > 0.009) {
        await _insertPayment(txn,
            isCustomer: isCustomer,
            partyType: partyType,
            partyId: partyId,
            partyName: partyName,
            amount: generalAmount,
            method: method,
            note: note,
            billRef: '',
            dateMillis: dateMillis,
            reference: i == 0 ? base : '$base-g');
      }
      if (isCustomer) await _renewDueDates(txn, partyId);
    });
    await _refreshParties();
  }

  /// KHATA ADJUSTMENT (bina cash): party ka hisaab seedha theek karna — discount / credit note (supplier ne
  /// claim ke paise bill mein kaat diye), ya purana hisaab jo kisi bill mein nahi (debit).
  ///
  /// [amount] musbat => party ka balance KAM (customer ka baqaya kam / supplier ko dena kam);
  /// manfi => balance ZYADA. Ek `payments` row (method [adjustmentMethod], reference `manual-adj-…` taa ke
  /// orphan cleanup ise na chhede), party balance; cash / bank / bill row NAHI. Sync payment ki tarah.
  /// Sirf Admin (delete bhi Admin, Recycle Bin mein jata hai).
  Future<void> saveAdjustment({
    required bool isCustomer,
    required int partyId,
    required double amount,
    required String note,
    int? dateMillis,
  }) async {
    if (!Session.isAdmin) throw StateError('Sirf Admin khata adjust kar sakta hai');
    if (!amount.isFinite || amount.abs() < 0.01) throw ArgumentError('Amount must not be 0');
    // Books lock (din band): band hisse ka bill / tareekh na badle.
    if (dateMillis != null) await BooksLock.ensureOpen(dateMillis);
    final db = await AppDatabase.instance.database;
    final partyType = isCustomer ? 'customer' : 'supplier';
    final now = DateTime.now().millisecondsSinceEpoch;
    final payment = Payment(
      reference: 'manual-adj-$partyType-$partyId-${DeviceTag.current}-$now',
      partyType: partyType,
      partyId: partyId,
      amount: amount,
      method: adjustmentMethod,
      note: note.trim(),
      billReference: '',
      createdAt: dateMillis ?? now,
    );
    await db.transaction((txn) async {
      final id = await txn.insert('payments', payment.toMap());
      await _enqueue(txn, 'payment', id.toString(), 'create', payment.toMap());
      await _adjustBalance(txn, isCustomer, partyId, -amount, reference: payment.reference);
    });
    await _refreshParties();
  }

  /// Kisi aur transaction (sale / purchase save) ke ANDAR general payment (bill se na juri): payment row,
  /// party balance, cash row — sab usi transaction mein, taake bill save ho aur payment na ho aisa na ho sake.
  /// Bill save ke saath "purane khate mein" zaid raqam ke liye.
  Future<void> insertGeneralInTxn(
    DatabaseExecutor txn, {
    required bool isCustomer,
    required int partyId,
    required String partyName,
    required double amount,
    required String method,
    required String note,
    required int dateMillis,
    required String reference,
  }) async {
    if (!amount.isFinite || amount <= 0.009) return;
    await _insertPayment(txn,
        isCustomer: isCustomer,
        partyType: isCustomer ? 'customer' : 'supplier',
        partyId: partyId,
        partyName: partyName,
        amount: amount,
        method: method,
        note: note,
        billRef: '',
        dateMillis: dateMillis,
        reference: reference);
    if (isCustomer) await _renewDueDates(txn, partyId);
  }

  /// Ek payment row + party balance + cash row + (agar linked) bill ka `paid`.
  Future<void> _insertPayment(
    DatabaseExecutor txn, {
    required bool isCustomer,
    required String partyType,
    required int partyId,
    required String partyName,
    required double amount,
    required String method,
    required String note,
    required String billRef,
    required int dateMillis,
    required String reference,
  }) async {
    final payment = Payment(
      reference: reference,
      partyType: partyType,
      partyId: partyId,
      amount: amount,
      method: method,
      note: note,
      billReference: billRef,
      createdAt: dateMillis,
    );
    final id = await txn.insert('payments', payment.toMap());
    await _enqueue(txn, 'payment', id.toString(), 'create', payment.toMap());

    // Customer pays us -> they owe less; we pay supplier -> we owe less.
    await _adjustBalance(txn, isCustomer, partyId, -amount, reference: payment.reference);

    final cash = CashTransaction(
      type: isCustomer ? 'IN' : 'OUT',
      method: method.toLowerCase(),
      amount: amount,
      reason: _reason(isCustomer, partyName, note),
      reference: reference,
      createdAt: dateMillis,
    );
    final cashId = await txn.insert('cash_transactions', cash.toMap());
    await _enqueue(txn, 'cash_transaction', cashId.toString(), 'create', cash.toMap());

    await _applyBillPaidDelta(txn, isCustomer, billRef, amount);
  }

  /// Mirrors updatePayment() — balance moves only by the change in amount.
  Future<void> update({
    required Payment original,
    required bool isCustomer,
    required String partyName,
    required double newAmount,
    required String newMethod,
    required String newNote,
    required int newDateMillis,
    required String newBillRef,
  }) async {
    if (!Session.isAdmin) throw StateError('Sirf Admin ye action kar sakta hai');
    if (!newAmount.isFinite || newAmount <= 0) throw ArgumentError('Amount must be greater than 0');
    // Books lock (din band): band hisse ka bill / tareekh na badle.
    await BooksLock.ensureOpen(original.createdAt);
    await BooksLock.ensureOpen(newDateMillis);
    final db = await AppDatabase.instance.database;
    final delta = newAmount - original.amount;
    await db.transaction((txn) async {
      // Bill ki apni row (reference == bill) us bill se alag nahi ho sakti — hamesha usi bill par rahe.
      final origBill = await _effectiveBill(txn, isCustomer, original);
      final ownRow = origBill.isNotEmpty && origBill == original.reference;
      final newBill = ownRow ? origBill : newBillRef;
      // Naye bill ka baaqi (is payment ka apna purana hissa wapis jod kar) — usse zyada link nahi ho sakta.
      final left = await _billRemaining(txn, isCustomer, newBill);
      if (left != null) {
        final allowed = left + (origBill == newBill ? original.amount : 0.0);
        if (newAmount > allowed + 0.009) {
          throw ArgumentError('Amount bill ke baaqi (Rs ${allowed.toStringAsFixed(2)}) se zyada hai — amount kam karein ya bill se link hata dein');
        }
      }
      final updated = original.copyWith(
        amount: newAmount,
        // Adjustment cash nahi bana sakta (us ki cash row hi nahi) — method wahi rahe.
        method: original.method == adjustmentMethod ? adjustmentMethod : newMethod,
        note: newNote,
        createdAt: newDateMillis,
        billReference: ownRow ? original.billReference : newBillRef,
      );
      await txn.update('payments', updated.toMap(), where: 'id = ?', whereArgs: [original.id]);
      await _enqueue(txn, 'payment', original.id.toString(), 'update', updated.toMap());

      if (delta != 0 && original.partyId != null) {
        await _adjustBalance(txn, isCustomer, original.partyId!, -delta, reference: original.reference);
      }

      await txn.update(
        'cash_transactions',
        {
          'amount': newAmount,
          'method': newMethod.toLowerCase(),
          'reason': _reason(isCustomer, partyName, newNote),
          'createdAt': newDateMillis,
          'dirty': 1,
          'updatedAt': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'reference = ?',
        whereArgs: [original.reference],
      );
      for (final c in await txn.query('cash_transactions',
          columns: ['id'], where: 'reference = ?', whereArgs: [original.reference])) {
        await SyncQueueHelper.enqueueCashTransaction(txn, c['id'] as int);
      }

      if (origBill == newBill) {
        await _applyBillPaidDelta(txn, isCustomer, newBill, delta);
      } else {
        await _applyBillPaidDelta(txn, isCustomer, origBill, -original.amount);
        await _applyBillPaidDelta(txn, isCustomer, newBill, newAmount);
      }
    });
    await _refreshParties();
  }

  /// Mirrors deletePayment() — reverses exactly what save() did.
  Future<void> delete({required Payment payment, required bool isCustomer}) async {
    if (!Session.isAdmin) throw StateError('Sirf Admin ye action kar sakta hai');
    await BooksLock.ensureOpen(payment.createdAt);
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      // Tombstone ki entity id (serverId-preferred) row delete se PEHLE nikalti hai.
      // Recycle Bin snapshot (payment + cash rows + balance/bill asar ka meta) delete se pehle.
      // Bill jis ke `paid` mein yeh payment gini hai (apni row bhi) — Recycle Bin restore bhi isi ko wapas jore.
      final effBill = await _effectiveBill(txn, isCustomer, payment);
      final payRows = await txn.query('payments', where: 'reference = ?', whereArgs: [payment.reference]);
      final cashRows = await txn.query('cash_transactions', where: 'reference = ?', whereArgs: [payment.reference]);
      String who = isCustomer ? 'Customer' : 'Supplier';
      if (payment.partyId != null) {
        final pr = await txn.query(isCustomer ? 'customers' : 'suppliers',
            columns: ['name'], where: 'id = ?', whereArgs: [payment.partyId], limit: 1);
        if (pr.isNotEmpty) who = (pr.first['name'] as String?) ?? who;
      }
      await RecycleBinRepository.record(
        txn,
        kind: RecycleBinRepository.kindPayment,
        refKey: payment.reference,
        title: isCustomer ? 'Payment received: $who' : 'Payment made: $who',
        subtitle: payment.billReference.isEmpty ? payment.reference : 'Bill ${payment.billReference}',
        amount: payment.amount,
        rows: {
          'payments': [for (final r in payRows) Map<String, Object?>.from(r)],
          'cash_transactions': [for (final r in cashRows) Map<String, Object?>.from(r)],
          'meta': [
            {
              'isCustomer': isCustomer ? 1 : 0,
              'partyId': payment.partyId,
              'amount': payment.amount,
              'billReference': effBill,
            }
          ],
        },
      );

      await SyncQueueHelper.deletePaymentsByReference(txn, payment.reference);
      await SyncQueueHelper.deleteCashTransactionsByReference(txn, payment.reference);

      if (payment.partyId != null) {
        await _adjustBalance(txn, isCustomer, payment.partyId!, payment.amount, reference: payment.reference);
      }
      await _applyBillPaidDelta(txn, isCustomer, effBill, -payment.amount);
    });
    await _refreshParties();
  }

  /// Standalone payments only (Kotlin FIX Bug 1): rows whose `reference` is a
  /// real sale invoice / purchase billNo are bill-embedded cash rows, not
  /// "Receive/Make Payment" entries, so they are excluded.
  /// [fromMillis] null = all time.
  Future<List<PaymentRow>> report({int? fromMillis}) async {
    final db = await AppDatabase.instance.database;
    final customers = {for (final c in await CustomerRepository.instance.listAll()) c.id: c.name};
    final suppliers = {for (final s in await SupplierRepository.instance.listAll()) s.id: s.name};
    final saleInvoices = (await db.query('sales', columns: ['invoice'])).map((r) => r['invoice'] as String).toSet();
    final billNos = (await db.query('purchases', columns: ['billNo'])).map((r) => r['billNo'] as String).toSet();

    final rows = await db.query(
      'payments',
      where: fromMillis == null ? null : 'createdAt >= ?',
      whereArgs: fromMillis == null ? null : [fromMillis],
      orderBy: 'createdAt DESC',
    );
    final out = <PaymentRow>[];
    for (final m in rows) {
      final p = Payment.fromMap(m);
      if (saleInvoices.contains(p.reference) || billNos.contains(p.reference)) continue;
      if (p.method == adjustmentMethod) continue; // khata adjustment payment nahi (cash nahi aaya / gaya)
      if (p.partyType == 'customer') {
        final name = customers[p.partyId];
        if (name != null) out.add(PaymentRow(p, name, p.partyId, true));
      } else if (p.partyType == 'supplier') {
        final name = suppliers[p.partyId];
        if (name != null) out.add(PaymentRow(p, name, p.partyId, false));
      }
    }
    return out;
  }

  Future<void> _refreshParties() async {
    await CustomerRepository.instance.refresh();
    await SupplierRepository.instance.refresh();
  }
}
