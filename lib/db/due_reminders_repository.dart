
import 'app_database.dart';
import 'read_scope.dart';
import '../models/misc_entities.dart' show CashTransaction;
import '../sync/device_tag.dart';
import '../models/party.dart';
import '../models/return_entry.dart';
import 'customer_repository.dart';
import 'party_repository.dart';
import '../sync/sync_queue_helper.dart';
part 'due_reminders_models.dart';

/// Ports the data side of DueRemindersActivity.kt + SaleDao.dueSales()/setDueDate() +
/// PurchaseDao.duePurchases()/setDueDate() (Database.kt). UI: lib/screens/due_reminders_screen.dart.
///
/// Maths PURE functions mein hai ([dueBucket], [summarizeDue], [whatsAppDigits], [reminderMessage],
/// [overdueCustomerStatus]) taake bina DB ke test ho sake — test/due_reminders_test.dart.
///
/// Rules (Kotlin):
///  * Sirf `status = 'active'` bills jin par abhi paisa baqi ho ((total - paid) > 0.009).
///  * Jis bill par date set nahi (dueDate = 0) wo bhi dikhta hai (sab se neeche, gray) — kuch chhupta nahi.
///  * Sort: date wale pehle (purani date pehle), phir "date nahi" wale; barabar par createdAt.
///  * Date badalne par `dirty = 1`, `updatedAt`, AUR sync_queue mein entry (Kotlin FIX: warna date
///    doosri device par kabhi nahi jati).
///  * Sale edit par dueDate reset nahi hoti (SaleRepository.saveSale original.dueDate carry karta hai).

// ---------------------------------------------------------------------------
// DB
// ---------------------------------------------------------------------------

class DueRemindersRepository {
  DueRemindersRepository._();
  static final DueRemindersRepository instance = DueRemindersRepository._();

  Future<Map<int, ({String name, String phone, double closing, int createdAt})>> _customerClosings() async {
    final db = await AppDatabase.instance.database;
    // LIVE closing (Party Dashboard jaisa: opening + ledger + stuck) — stored `balance` drift kar sakta hai.
    final live = await PartyRepository.instance.liveCustomerBalances();
    final out = <int, ({String name, String phone, double closing, int createdAt})>{};
    for (final r in await db.rawQuery('SELECT id, name, phone, openingBalance, stuckBalance FROM customers')) {
      final id = (r['id'] as num).toInt();
      out[id] = (
        name: (r['name'] as String?) ?? '',
        phone: (r['phone'] as String?) ?? '',
        closing: partyClosing(
          opening: ((r['openingBalance'] as num?) ?? 0).toDouble(),
          running: live[id] ?? 0.0,
          stuck: ((r['stuckBalance'] as num?) ?? 0).toDouble(),
        ),
        createdAt: 0,
      );
    }
    return out;
  }

  Future<Map<int, ({String name, String phone, double closing, int createdAt})>> _supplierClosings() async {
    final db = await AppDatabase.instance.database;
    final live = await PartyRepository.instance.liveSupplierBalances();
    final out = <int, ({String name, String phone, double closing, int createdAt})>{};
    for (final r in await db.rawQuery('SELECT id, name, phone, openingBalance FROM suppliers')) {
      final id = (r['id'] as num).toInt();
      out[id] = (
        name: (r['name'] as String?) ?? '',
        phone: (r['phone'] as String?) ?? '',
        closing: partyClosing(opening: ((r['openingBalance'] as num?) ?? 0).toDouble(), running: live[id] ?? 0.0),
        createdAt: 0,
      );
    }
    return out;
  }

  /// SaleDao.dueSales(): customer nahi to 'Walk-in'. Party Dashboard ke "Receivable" se mel: customer ke
  /// bills + bina bill ka balance, aur supplier jinhe dukaan ne advance de rakha hai (closing < 0).
  /// [ReadScope] ke andar ek hi dafa (Dashboard: Wasooli + Aaj ka kaam + party list teeno yahi maangte the).
  Future<List<DueBill>> dueSales() async => List.of(await ReadScope.memo('dueSales', _dueSales));

  Future<List<DueBill>> _dueSales() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT s.invoice AS id, s.customerId AS partyId,
             COALESCE(c.name, 'Walk-in') AS partyName, COALESCE(c.phone, '') AS partyPhone,
             s.total AS total, s.paid AS paid, s.dueDate AS dueDate, s.createdAt AS createdAt
      FROM sales s LEFT JOIN customers c ON c.id = s.customerId
      WHERE s.status = 'active' AND (s.total - s.paid) > 0.009
    ''');
    final closings = await _customerClosings();
    final capped = capDueByBalance(rows.map((m) => _fromRow(m, true)), {for (final e in closings.entries) e.key: e.value.closing});
    return [
      ...addUnbilledBalance(capped, closings, isSale: true),
      ...oppositeSignRows(await _supplierClosings(), isSale: false),
    ];
  }

  /// PurchaseDao.duePurchases(): supplier nahi to 'Cash Purchase'. Party Dashboard ke "Payable" se mel:
  /// supplier ke bills + bina bill ka balance, aur customer jinhe dukaan ne dena hai (closing < 0).
  Future<List<DueBill>> duePurchases() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('''
      SELECT pu.billNo AS id, pu.supplierId AS partyId,
             COALESCE(su.name, 'Cash Purchase') AS partyName, COALESCE(su.phone, '') AS partyPhone,
             pu.total AS total, pu.paid AS paid, pu.dueDate AS dueDate, pu.createdAt AS createdAt
      FROM purchases pu LEFT JOIN suppliers su ON su.id = pu.supplierId
      WHERE pu.status = 'active' AND (pu.total - pu.paid) > 0.009
    ''');
    final closings = await _supplierClosings();
    final capped = capDueByBalance(rows.map((m) => _fromRow(m, false)), {for (final e in closings.entries) e.key: e.value.closing});
    return [
      ...addUnbilledBalance(capped, closings),
      ...oppositeSignRows(await _customerClosings(), isSale: true),
    ];
  }

  DueBill _fromRow(Map<String, Object?> m, bool isSale) => DueBill(
        id: m['id'] as String,
        partyId: (m['partyId'] as num?)?.toInt(),
        partyName: (m['partyName'] as String?) ?? '',
        partyPhone: (m['partyPhone'] as String?) ?? '',
        total: (m['total'] as num).toDouble(),
        paid: (m['paid'] as num).toDouble(),
        dueDate: (m['dueDate'] as num?)?.toInt() ?? 0,
        createdAt: (m['createdAt'] as num).toInt(),
        isSale: isSale,
      );

  /// Party Dashboard badge ke liye (customers only).
  Future<Map<int, PartyDueStatus>> customerDueStatus() async => overdueCustomerStatus(await dueSales());

  /// Amanat / Loan wali sab customers (date ho ya na ho) — sorted. Kuch chhupta nahi.
  Future<List<ReturnReminder>> returnReminders() async {
    final db = await AppDatabase.instance.database;
    final live = await PartyRepository.instance.liveCustomerBalances();
    final rows = await db.query('customers', where: "kind IN ('amanat','loan')");
    return sortReturnReminders([
      for (final m in rows)
        ReturnReminder(
          partyId: m['id'] as int,
          partyName: (m['name'] as String?) ?? '',
          partyPhone: (m['phone'] as String?) ?? '',
          kind: (m['kind'] as String?) ?? '',
          returnDate: (m['returnDate'] as num?)?.toInt() ?? 0,
          closing: ((m['openingBalance'] as num?)?.toDouble() ?? 0.0) +
              (live[m['id']] ?? 0.0) +
              ((m['stuckBalance'] as num?)?.toDouble() ?? 0.0),
          opening: (m['openingBalance'] as num?)?.toDouble() ?? 0.0,
          entries: decodeReturnEntries(m['returnEntries'] as String?),
        ),
    ]);
  }

  /// Wapsi ki tarikh set / badalna (0 = hatana). Ek transaction + sync_queue (setDueDate jaisa).
  Future<bool> setReturnDate({required int partyId, required int returnDateMillis}) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.transaction((txn) async {
      final n = await txn.update(
        'customers',
        {
          'returnDate': returnDateMillis <= 0 ? 0 : startOfDayMillis(returnDateMillis),
          'updatedAt': now,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [partyId],
      );
      if (n == 0) return false;
      await SyncQueueHelper.enqueueCustomer(txn, partyId);
      return true;
    });
  }

  /// Amanat / Loan wali parties jin ki tabdeeli abhi sync nahi hui (dirty = 1) — screen par "pending" badge.
  Future<Set<int>> pendingReturnPartyIds() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('customers',
        columns: ['id'], where: "kind IN ('amanat','loan') AND dirty = 1");
    return {for (final m in rows) m['id'] as int};
  }

  /// Normal customers (kind khali) — "Existing customer" chunne ke liye, naam se sorted.
  Future<List<({int id, String name, String phone})>> normalCustomers() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('customers',
        columns: ['id', 'name', 'phone'], where: "kind IS NULL OR kind = ''", orderBy: 'name COLLATE NOCASE');
    return [
      for (final m in rows)
        (id: m['id'] as int, name: (m['name'] as String?) ?? '', phone: (m['phone'] as String?) ?? ''),
    ];
  }

  /// "Existing customer" chunne ke liye: SAB customers (pehle se Amanat/Loan wale bhi — unhein dobara
  /// loan/amanat diya ja sakta hai). `kind` khali = normal customer.
  Future<List<({int id, String name, String phone, String kind})>> pickableCustomers() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.query('customers', columns: ['id', 'name', 'phone', 'kind'], orderBy: 'name COLLATE NOCASE');
    return [
      for (final m in rows)
        (
          id: m['id'] as int,
          name: (m['name'] as String?) ?? '',
          phone: (m['phone'] as String?) ?? '',
          kind: (m['kind'] as String?) ?? '',
        ),
    ];
  }

  int _day(int millis) => millis <= 0 ? 0 : startOfDayMillis(millis);

  /// Naya loan / amanat (ek aur entry) kisi bhi customer ko. Balance mein jama hota hai (amanat = minus,
  /// loan = plus) aur customer ke saath sync hota hai. Pehle se doosri qism ki ho to [ReturnEntryResult.kindMismatch].
  Future<ReturnEntryResult> addReturnEntry({
    required int partyId,
    required String kind,
    required double amount,
    required int dateMillis,
    required int returnDateMillis,
    String note = '',
  }) async {
    if (!(amount > 0) || !amount.isFinite) return ReturnEntryResult.invalidAmount;
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final res = await db.transaction((txn) async {
      final rows = await txn.query('customers', where: 'id = ?', whereArgs: [partyId], limit: 1);
      if (rows.isEmpty) return ReturnEntryResult.notFound;
      final cur = rows.first;
      final curKind = (cur['kind'] as String?) ?? '';
      if (curKind.isNotEmpty && curKind != kind) return ReturnEntryResult.kindMismatch;
      final entries = decodeReturnEntries(cur['returnEntries'] as String?);
      final entry = ReturnEntry(
        id: nextReturnEntryId(entries),
        amount: amount,
        date: _day(dateMillis),
        returnDate: _day(returnDateMillis),
        note: note.trim(),
      );
      entries.add(entry);
      final log = logAddGiven(decodeReturnLog(cur['returnLog'] as String?), kind, entry, atMillis: now);
      final earliest = earliestReturnDate(entries);
      await txn.update(
        'customers',
        {
          'kind': kind,
          'openingBalance': ((cur['openingBalance'] as num?)?.toDouble() ?? 0.0) + signedReturnAmount(kind, amount),
          'returnEntries': encodeReturnEntries(entries),
          'returnLog': encodeReturnLog(log),
          if (earliest > 0) 'returnDate': earliest,
          'updatedAt': now,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [partyId],
      );
      await SyncQueueHelper.enqueueCustomer(txn, partyId);
      return ReturnEntryResult.ok;
    });
    await CustomerRepository.instance.refresh();
    return res;
  }

  /// Ek entry ka amount / tarikh / wapsi / note badalna. Amount ka farq balance mein jata hai.
  Future<ReturnEntryResult> editReturnEntry({
    required int partyId,
    required int entryId,
    required double amount,
    required int dateMillis,
    required int returnDateMillis,
    String note = '',
  }) async {
    if (!(amount > 0) || !amount.isFinite) return ReturnEntryResult.invalidAmount;
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final res = await db.transaction((txn) async {
      final rows = await txn.query('customers', where: 'id = ?', whereArgs: [partyId], limit: 1);
      if (rows.isEmpty) return ReturnEntryResult.notFound;
      final cur = rows.first;
      final kind = (cur['kind'] as String?) ?? '';
      final entries = decodeReturnEntries(cur['returnEntries'] as String?);
      final i = entries.indexWhere((e) => e.id == entryId);
      if (i < 0) return ReturnEntryResult.notFound;
      final old = entries[i];
      entries[i] = old.copyWith(amount: amount, date: _day(dateMillis), returnDate: _day(returnDateMillis), note: note.trim());
      final log = logEditEntry(decodeReturnLog(cur['returnLog'] as String?), kind, old, entries[i], atMillis: now);
      final delta = signedReturnAmount(kind, amount) - signedReturnAmount(kind, old.amount);
      await txn.update(
        'customers',
        {
          'openingBalance': ((cur['openingBalance'] as num?)?.toDouble() ?? 0.0) + delta,
          'returnEntries': encodeReturnEntries(entries),
          'returnLog': encodeReturnLog(log),
          'returnDate': earliestReturnDate(entries),
          'updatedAt': now,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [partyId],
      );
      await SyncQueueHelper.enqueueCustomer(txn, partyId);
      return ReturnEntryResult.ok;
    });
    await CustomerRepository.instance.refresh();
    return res;
  }

  /// Ek entry hatana (galat entry): uska amount balance se wapas nikal jata hai.
  Future<ReturnEntryResult> deleteReturnEntry({required int partyId, required int entryId}) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final res = await db.transaction((txn) async {
      final rows = await txn.query('customers', where: 'id = ?', whereArgs: [partyId], limit: 1);
      if (rows.isEmpty) return ReturnEntryResult.notFound;
      final cur = rows.first;
      final kind = (cur['kind'] as String?) ?? '';
      final entries = decodeReturnEntries(cur['returnEntries'] as String?);
      final i = entries.indexWhere((e) => e.id == entryId);
      if (i < 0) return ReturnEntryResult.notFound;
      final old = entries.removeAt(i);
      final log = logRemoveEntry(decodeReturnLog(cur['returnLog'] as String?), kind, old, atMillis: now);
      await txn.update(
        'customers',
        {
          'openingBalance': ((cur['openingBalance'] as num?)?.toDouble() ?? 0.0) - signedReturnAmount(kind, old.amount),
          'returnEntries': encodeReturnEntries(entries),
          'returnLog': encodeReturnLog(log),
          if (entries.isNotEmpty) 'returnDate': earliestReturnDate(entries),
          'updatedAt': now,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [partyId],
      );
      await SyncQueueHelper.enqueueCustomer(txn, partyId);
      return ReturnEntryResult.ok;
    });
    await CustomerRepository.instance.refresh();
    return res;
  }

  /// Amanat wapas karna (dukaan paisa deti hai => Cash OUT) / Loan wasool karna (paisa aata hai => Cash IN).
  /// Ek transaction mein: entries FIFO se kam (poori ho to hat jati hai), opening balance 0 ki taraf
  /// (amanat +, loan -), wapsi ki tarikh bachi entries ki sab se purani (koi nahi to 0) aur Cash register
  /// mein ek row (reference `manual-return-entry-<partyId>-<tag>-<ms>`: `manual-` se Day Book mein alag line). Customer + cash
  /// dono sync hote hain. [amount] bachi raqam se zyada ho to bachi raqam tak settle hota hai.
  Future<ReturnEntryResult> settleReturn({
    required int partyId,
    required double amount,
    required String method,
    String note = '',
  }) async {
    if (!(amount > 0) || !amount.isFinite) return ReturnEntryResult.invalidAmount;
    final m = method == 'bank' ? 'bank' : 'cash';
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final res = await db.transaction((txn) async {
      final rows = await txn.query('customers', where: 'id = ?', whereArgs: [partyId], limit: 1);
      if (rows.isEmpty) return ReturnEntryResult.notFound;
      final cur = rows.first;
      final kind = (cur['kind'] as String?) ?? '';
      if (kind != 'amanat' && kind != 'loan') return ReturnEntryResult.kindMismatch;
      final entries = decodeReturnEntries(cur['returnEntries'] as String?);
      if (entries.isEmpty) return ReturnEntryResult.nothingToSettle;
      final out = settleEntriesFifo(entries, amount);
      if (!(out.settled > 0)) return ReturnEntryResult.nothingToSettle;
      // amanat wapas: balance (minus) upar aata hai; loan wasool: balance (plus) neeche aata hai.
      final delta = -signedReturnAmount(kind, out.settled);
      final log = logRecovered(decodeReturnLog(cur['returnLog'] as String?), kind, out.settled,
          atMillis: now, note: note.trim());
      await txn.update(
        'customers',
        {
          'openingBalance': ((cur['openingBalance'] as num?)?.toDouble() ?? 0.0) + delta,
          'returnEntries': encodeReturnEntries(out.remaining),
          'returnLog': encodeReturnLog(log),
          'returnDate': earliestReturnDate(out.remaining),
          'updatedAt': now,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [partyId],
      );
      await SyncQueueHelper.enqueueCustomer(txn, partyId);
      final name = (cur['name'] as String?) ?? '';
      final isAmanat = kind == 'amanat';
      final n = note.trim();
      final cash = CashTransaction(
        type: isAmanat ? 'OUT' : 'IN',
        method: m,
        amount: out.settled,
        reason: '${isAmanat ? 'Amanat wapas' : 'Loan wasool'}: $name${n.isEmpty ? '' : ' | $n'}',
        reference: 'manual-return-entry-$partyId-${DeviceTag.current}-$now',
        createdAt: now,
        updatedAt: now,
      );
      final cashId = await txn.insert('cash_transactions', cash.toMap());
      await SyncQueueHelper.enqueueCashTransaction(txn, cashId);
      return ReturnEntryResult.ok;
    });
    await CustomerRepository.instance.refresh();
    return res;
  }

  Future<bool> _setKind(int partyId, String kind, int returnDateMillis, {double amount = 0}) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final ok = await db.transaction((txn) async {
      // Amount ho to maujooda opening balance mein jama (amanat = minus, loan = plus).
      if (amount != 0) {
        await txn.rawUpdate(
            'UPDATE customers SET openingBalance = COALESCE(openingBalance, 0) + ? WHERE id = ?', [amount, partyId]);
      }
      final n = await txn.update(
        'customers',
        {
          'kind': kind,
          'returnDate': returnDateMillis <= 0 ? 0 : startOfDayMillis(returnDateMillis),
          'updatedAt': now,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [partyId],
      );
      if (n == 0) return false;
      await SyncQueueHelper.enqueueCustomer(txn, partyId);
      return true;
    });
    await CustomerRepository.instance.refresh();
    return ok;
  }

  /// Maujooda customer ko Amanat / Loan tag karna. `amount` (optional) opening balance mein jama hota hai.
  Future<bool> tagParty(
          {required int partyId, required String kind, required int returnDateMillis, double amount = 0}) =>
      _setKind(partyId, kind, returnDateMillis, amount: amount);

  /// Tag hatana => party wapas normal customer. Ledger aur bills jaise hain waise.
  Future<bool> clearReturnTag(int partyId) => _setKind(partyId, '', 0);

  /// Nayi Amanat / Loan party banana. Khali naam => [SavePartyResult.nameRequired].
  /// [amount] (musbat, optional) pehli entry ban jati hai (taareekh + wapsi ki taareekh + note ke saath).
  Future<SavePartyResult> addNewReturnParty({
    required String name,
    required String phone,
    required String kind,
    required int returnDateMillis,
    required double amount,
    int dateMillis = 0,
    String note = '',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return SavePartyResult.nameRequired;
    final entries = <ReturnEntry>[
      if (amount > 0 && amount.isFinite)
        ReturnEntry(id: 1, amount: amount, date: _day(dateMillis), returnDate: _day(returnDateMillis), note: note.trim()),
    ];
    await PartyRepository.instance.saveCustomer(Customer(
      name: trimmed,
      phone: phone.trim(),
      openingBalance: entries.isEmpty ? 0.0 : signedReturnAmount(kind, amount),
      kind: kind,
      returnDate: returnDateMillis <= 0 ? 0 : startOfDayMillis(returnDateMillis),
      returnEntries: encodeReturnEntries(entries),
      returnLog: encodeReturnLog(backfillReturnLog(kind, entries, atMillis: DateTime.now().millisecondsSinceEpoch)),
    ));
    return SavePartyResult.success;
  }

  /// Amanat / Loan party ki details badalna: naam, phone, type, wapsi ki tarikh (0 = hatana).
  /// [baseAmount] (musbat; null = na chhedo) = entries ke bahar ka purana / opening amount — sirf tab badalta hai
  /// jab purani value se alag ho. Type tab hi badalta hai jab party par koi entry na ho.
  /// Ledger / bills nahi chhedta (history naam se rehti hai, jaise Party -> Edit).
  Future<SavePartyResult> editReturnParty({
    required int partyId,
    required String name,
    required String phone,
    required String kind,
    required int returnDateMillis,
    double? baseAmount,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return SavePartyResult.nameRequired;
    final db = await AppDatabase.instance.database;
    await db.transaction((txn) async {
      final rows = await txn.query('customers', where: 'id = ?', whereArgs: [partyId], limit: 1);
      if (rows.isEmpty) return;
      final cur = rows.first;
      final curKind = (cur['kind'] as String?) ?? '';
      final entries = decodeReturnEntries(cur['returnEntries'] as String?);
      final useKind = entries.isNotEmpty && curKind.isNotEmpty ? curKind : kind;
      final opening = (cur['openingBalance'] as num?)?.toDouble() ?? 0.0;
      var newOpening = opening;
      if (baseAmount != null && baseAmount >= 0 && baseAmount.isFinite) {
        final base = opening - signedReturnTotal(useKind, entries);
        if ((baseAmount - base.abs()).abs() > 0.009) {
          newOpening = signedReturnTotal(useKind, entries) + signedReturnAmount(useKind, baseAmount);
        }
      }
      await txn.update(
        'customers',
        {
          'name': trimmed,
          'phone': phone.trim(),
          'kind': useKind,
          'openingBalance': newOpening,
          // Entries hon to tarikh unhi se aati hai; warna yahan ki tarikh.
          'returnDate': entries.isNotEmpty
              ? earliestReturnDate(entries)
              : (returnDateMillis <= 0 ? 0 : startOfDayMillis(returnDateMillis)),
          'updatedAt': DateTime.now().millisecondsSinceEpoch,
          'dirty': 1,
        },
        where: 'id = ?',
        whereArgs: [partyId],
      );
      await SyncQueueHelper.enqueueCustomer(txn, partyId);
    });
    await CustomerRepository.instance.refresh();
    return SavePartyResult.success;
  }

  /// Party delete (is device se + sync tombstone). Purane bills naam ke saath history mein rehte hain.
  Future<void> deleteReturnParty(int partyId) =>
      PartyRepository.instance.deleteCustomer(Customer(id: partyId, name: ''));

  /// Date set / badalna. Ek transaction: dueDate + updatedAt + dirty, phir POORI row sync_queue mein
  /// (Kotlin FIX: sirf dirty=1 kaafi nahi, kisi ko scan nahi karta). `dueDateMillis` din ki shuruaat.
  Future<bool> setDueDate({required bool isSale, required String id, required int dueDateMillis}) async {
    final db = await AppDatabase.instance.database;
    final table = isSale ? 'sales' : 'purchases';
    final key = isSale ? 'invoice' : 'billNo';
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.transaction((txn) async {
      final n = await txn.update(
        table,
        {'dueDate': startOfDayMillis(dueDateMillis), 'updatedAt': now, 'dirty': 1},
        where: '$key = ?',
        whereArgs: [id],
      );
      if (n == 0) return false; // bill ab nahi rahi (delete ho gayi)
      if (isSale) {
        await SyncQueueHelper.enqueueSale(txn, id);
      } else {
        await SyncQueueHelper.enqueuePurchase(txn, id);
      }
      return true;
    });
  }

  /// Party ke SAARE baqi (active, total > paid) bills ki date ek saath. Ek transaction, har bill sync queue mein.
  /// Date [dueDateMillis] (sab ke liye ek) YA [days] (har bill ki apni date + days) — dono mein se ek do.
  /// [onlyUndated]: sirf jin par date nahi (pehle se set dates na chhedein). Return: kitne bills badle.
  Future<int> setDueDateForParty({
    required bool isSale,
    required int partyId,
    int? dueDateMillis,
    int? days,
    bool onlyUndated = false,
  }) async {
    assert((dueDateMillis == null) != (days == null), 'dueDateMillis ya days, dono mein se ek');
    final db = await AppDatabase.instance.database;
    final table = isSale ? 'sales' : 'purchases';
    final key = isSale ? 'invoice' : 'billNo';
    final partyCol = isSale ? 'customerId' : 'supplierId';
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.transaction((txn) async {
      final rows = await txn.rawQuery(
        "SELECT $key AS id, createdAt, dueDate FROM $table "
        "WHERE $partyCol = ? AND status = 'active' AND (total - paid) > 0.009",
        [partyId],
      );
      var changed = 0;
      for (final r in rows) {
        final current = (r['dueDate'] as num?)?.toInt() ?? 0;
        if (onlyUndated && current > 0) continue;
        final target = dueDateMillis != null
            ? startOfDayMillis(dueDateMillis)
            : dueDateAfterDays((r['createdAt'] as num).toInt(), days!);
        if (target == current) continue;
        await txn.update(
          table,
          {'dueDate': target, 'updatedAt': now, 'dirty': 1},
          where: '$key = ?',
          whereArgs: [r['id']],
        );
        final id = r['id'] as String;
        if (isSale) {
          await SyncQueueHelper.enqueueSale(txn, id);
        } else {
          await SyncQueueHelper.enqueuePurchase(txn, id);
        }
        changed++;
      }
      return changed;
    });
  }

  /// customerId => default due-days (sirf jin ka > 0). Due Reminders card par dikhane ke liye.
  Future<Map<int, int>> customerDueDaysMap() async {
    final db = await AppDatabase.instance.database;
    final rows = await db.rawQuery('SELECT id, dueDays FROM customers WHERE dueDays > 0');
    return {for (final r in rows) (r['id'] as num).toInt(): (r['dueDays'] as num).toInt()};
  }

  /// Customer ki default muddat (din) badlo (0 = hata do). Sirf customers (suppliers mein ye column nahi).
  Future<bool> setCustomerDueDays(int customerId, int days) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final value = clampDueDays(days);
    final ok = await db.transaction((txn) async {
      final n = await txn.update(
        'customers',
        {'dueDays': value, 'updatedAt': now, 'dirty': 1},
        where: 'id = ?',
        whereArgs: [customerId],
      );
      if (n == 0) return false;
      await SyncQueueHelper.enqueueCustomer(txn, customerId);
      return true;
    });
    if (ok) await CustomerRepository.instance.refresh();
    return ok;
  }

  /// Customer ke MOJOODA baqi (unpaid / partial) sale bills ki due date dobara nikaalo = bill date + [days].
  /// Jab term badlta hai, purane bills bhi nayi muddat par aa jaate hain (warna wo purani chhoti date par Late dikhte hain).
  /// Kitni bills badlin, wapas. [days] 0 => due date hata do (0).
  Future<int> applyTermToOpenBills(int customerId, int days) async {
    final db = await AppDatabase.instance.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    final value = clampDueDays(days);
    final rows = await db.query(
      'sales',
      columns: ['invoice', 'createdAt'],
      // Sirf active, baqi wale (total - paid > 1 paisa).
      where: "customerId = ? AND status = 'active' AND (total - paid) > 0.01",
      whereArgs: [customerId],
    );
    if (rows.isEmpty) return 0;
    var changed = 0;
    await db.transaction((txn) async {
      for (final r in rows) {
        final invoice = r['invoice'] as String;
        final createdAt = (r['createdAt'] as num?)?.toInt() ?? 0;
        final due = value > 0 && createdAt > 0 ? dueDateAfterDays(createdAt, value) : 0;
        final n = await txn.update(
          'sales',
          {'dueDate': due, 'updatedAt': now, 'dirty': 1},
          where: 'invoice = ?',
          whereArgs: [invoice],
        );
        if (n > 0) {
          changed += n;
          await SyncQueueHelper.enqueueSale(txn, invoice);
        }
      }
    });
    return changed;
  }

  /// Customer ki kitni baqi (unpaid/partial) active sale bills hain.
  Future<int> openBillCount(int customerId) async {
    final db = await AppDatabase.instance.database;
    final r = await db.rawQuery(
      "SELECT COUNT(*) AS c FROM sales WHERE customerId = ? AND status = 'active' AND (total - paid) > 0.01",
      [customerId],
    );
    return r.isEmpty ? 0 : ((r.first['c'] as num?)?.toInt() ?? 0);
  }
}

/// Muddat (din) ki hadd: 0 .. 365 (Party screen ke edit dialog jaisi).
int clampDueDays(int days) => days.clamp(0, 365);

/// Bill ki date (createdAt) + [days] din, din ki shuruaat par (DST se bachne ke liye calendar arithmetic).
int dueDateAfterDays(int billCreatedAtMillis, int days) {
  final d = DateTime.fromMillisecondsSinceEpoch(billCreatedAtMillis);
  return DateTime(d.year, d.month, d.day + clampDueDays(days)).millisecondsSinceEpoch;
}
